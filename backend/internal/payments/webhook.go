package payments

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"connectme/internal/entitlements"

	"github.com/jackc/pgx/v5"
)

// ErrNotConfiguredWebhook: with no signing secret every webhook is refused.
var ErrWebhookRejected = errors.New("webhook rejected")

type event struct {
	ID      string `json:"id"`
	Type    string `json:"type"`
	Created int64  `json:"created"` // when Stripe made the event (unix seconds)
	Data    struct {
		Object json.RawMessage `json:"object"`
	} `json:"data"`
}

// HandleWebhook verifies the signature over the raw body, then applies the
// event at most once. The event id is recorded in the same transaction as its
// effects, so a failure rolls both back and Stripe's retry reprocesses it;
// a replay of a processed event is acknowledged and ignored.
func (s *Service) HandleWebhook(ctx context.Context, payload []byte, sigHeader string) error {
	if err := VerifySignature(payload, sigHeader, s.cfg.WebhookSecret, s.now()); err != nil {
		return ErrWebhookRejected
	}
	var ev event
	if err := json.Unmarshal(payload, &ev); err != nil || ev.ID == "" {
		return ErrWebhookRejected
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx) //nolint:errcheck

	tag, err := tx.Exec(ctx, `INSERT INTO stripe_events (id) VALUES ($1) ON CONFLICT DO NOTHING`, ev.ID)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return nil // already processed
	}
	// A subscription that was refunded or disputed is also ended at Stripe, so it
	// stops billing; that call happens once the database change is committed.
	var endAtStripe, refundPayment string
	at := s.now()
	if ev.Created > 0 {
		at = time.Unix(ev.Created, 0)
	}
	switch ev.Type {
	case "checkout.session.completed", "checkout.session.async_payment_succeeded":
		err = s.onCheckout(ctx, tx, ev.Data.Object)
	case "checkout.session.expired":
		err = s.onCheckoutClosed(ctx, tx, ev.Data.Object)
	case "customer.subscription.created", "customer.subscription.updated":
		endAtStripe, refundPayment, err = s.onSubscription(ctx, tx, ev.Data.Object, false, at)
	case "customer.subscription.deleted":
		endAtStripe, refundPayment, err = s.onSubscription(ctx, tx, ev.Data.Object, true, at)
	case "invoice.paid", "invoice.payment_succeeded":
		refundPayment, err = s.onInvoicePaid(ctx, tx, ev.Data.Object)
	case "charge.refunded":
		endAtStripe, err = s.onRefund(ctx, tx, ev.Data.Object)
	case "charge.dispute.created":
		endAtStripe, err = s.onDispute(ctx, tx, ev.Data.Object)
	default:
		// Unhandled types are acknowledged so Stripe stops retrying.
	}
	if err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return err
	}
	if s.stripe != nil {
		if endAtStripe != "" {
			if err := s.stripe.CancelNow(ctx, endAtStripe); err != nil {
				// The plan is already revoked here; this only stops further billing.
				slog.Error("payments: could not cancel a subscription at Stripe", "sub", endAtStripe, "err", err)
			}
		}
		if refundPayment != "" {
			if err := s.stripe.Refund(ctx, refundPayment); err != nil {
				slog.Error("payments: a duplicate subscription's payment still needs refunding by hand", "payment_intent", refundPayment, "err", err)
			}
		}
	}
	return nil
}

// rememberCustomer stores a member's Stripe customer the first time it is seen.
func rememberCustomer(ctx context.Context, tx pgx.Tx, userID, customerID string) error {
	if userID == "" || customerID == "" {
		return nil
	}
	_, err := tx.Exec(ctx, `
		INSERT INTO billing_customers (user_id, stripe_customer_id)
		SELECT $1::uuid, $2 WHERE EXISTS (SELECT 1 FROM users WHERE id=$1::uuid)
		ON CONFLICT DO NOTHING`, userID, customerID)
	return err
}

