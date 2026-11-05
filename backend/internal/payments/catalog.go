// Package payments handles subscriptions, coin purchases, gifts and Stripe
// webhooks. Prices are defined here, server-side: clients choose a catalog id
// and never supply an amount.
package payments

import (
	"errors"
	"time"

	"connectme/internal/entitlements"
)

const Currency = "usd"

// GracePeriod is how long a member keeps their plan after a renewal payment
// fails, while Stripe retries the card.
const GracePeriod = 3 * 24 * time.Hour

var (
	ErrNotFound          = errors.New("not found")
	ErrNotConfigured     = errors.New("payments are not configured")
	ErrAlreadySubscribed = errors.New("already subscribed; cancel the current plan first")
	ErrNoSubscription    = errors.New("no active subscription")
	ErrInsufficient      = errors.New("not enough coins")
	ErrNoCustomer        = errors.New("no billing account yet")
)

type ValidationError struct{ Msg string }

func (e ValidationError) Error() string { return e.Msg }

// TierPrice is a monthly subscription price in cents.
type TierPrice struct {
	Tier  entitlements.Tier
	Name  string
	Cents int64
}

// PlanInfo is a subscription plan as shown to a member before they buy: the
// price and how often it renews come from the catalog, so the app never has to
// guess or hard-code them.
type PlanInfo struct {
	Tier     entitlements.Tier `json:"tier"`
	Name     string            `json:"name"`
	Cents    int64             `json:"price_cents"`
	Currency string            `json:"currency"`
	Interval string            `json:"interval"` // "month": every plan renews monthly until cancelled
}

// Plans lists the subscription plans, cheapest first.
func Plans() []PlanInfo {
	var out []PlanInfo
	for _, t := range []entitlements.Tier{entitlements.Silver, entitlements.Gold, entitlements.Platinum} {
		p := tierPrices[t]
		out = append(out, PlanInfo{Tier: t, Name: p.Name, Cents: p.Cents, Currency: Currency, Interval: "month"})
	}
	return out
}

var tierPrices = map[entitlements.Tier]TierPrice{
	entitlements.Silver:   {entitlements.Silver, "ConnectMe Silver", 999},
	entitlements.Gold:     {entitlements.Gold, "ConnectMe Gold", 1999},
	entitlements.Platinum: {entitlements.Platinum, "ConnectMe Platinum", 3999},
}

// CoinPack is a one-off coin purchase.
type CoinPack struct {
	ID    string `json:"id"`
	Coins int    `json:"coins"`
	Cents int64  `json:"price_cents"`
}

// coinPacks span the spec's $0.99 - $99.99 range.
var coinPacks = []CoinPack{
	{"starter", 50, 99},
	{"small", 275, 499},
	{"medium", 600, 999},
	{"large", 1650, 2499},
	{"mega", 3500, 4999},
	{"whale", 7500, 9999},
}

func PackByID(id string) (CoinPack, bool) {
	for _, p := range coinPacks {
		if p.ID == id {
			return p, true
		}
	}
	return CoinPack{}, false
}

func Packs() []CoinPack { return append([]CoinPack(nil), coinPacks...) }

func Price(t entitlements.Tier) (TierPrice, bool) {
	p, ok := tierPrices[t]
	return p, ok
}
