package payments

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"connectme/internal/entitlements"
	"connectme/internal/users"
	"connectme/internal/wallet"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Config carries the values the service needs from process configuration.
type Config struct {
	WebhookSecret string
	SuccessURL    string // fixed, never client-supplied (no open redirect)
	CancelURL     string
	// AutomaticTax and TaxBehavior come from STRIPE_AUTOMATIC_TAX / STRIPE_TAX_BEHAVIOR.
	AutomaticTax bool
	TaxBehavior  string
	// TrialDays and AllowPromoCodes come from STRIPE_TRIAL_DAYS / STRIPE_ALLOW_PROMO_CODES.
	TrialDays       int
	AllowPromoCodes bool
}

type Service struct {
	db     *pgxpool.Pool
	users  *users.Service
	stripe Stripe // nil when not configured
	cfg    Config
	now    func() time.Time
}

func NewService(db *pgxpool.Pool, u *users.Service, s Stripe, cfg Config) *Service {
	return &Service{db: db, users: u, stripe: s, cfg: cfg, now: time.Now}
}

// Account is the caller's monetization state.
type Account struct {
	Coins            int64              `json:"coins"`
	Tier             entitlements.Tier  `json:"tier"`
	Perks            entitlements.Perks `json:"perks"`
	SubscriptionEnds *time.Time         `json:"subscription_ends_at,omitempty"`
	CancelsAtEnd     bool               `json:"cancels_at_period_end"`
	// PaymentIssueUntil is set while the last renewal has failed: the member
	// keeps their plan until this time, and loses it if the payment still fails.
	PaymentIssueUntil *time.Time `json:"payment_issue_until,omitempty"`
	// TrialDaysOffered is the free trial this member would get if they
	// subscribed now (0 = none: trials are off, or they have subscribed before).
	TrialDaysOffered int `json:"trial_days_offered"`
	// Plans are the prices and renewal terms, so the app shows what the server charges.
	Plans []PlanInfo `json:"plans"`
	// CanManageBilling is true when the member has a Stripe billing account, so
	// "Manage payment method" will work.
	CanManageBilling bool `json:"can_manage_billing"`
	// TaxExtra is true when tax is added on top of these prices at checkout.
	TaxExtra       bool       `json:"tax_extra"`
	SuperLikesLeft int        `json:"super_likes_left_today"`
	FreeBoostReady bool       `json:"free_boost_available"`
	LikesLeftToday *int       `json:"likes_left_today,omitempty"` // nil = unlimited
	Packs          []CoinPack `json:"coin_packs"`
}