func (s *Service) onCheckout(ctx context.Context, tx pgx.Tx, raw json.RawMessage) error {
	var o struct {
		ID            string `json:"id"`
		Customer      string `json:"customer"`
		Mode          string `json:"mode"`
		PaymentStatus string `json:"payment_status"`
		PaymentIntent string `json:"payment_intent"`
		AmountTotal   int64  `json:"amount_total"`
		// AmountSubtotal is the price before tax and discounts, which is what the
		// catalog defines; the total also holds the tax the buyer paid.
		AmountSubtotal int64  `json:"amount_subtotal"`
		Currency       string `json:"currency"`
		Metadata       struct {
			UserID string `json:"user_id"`
			PackID string `json:"pack_id"`
		} `json:"metadata"`
	}
	if err := json.Unmarshal(raw, &o); err != nil {
		return err
	}
	if err := rememberCustomer(ctx, tx, o.Metadata.UserID, o.Customer); err != nil {
		return err
	}
	if o.Mode == "subscription" {
		// The checkout is finished: it is no longer "open". The plan itself
		// arrives through the subscription.* events.
		_, err := tx.Exec(ctx, `DELETE FROM open_checkouts WHERE session_id=$1`, o.ID)
		return err
	}
	if o.Mode != "payment" || o.PaymentStatus != "paid" {
		return nil
	}
	pack, ok := PackByID(o.Metadata.PackID)
	if !ok || o.Metadata.UserID == "" {
		slog.Warn("payments: checkout with unknown pack/user ignored", "session", o.ID)
		return nil
	}
	// Trust the catalog, not the payload: refuse if what was paid is not the price.
	price := o.AmountSubtotal
	if price == 0 {
		price = o.AmountTotal // events that carry no subtotal
	}
	if price != pack.Cents || o.Currency != Currency {
		slog.Error("payments: amount mismatch, no coins granted", "session", o.ID, "paid", price, "pack", pack.ID)
		return nil
	}
	var exists bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM users WHERE id=$1::uuid)`, o.Metadata.UserID).Scan(&exists); err != nil || !exists {
		return err
	}
	// The ledger ref is the session id, so a session can credit at most once
	// even if two different events announce it.
	tag, err := tx.Exec(ctx, `
		INSERT INTO coin_ledger (user_id, delta, reason, ref) VALUES ($1::uuid,$2,'purchase',$3)
		ON CONFLICT (ref) DO NOTHING`, o.Metadata.UserID, pack.Coins, "checkout:"+o.ID)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return nil
	}
	_, err = tx.Exec(ctx, `
		INSERT INTO payments (user_id, type, amount_cents, currency, stripe_id, status, coins)
		VALUES ($1::uuid,'coins',$2,$3,NULLIF($4,''),'succeeded',$5)
		ON CONFLICT (stripe_id) WHERE stripe_id IS NOT NULL DO NOTHING`,
		o.Metadata.UserID, o.AmountTotal, o.Currency, o.PaymentIntent, pack.Coins) // what was actually paid, tax included
	return err
}

// onCheckoutClosed forgets a checkout that expired without being paid.
func (s *Service) onCheckoutClosed(ctx context.Context, tx pgx.Tx, raw json.RawMessage) error {
	var o struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(raw, &o); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `DELETE FROM open_checkouts WHERE session_id=$1`, o.ID)
	return err
}

// It returns a subscription to cancel at Stripe and a payment to refund when the
// event shows a second, duplicate subscription (see below).
func (s *Service) onSubscription(ctx context.Context, tx pgx.Tx, raw json.RawMessage, deleted bool, at time.Time) (cancel, refund string, err error) {
	var o struct {
		ID                string `json:"id"`
		Customer          string `json:"customer"`
		Status            string `json:"status"`
		CancelAtPeriodEnd bool   `json:"cancel_at_period_end"`
		CurrentPeriodEnd  int64  `json:"current_period_end"`
		Items             struct {
			Data []struct {
				CurrentPeriodEnd int64 `json:"current_period_end"`
			} `json:"data"`
		} `json:"items"`
		Metadata struct {
			UserID string `json:"user_id"`
			Tier   string `json:"tier"`
		} `json:"metadata"`
	}
	if err := json.Unmarshal(raw, &o); err != nil {
		return "", "", err
	}
	tier := entitlements.Tier(o.Metadata.Tier)
	if o.ID == "" || o.Metadata.UserID == "" || !tier.Valid() {
		slog.Warn("payments: subscription event without valid metadata ignored", "sub", o.ID)
		return "", "", nil
	}
	// Newer Stripe API versions carry the period end on the item.
	end := o.CurrentPeriodEnd
	if end == 0 && len(o.Items.Data) > 0 {
		end = o.Items.Data[0].CurrentPeriodEnd
	}
	status := o.Status
	if deleted {
		status = "canceled"
	}
	var expires *time.Time
	if deleted {
		n := s.now()
		expires = &n
	} else if end > 0 {
		t := time.Unix(end, 0).UTC()
		expires = &t
	}
	var exists bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM users WHERE id=$1::uuid)`, o.Metadata.UserID).Scan(&exists); err != nil || !exists {
		return "", "", err
	}
	// A failed renewal starts a grace period once; later events for the same
	// failure do not extend it, and a successful payment clears it.
	var grace *time.Time
	if status == "past_due" {
		g := s.now().Add(GracePeriod)
		grace = &g
	}
	if err := rememberCustomer(ctx, tx, o.Metadata.UserID, o.Customer); err != nil {
		return "", "", err
	}
	// An event that is older than the newest one already applied is a late
	// arrival (Stripe does not promise order); applying it would undo newer state.
	tag, err := tx.Exec(ctx, `
		INSERT INTO subscriptions (user_id, tier, status, expires_at, stripe_subscription_id, cancel_at_period_end, grace_until, last_event_at)
		VALUES ($1::uuid,$2,$3,$4,$5,$6,$7,$8)
		ON CONFLICT (stripe_subscription_id) DO UPDATE SET
		  tier=EXCLUDED.tier, status=EXCLUDED.status, expires_at=EXCLUDED.expires_at,
		  cancel_at_period_end=EXCLUDED.cancel_at_period_end, updated_at=NOW(),
		  last_event_at=EXCLUDED.last_event_at,
		  grace_until = CASE WHEN EXCLUDED.status = 'past_due'
		                     THEN COALESCE(subscriptions.grace_until, EXCLUDED.grace_until) END
		WHERE subscriptions.last_event_at IS NULL OR subscriptions.last_event_at <= EXCLUDED.last_event_at`,
		o.Metadata.UserID, string(tier), status, expires, o.ID, o.CancelAtPeriodEnd, grace, at)
	if err != nil {
		return "", "", fmt.Errorf("upsert subscription: %w", err)
	}
	if tag.RowsAffected() == 0 {
		slog.Info("payments: an older subscription event arrived late and was ignored", "sub", o.ID)
		return "", "", nil
	}
	// A second subscription that comes alive while the member already has one is
	// a double purchase (two checkouts both paid). The earlier plan stays; the
	// newer one is cancelled at Stripe and what it charged is refunded.
	if status == "active" || status == "trialing" {
		var other string
		err := tx.QueryRow(ctx, `
			SELECT stripe_subscription_id FROM subscriptions
			 WHERE user_id=$1::uuid AND stripe_subscription_id <> $2 AND NOT duplicate
			   AND status IN ('active','trialing') AND (expires_at IS NULL OR expires_at > NOW())
			 LIMIT 1`, o.Metadata.UserID, o.ID).Scan(&other)
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			return "", "", err
		}
		if err == nil {
			slog.Error("payments: duplicate subscription detected, cancelling the newer one", "kept", other, "cancelled", o.ID)
			if _, err := tx.Exec(ctx, `
				UPDATE subscriptions SET duplicate=TRUE, status='canceled', expires_at=NOW(), grace_until=NULL, updated_at=NOW()
				 WHERE stripe_subscription_id=$1`, o.ID); err != nil {
				return "", "", err
			}
			cancel = o.ID
			// If its payment is already recorded, refund it now; otherwise the
			// invoice event that records it refunds it.
			var pi *string
			if err := tx.QueryRow(ctx, `
				SELECT stripe_id FROM payments WHERE stripe_subscription_id=$1 AND type='subscription' AND status='succeeded' LIMIT 1`, o.ID).Scan(&pi); err != nil && !errors.Is(err, pgx.ErrNoRows) {
				return "", "", err
			}
			if pi != nil {
				refund = *pi
			}
		}
	}
	// Lapsed perk: stop hiding the profile once no active tier remains.
	_, err = tx.Exec(ctx, `
		UPDATE profiles SET invisible=FALSE
		 WHERE user_id=$1::uuid AND invisible AND `+entitlements.ActiveTierSQL("$1::uuid")+` IS NULL`, o.Metadata.UserID)
	return cancel, refund, err
}