// Account returns balance, tier and remaining daily/weekly allowances.
func (s *Service) Account(ctx context.Context, userID string) (*Account, error) {
	tier, err := entitlements.TierOf(ctx, s.db, userID)
	if err != nil {
		return nil, err
	}
	a := &Account{Tier: tier, Perks: entitlements.PerksFor(tier), Packs: Packs(), Plans: Plans(),
		TaxExtra: s.cfg.AutomaticTax && s.cfg.TaxBehavior == "exclusive"}
	if a.Coins, err = wallet.Balance(ctx, s.db, userID); err != nil {
		return nil, err
	}
	day := entitlements.StartOfDayUTC(s.now())
	var superUsed, likesUsed, boosts int
	err = s.db.QueryRow(ctx, `
		SELECT COUNT(*) FILTER (WHERE action='superlike'), COUNT(*) FILTER (WHERE action IN ('like','superlike'))
		  FROM swipes WHERE actor_id=$1 AND created_at >= $2`, userID, day).Scan(&superUsed, &likesUsed)
	if err != nil {
		return nil, err
	}
	if err := s.db.QueryRow(ctx,
		`SELECT COUNT(*) FROM boost_log WHERE user_id=$1 AND source='perk' AND created_at >= $2`,
		userID, entitlements.WeekAgo(s.now())).Scan(&boosts); err != nil {
		return nil, err
	}
	a.SuperLikesLeft = max(0, a.Perks.SuperLikesPerDay-superUsed)
	switch pf := a.Perks.FreeBoostsPerWeek; {
	case pf < 0:
		a.FreeBoostReady = true
	default:
		a.FreeBoostReady = boosts < pf
	}
	if !a.Perks.UnlimitedLikes {
		left := max(0, entitlements.FreeLikesPerDay-likesUsed)
		a.LikesLeftToday = &left
	}
	var ends, issue *time.Time
	var cancels bool
	err = s.db.QueryRow(ctx, `
		SELECT expires_at, cancel_at_period_end, CASE WHEN status='past_due' THEN grace_until END FROM subscriptions s
		 WHERE s.user_id=$1 AND `+entitlements.ActiveCondition("s")+`
		 ORDER BY expires_at DESC NULLS FIRST LIMIT 1`, userID).Scan(&ends, &cancels, &issue)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	a.SubscriptionEnds, a.CancelsAtEnd, a.PaymentIssueUntil = ends, cancels, issue
	if tier == entitlements.None {
		if a.TrialDaysOffered, err = s.trialDaysFor(ctx, userID); err != nil {
			return nil, err
		}
	}
	cust, err := s.customerOf(ctx, userID)
	if err != nil {
		return nil, err
	}
	a.CanManageBilling = cust != ""
	if tier == entitlements.None || !a.Perks.Invisibility {
		// Lapsed perk: stop hiding the profile.
		_, _ = s.db.Exec(ctx, `UPDATE profiles SET invisible=FALSE WHERE user_id=$1 AND invisible`, userID)
	}
	return a, nil
}

// trialDaysFor is the free trial a member is offered: the configured length,
// and only on their first ever subscription (any earlier subscription, even a
// cancelled one, uses it up).
func (s *Service) trialDaysFor(ctx context.Context, userID string) (int, error) {
	if s.cfg.TrialDays <= 0 {
		return 0, nil
	}
	var had bool
	if err := s.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM subscriptions WHERE user_id=$1::uuid)`, userID).Scan(&had); err != nil {
		return 0, err
	}
	if had {
		return 0, nil
	}
	return s.cfg.TrialDays, nil
}

// customerOf is the member's Stripe customer id, or "" if they have none yet.
func (s *Service) customerOf(ctx context.Context, userID string) (string, error) {
	var id string
	err := s.db.QueryRow(ctx, `SELECT stripe_customer_id FROM billing_customers WHERE user_id=$1::uuid`, userID).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", nil
	}
	return id, err
}

// Portal returns a link to Stripe's billing portal for the caller's own billing
// account, where they can update a card or see invoices.
func (s *Service) Portal(ctx context.Context, userID string) (string, error) {
	if err := s.configured(); err != nil {
		return "", err
	}
	cust, err := s.customerOf(ctx, userID)
	if err != nil {
		return "", err
	}
	if cust == "" {
		return "", ErrNoCustomer
	}
	return s.stripe.CreatePortal(ctx, cust, s.cfg.SuccessURL)
}

func (s *Service) configured() error {
	if s.stripe == nil || s.cfg.SuccessURL == "" || s.cfg.CancelURL == "" {
		return ErrNotConfigured
	}
	return nil
}

// Subscribe starts a Checkout Session for a tier. Switching plans while
// subscribed is refused (it would create a second, double-billed subscription).
func (s *Service) Subscribe(ctx context.Context, userID string, tier entitlements.Tier) (id, url string, err error) {
	price, ok := Price(tier)
	if !ok {
		return "", "", ValidationError{"tier must be silver, gold or platinum"}
	}
	if err := s.configured(); err != nil {
		return "", "", err
	}
	if cur, err := entitlements.TierOf(ctx, s.db, userID); err != nil {
		return "", "", err
	} else if cur != entitlements.None {
		return "", "", ErrAlreadySubscribed
	}
	if err := s.requireVerified(ctx, userID); err != nil {
		return "", "", err
	}
	trial, err := s.trialDaysFor(ctx, userID)
	if err != nil {
		return "", "", err
	}
	// Only one subscription checkout may be open at a time: opening a second one
	// would let both be paid. Close the earlier one first (it may already be
	// finished or expired, which is fine).
	var prev string
	if err := s.db.QueryRow(ctx, `SELECT session_id FROM open_checkouts WHERE user_id=$1::uuid`, userID).Scan(&prev); err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return "", "", err
	}
	if prev != "" {
		if err := s.stripe.ExpireCheckout(ctx, prev); err != nil {
			slog.Info("payments: earlier checkout could not be expired (probably already finished)", "err", err)
		}
	}
	cust, err := s.customerOf(ctx, userID)
	if err != nil {
		return "", "", err
	}
	id, url, err = s.stripe.CreateCheckout(ctx, CheckoutParams{
		Mode: "subscription", ProductName: price.Name, Cents: price.Cents, Recurring: true, CustomerID: cust,
		TrialDays: trial, AllowPromoCodes: s.cfg.AllowPromoCodes,
		UserID: userID, Metadata: map[string]string{"user_id": userID, "tier": string(tier)},
		SuccessURL: s.cfg.SuccessURL, CancelURL: s.cfg.CancelURL,
		AutomaticTax: s.cfg.AutomaticTax, TaxBehavior: s.cfg.TaxBehavior,
	})
	if err != nil {
		return "", "", err
	}
	if _, err := s.db.Exec(ctx, `
		INSERT INTO open_checkouts (user_id, session_id) VALUES ($1::uuid,$2)
		ON CONFLICT (user_id) DO UPDATE SET session_id=EXCLUDED.session_id, created_at=NOW()`, userID, id); err != nil {
		slog.Error("payments: could not remember the open checkout", "err", err)
	}
	return id, url, nil
}

// BuyCoins starts a one-off Checkout Session for a coin pack.
func (s *Service) BuyCoins(ctx context.Context, userID, packID string) (id, url string, err error) {
	pack, ok := PackByID(packID)
	if !ok {
		return "", "", ValidationError{"unknown coin pack"}
	}
	if err := s.configured(); err != nil {
		return "", "", err
	}
	if err := s.requireVerified(ctx, userID); err != nil {
		return "", "", err
	}
	cust, err := s.customerOf(ctx, userID)
	if err != nil {
		return "", "", err
	}
	return s.stripe.CreateCheckout(ctx, CheckoutParams{
		Mode: "payment", ProductName: "ConnectMe coins", Cents: pack.Cents, CustomerID: cust,
		UserID: userID, Metadata: map[string]string{"user_id": userID, "pack_id": pack.ID},
		SuccessURL: s.cfg.SuccessURL, CancelURL: s.cfg.CancelURL,
		AutomaticTax: s.cfg.AutomaticTax, TaxBehavior: s.cfg.TaxBehavior,
	})
}

func (s *Service) requireVerified(ctx context.Context, userID string) error {
	var ok bool
	if err := s.db.QueryRow(ctx, `SELECT is_verified AND NOT is_banned FROM users WHERE id=$1`, userID).Scan(&ok); err != nil {
		return err
	}
	if !ok {
		return ValidationError{"verify your email first"}
	}
	return nil
}

// Cancel asks Stripe to end the subscription at the period end. Local state
// changes only when Stripe's webhook confirms it.
func (s *Service) Cancel(ctx context.Context, userID string) error {
	if err := s.configured(); err != nil {
		return err
	}
	var subID *string
	err := s.db.QueryRow(ctx, `
		SELECT stripe_subscription_id FROM subscriptions
		 WHERE user_id=$1 AND status IN ('active','trialing','past_due') AND stripe_subscription_id IS NOT NULL
		 ORDER BY started_at DESC LIMIT 1`, userID).Scan(&subID)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && subID == nil) {
		return ErrNoSubscription
	}
	if err != nil {
		return err
	}
	if err := s.stripe.CancelAtPeriodEnd(ctx, *subID); err != nil {
		slog.Error("payments: stripe cancel failed", "err", err)
		return err
	}
	return nil
}