// onInvoicePaid records what a subscription charge paid for, so that a later
// refund or chargeback can end the right plan. Stripe has changed where the
// payment intent and the subscription sit on an invoice, so both shapes are read.
// It returns a payment to refund when the invoice belongs to a duplicate subscription.
func (s *Service) onInvoicePaid(ctx context.Context, tx pgx.Tx, raw json.RawMessage) (refund string, err error) {
	var o struct {
		ID            string `json:"id"`
		AmountPaid    int64  `json:"amount_paid"`
		Currency      string `json:"currency"`
		Subscription  string `json:"subscription"`
		PaymentIntent string `json:"payment_intent"`
		Payments      struct {
			Data []struct {
				Payment struct {
					PaymentIntent string `json:"payment_intent"`
				} `json:"payment"`
			} `json:"data"`
		} `json:"payments"`
		Parent struct {
			SubscriptionDetails struct {
				Subscription string            `json:"subscription"`
				Metadata     map[string]string `json:"metadata"`
			} `json:"subscription_details"`
		} `json:"parent"`
		SubscriptionDetails struct {
			Metadata map[string]string `json:"metadata"`
		} `json:"subscription_details"`
	}
	if err := json.Unmarshal(raw, &o); err != nil {
		return "", err
	}
	if o.AmountPaid <= 0 {
		return "", nil // a free trial invoice has nothing to refund
	}
	sub := o.Subscription
	if sub == "" {
		sub = o.Parent.SubscriptionDetails.Subscription
	}
	pi := o.PaymentIntent
	if pi == "" && len(o.Payments.Data) > 0 {
		pi = o.Payments.Data[0].Payment.PaymentIntent
	}
	if sub == "" || pi == "" {
		slog.Warn("payments: invoice without a subscription or payment intent not recorded", "invoice", o.ID)
		return "", nil
	}
	userID := o.SubscriptionDetails.Metadata["user_id"]
	if userID == "" {
		userID = o.Parent.SubscriptionDetails.Metadata["user_id"]
	}
	if userID == "" {
		// Fall back to the subscription we already know.
		err := tx.QueryRow(ctx, `SELECT user_id::text FROM subscriptions WHERE stripe_subscription_id=$1`, sub).Scan(&userID)
		if errors.Is(err, pgx.ErrNoRows) {
			slog.Warn("payments: invoice for an unknown subscription ignored", "invoice", o.ID)
			return "", nil
		}
		if err != nil {
			return "", err
		}
	}
	var exists bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM users WHERE id=$1::uuid)`, userID).Scan(&exists); err != nil || !exists {
		return "", err
	}
	tag, err := tx.Exec(ctx, `
		INSERT INTO payments (user_id, type, amount_cents, currency, stripe_id, status, stripe_subscription_id)
		VALUES ($1::uuid,'subscription',$2,$3,$4,'succeeded',$5)
		ON CONFLICT (stripe_id) WHERE stripe_id IS NOT NULL DO NOTHING`,
		userID, o.AmountPaid, o.Currency, pi, sub)
	if err != nil || tag.RowsAffected() == 0 {
		return "", err
	}
	// A charge for a subscription already found to be a duplicate is refunded.
	var dup bool
	if err := tx.QueryRow(ctx, `SELECT COALESCE((SELECT duplicate FROM subscriptions WHERE stripe_subscription_id=$1), FALSE)`, sub).Scan(&dup); err != nil {
		return "", err
	}
	if dup {
		return pi, nil
	}
	return "", nil
}

// onRefund undoes a payment that was refunded in full. A partial refund is only
// noted: it does not end a plan or take coins back.
func (s *Service) onRefund(ctx context.Context, tx pgx.Tx, raw json.RawMessage) (endAtStripe string, err error) {
	var o struct {
		ID             string `json:"id"`
		PaymentIntent  string `json:"payment_intent"`
		Amount         int64  `json:"amount"`
		AmountRefunded int64  `json:"amount_refunded"`
	}
	if err := json.Unmarshal(raw, &o); err != nil {
		return "", err
	}
	if o.PaymentIntent == "" || o.AmountRefunded < o.Amount || o.Amount == 0 {
		slog.Warn("payments: partial refund noted, no automatic clawback", "charge", o.ID)
		return "", nil
	}
	return s.reversePayment(ctx, tx, o.PaymentIntent, "refunded", "refund:"+o.ID)
}

// onDispute undoes a payment the cardholder has disputed with their bank. The
// money is already held back by then, so coins are taken back and a plan ends
// straight away rather than after the outcome.
func (s *Service) onDispute(ctx context.Context, tx pgx.Tx, raw json.RawMessage) (endAtStripe string, err error) {
	var o struct {
		ID            string `json:"id"`
		PaymentIntent string `json:"payment_intent"`
	}
	if err := json.Unmarshal(raw, &o); err != nil {
		return "", err
	}
	if o.ID == "" || o.PaymentIntent == "" {
		slog.Warn("payments: dispute without a payment intent ignored", "dispute", o.ID)
		return "", nil
	}
	return s.reversePayment(ctx, tx, o.PaymentIntent, "disputed", "dispute:"+o.ID)
}

// reversePayment marks a recorded payment as refunded or disputed and undoes
// what it bought: coins are taken back (the balance may go negative, and
// spending is blocked until it is positive again) and a subscription ends now.
// It returns the Stripe subscription to cancel, if there is one.
func (s *Service) reversePayment(ctx context.Context, tx pgx.Tx, paymentIntent, status, ledgerRef string) (string, error) {
	var userID, subID *string
	var typ string
	var coins int
	err := tx.QueryRow(ctx, `
		UPDATE payments SET status=$2
		 WHERE stripe_id=$1 AND type IN ('coins','subscription') AND status='succeeded'
		RETURNING user_id::text, type, COALESCE(coins,0), stripe_subscription_id`, paymentIntent, status).
		Scan(&userID, &typ, &coins, &subID)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", nil // not ours, or already reversed
	}
	if err != nil {
		return "", err
	}
	if userID == nil {
		return "", nil // the account was erased
	}
	switch typ {
	case "coins":
		if coins <= 0 {
			return "", nil
		}
		_, err = tx.Exec(ctx, `
			INSERT INTO coin_ledger (user_id, delta, reason, ref) VALUES ($1::uuid,$2,$3,$4)
			ON CONFLICT (ref) DO NOTHING`, *userID, -coins, ledgerRefReason(status), ledgerRef)
		return "", err
	case "subscription":
		if subID == nil {
			return "", nil
		}
		if _, err := tx.Exec(ctx, `
			UPDATE subscriptions SET status='canceled', expires_at=NOW(), cancel_at_period_end=FALSE,
			       grace_until=NULL, updated_at=NOW()
			 WHERE stripe_subscription_id=$1`, *subID); err != nil {
			return "", err
		}
		// Lapsed perk: stop hiding the profile once no active tier remains.
		if _, err := tx.Exec(ctx, `
			UPDATE profiles SET invisible=FALSE
			 WHERE user_id=$1::uuid AND invisible AND `+entitlements.ActiveTierSQL("$1::uuid")+` IS NULL`, *userID); err != nil {
			return "", err
		}
		return *subID, nil
	}
	return "", nil
}

func ledgerRefReason(status string) string {
	if status == "disputed" {
		return "dispute"
	}
	return "refund"
}
