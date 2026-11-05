package integration

import (
	"context"
	"encoding/json"
	"net/url"
	"strings"
	"testing"
	"time"

	"connectme/internal/entitlements"
	"connectme/internal/payments"
)

func TestCheckoutUsesServerSidePrices(t *testing.T) {
	e, st := needPay(t)
	u := e.user("Buyer")

	// Clients choose a catalog id; they cannot send an amount or a return URL.
	for name, body := range map[string]map[string]any{
		"amount smuggled": {"pack_id": "starter", "amount": 1},
		"redirect":        {"pack_id": "starter", "success_url": "https://evil.example"},
		"unknown pack":    {"pack_id": "free_money"},
	} {
		if c, _ := e.call("POST", "/payments/coins", body, u); c != 400 && c != 422 {
			t.Errorf("%s accepted: %d", name, c)
		}
	}
	c, b := e.call("POST", "/payments/coins", map[string]any{"pack_id": "medium"}, u)
	if c != 201 || !strings.Contains(string(b), "https://checkout.stripe.test/") {
		t.Fatalf("coins checkout: %d %s", c, b)
	}
	f := st.last()
	if f.Get("mode") != "payment" || f.Get("line_items[0][price_data][unit_amount]") != "999" ||
		f.Get("metadata[user_id]") != u || f.Get("metadata[pack_id]") != "medium" ||
		f.Get("success_url") != "connectme://ok" || f.Get("client_reference_id") != u {
		t.Fatalf("session params: %v", f)
	}

	c, _ = e.call("POST", "/payments/subscribe", map[string]any{"tier": "gold"}, u)
	f = st.last()
	if c != 201 || f.Get("mode") != "subscription" || f.Get("line_items[0][price_data][unit_amount]") != "1999" ||
		f.Get("line_items[0][price_data][recurring][interval]") != "month" ||
		f.Get("subscription_data[metadata][user_id]") != u || f.Get("subscription_data[metadata][tier]") != "gold" {
		t.Fatalf("subscription session: %d %v", c, f)
	}
	if c, _ := e.call("POST", "/payments/subscribe", map[string]any{"tier": "diamond"}, u); c != 422 {
		t.Fatalf("unknown tier: %d", c)
	}
	if c, _ := e.call("POST", "/payments/coins", map[string]any{"pack_id": "starter"}, e.newUser("user", false, "Unv")); c != 422 {
		t.Fatalf("unverified buyer: %d", c)
	}
}

func TestWebhookSecurity(t *testing.T) {
	e, _ := needPay(t)
	u := e.user("Payer")
	body, _ := json.Marshal(map[string]any{"id": uniq("evt"), "type": "checkout.session.completed",
		"data": map[string]any{"object": map[string]any{"id": uniq("cs"), "mode": "payment", "payment_status": "paid",
			"amount_total": 99, "currency": "usd", "metadata": map[string]string{"user_id": u, "pack_id": "starter"}}}})

	if c := e.webhookRaw(body, ""); c != 400 {
		t.Fatalf("unsigned: %d", c)
	}
	if c := e.webhookRaw(body, payments.SignPayload(body, "whsec_wrong", time.Now())); c != 400 {
		t.Fatalf("wrong secret: %d", c)
	}
	if c := e.webhookRaw(body, payments.SignPayload(body, whSecret, time.Now().Add(-10*time.Minute))); c != 400 {
		t.Fatalf("replayed old signature: %d", c)
	}
	tampered := append([]byte(nil), body...)
	tampered[len(tampered)-3] = '9'
	if c := e.webhookRaw(tampered, payments.SignPayload(body, whSecret, time.Now())); c != 400 {
		t.Fatalf("tampered body: %d", c)
	}
	if e.coins(u) != 0 {
		t.Fatal("a rejected webhook granted coins")
	}
	if c := e.webhookRaw(body, payments.SignPayload(body, whSecret, time.Now())); c != 200 {
		t.Fatalf("valid: %d", c)
	}
	if e.coins(u) != 50 {
		t.Fatalf("coins after valid event: %d want 50", e.coins(u))
	}
}

func TestWebhookWithoutSecretIsRefused(t *testing.T) {
	e := setup(t) // default config: no Stripe at all
	body := []byte(`{"id":"evt_x","type":"charge.refunded","data":{"object":{}}}`)
	if c := e.webhookRaw(body, payments.SignPayload(body, "", time.Now())); c != 503 {
		t.Fatalf("webhook with no secret configured: %d want 503", c)
	}
	u := e.user("Nobody")
	if c, _ := e.call("POST", "/payments/coins", map[string]any{"pack_id": "starter"}, u); c != 503 {
		t.Fatalf("checkout with no Stripe configured: %d want 503", c)
	}
}

func TestCoinsGrantedExactlyOnce(t *testing.T) {
	e, _ := needPay(t)
	u := e.user("Once")
	session := uniq("cs_once")
	obj := map[string]any{"id": session, "mode": "payment", "payment_status": "paid", "payment_intent": uniq("pi"),
		"amount_total": 499, "currency": "usd", "metadata": map[string]string{"user_id": u, "pack_id": "small"}}

	evt := uniq("evt")
	e.event(evt, "checkout.session.completed", obj)
	if c := e.event(evt, "checkout.session.completed", obj); c != 200 { // Stripe retry of the same event
		t.Fatalf("replay: %d", c)
	}
	// The same session announced by a different event must not double-credit.
	e.event(uniq("evt"), "checkout.session.async_payment_succeeded", obj)
	if got := e.coins(u); got != 275 {
		t.Fatalf("coins = %d, want exactly 275", got)
	}

	// Unpaid, wrong amount, unknown pack, subscription-mode: nothing granted.
	bad := []map[string]any{
		{"id": uniq("cs"), "mode": "payment", "payment_status": "unpaid", "amount_total": 499, "currency": "usd",
			"metadata": map[string]string{"user_id": u, "pack_id": "small"}},
		{"id": uniq("cs"), "mode": "payment", "payment_status": "paid", "amount_total": 100, "currency": "usd",
			"metadata": map[string]string{"user_id": u, "pack_id": "mega"}},
		{"id": uniq("cs"), "mode": "payment", "payment_status": "paid", "amount_total": 499, "currency": "usd",
			"metadata": map[string]string{"user_id": u, "pack_id": "nonexistent"}},
		{"id": uniq("cs"), "mode": "subscription", "payment_status": "paid", "amount_total": 499, "currency": "usd",
			"metadata": map[string]string{"user_id": u, "pack_id": "small"}},
	}
	for i, o := range bad {
		if c := e.event(uniq("evt"), "checkout.session.completed", o); c != 200 {
			t.Fatalf("bad case %d should be acknowledged: %d", i, c)
		}
	}
	if got := e.coins(u); got != 275 {
		t.Fatalf("invalid checkouts changed the balance: %d", got)
	}
	if c := e.event(uniq("evt"), "some.unknown.event", map[string]any{}); c != 200 {
		t.Fatalf("unknown event type: %d", c)
	}
}

func TestSubscriptionLifecycleAndCancel(t *testing.T) {
	e, st := needPay(t)
	u := e.user("Sub")

	acct := func() (tier string, perks map[string]any, body []byte) {
		_, b := e.call("GET", "/payments/balance", nil, u)
		var a struct {
			Tier  string
			Perks map[string]any
		}
		decodeInto(t, b, &a)
		return a.Tier, a.Perks, b
	}
	if tier, _, _ := acct(); tier != "" {
		t.Fatalf("new user tier %q", tier)
	}

	sub := e.subscribe(u, "gold", "active", 30*24*time.Hour)
	tier, perks, _ := acct()
	if tier != "gold" || perks["see_who_liked_you"] != true || perks["vip_badge"] != false || perks["unlimited_likes"] != true {
		t.Fatalf("gold perks: %s %v", tier, perks)
	}
	if c, _ := e.call("POST", "/payments/subscribe", map[string]any{"tier": "platinum"}, u); c != 409 {
		t.Fatalf("second subscription must be refused: %d", c)
	}

	// Cancel is requested from Stripe; the local tier only changes on its webhook.
	if c, _ := e.call("POST", "/payments/cancel", nil, u); c != 202 || len(st.cancels) != 1 || st.cancels[0] != sub {
		t.Fatalf("cancel: cancels=%v", st.cancels)
	}
	if tier, _, _ := acct(); tier != "gold" {
		t.Fatalf("tier must stay until the period ends, got %q", tier)
	}
	// Stripe reports it set to cancel at period end, then the subscription ends.
	e.event(uniq("evt"), "customer.subscription.updated", map[string]any{"id": sub, "status": "active",
		"cancel_at_period_end": true, "current_period_end": time.Now().Add(24 * time.Hour).Unix(),
		"metadata": map[string]string{"user_id": u, "tier": "gold"}})
	if _, _, b := acct(); !strings.Contains(string(b), `"cancels_at_period_end":true`) {
		t.Fatalf("cancellation flag missing: %s", b)
	}
	e.subEvent("customer.subscription.deleted", sub, u, "gold", "canceled", 0)
	if tier, _, _ := acct(); tier != "" {
		t.Fatalf("tier after deletion: %q", tier)
	}
	if c, _ := e.call("POST", "/payments/cancel", nil, u); c != 404 {
		t.Fatalf("cancel with no subscription: %d", c)
	}

	// An unpaid/expired period is not an entitlement.
	u2 := e.user("Lapsed")
	e.subscribe(u2, "platinum", "active", -time.Hour)
	_, b := e.call("GET", "/payments/balance", nil, u2)
	if !strings.Contains(string(b), `"tier":""`) {
		t.Fatalf("expired subscription still entitles: %s", b)
	}
	// A failed renewal is entitled only while its grace period runs.
	u3 := e.user("PastDue")
	e.subscribe(u3, "silver", "past_due", 24*time.Hour)
	if _, b := e.call("GET", "/payments/balance", nil, u3); !strings.Contains(string(b), `"tier":"silver"`) {
		t.Fatalf("past_due inside its grace period must still entitle: %s", b)
	}
	e.exec(`UPDATE subscriptions SET grace_until = NOW() - INTERVAL '1 minute' WHERE user_id=$1`, u3)
	if _, b := e.call("GET", "/payments/balance", nil, u3); !strings.Contains(string(b), `"tier":""`) {
		t.Fatalf("past_due after its grace period must not entitle: %s", b)
	}
}

func TestFailedRenewalKeepsThePlanDuringGrace(t *testing.T) {
	e, st := needPay(t)
	u := e.user("Renewal")
	account := func() (tier string, issue *time.Time) {
		_, b := e.call("GET", "/payments/balance", nil, u)
		var a struct {
			Tier              string     `json:"tier"`
			PaymentIssueUntil *time.Time `json:"payment_issue_until"`
		}
		decodeInto(t, b, &a)
		return a.Tier, a.PaymentIssueUntil
	}
	graceUntil := func() string {
		var g *string
		if err := e.db.QueryRow(context.Background(), `SELECT grace_until::text FROM subscriptions WHERE user_id=$1`, u).Scan(&g); err != nil {
			t.Fatal(err)
		}
		if g == nil {
			return ""
		}
		return *g
	}

	sub := e.subscribe(u, "gold", "active", 24*time.Hour)
	if tier, issue := account(); tier != "gold" || issue != nil {
		t.Fatalf("healthy plan: %q %v", tier, issue)
	}

	// The renewal fails: the plan stays, with a visible deadline about three days out.
	e.subEvent("customer.subscription.updated", sub, u, "gold", "past_due", 0)
	tier, issue := account()
	if tier != "gold" {
		t.Fatalf("a failed renewal must not end the plan at once, tier %q", tier)
	}
	if issue == nil || time.Until(*issue) < 71*time.Hour || time.Until(*issue) > 73*time.Hour {
		t.Fatalf("payment_issue_until = %v, want about 72h from now", issue)
	}
	first := graceUntil()

	// Stripe's retries report the same failure again: the deadline does not move.
	e.subEvent("customer.subscription.updated", sub, u, "gold", "past_due", 0)
	if graceUntil() != first {
		t.Fatalf("a repeat of the same failure extended the grace period: %s -> %s", first, graceUntil())
	}

	// A member can still cancel while the payment is failing.
	if c, _ := e.call("POST", "/payments/cancel", nil, u); c != 202 || len(st.cancels) != 1 {
		t.Fatalf("cancel during grace: %d %v", c, st.cancels)
	}

	// The grace period runs out: the plan ends.
	e.exec(`UPDATE subscriptions SET grace_until = NOW() - INTERVAL '1 minute' WHERE user_id=$1`, u)
	if tier, _ := account(); tier != "" {
		t.Fatalf("after the grace period the plan must end, tier %q", tier)
	}

	// The payment finally goes through: the plan is back and the notice is gone.
	e.subEvent("customer.subscription.updated", sub, u, "gold", "active", 30*24*time.Hour)
	if tier, issue := account(); tier != "gold" || issue != nil {
		t.Fatalf("recovered plan: %q %v", tier, issue)
	}
	if graceUntil() != "" {
		t.Fatalf("grace_until not cleared after payment: %s", graceUntil())
	}
}

func TestRefundClawsBackCoins(t *testing.T) {
	e, _ := needPay(t)
	u := e.user("Refunded")
	pi := uniq("pi_refund")
	e.event(uniq("evt"), "checkout.session.completed", map[string]any{"id": uniq("cs"), "mode": "payment",
		"payment_status": "paid", "payment_intent": pi, "amount_total": 999, "currency": "usd",
		"metadata": map[string]string{"user_id": u, "pack_id": "medium"}})
	if e.coins(u) != 600 {
		t.Fatalf("setup: %d", e.coins(u))
	}
	e.grant(u, 0+1) // 601 total; the user then spends 5 (superlike) before the refund
	ref := map[string]any{"id": uniq("ch"), "payment_intent": pi, "amount": 999, "amount_refunded": 400}
	e.event(uniq("evt"), "charge.refunded", ref) // partial refund: no automatic clawback
	if e.coins(u) != 601 {
		t.Fatalf("partial refund must not claw back automatically: %d", e.coins(u))
	}
	ref["amount_refunded"] = 999
	evt := uniq("evt")
	e.event(evt, "charge.refunded", ref)
	e.event(evt, "charge.refunded", ref)
	e.event(uniq("evt"), "charge.refunded", ref) // same charge, new event id
	if got := e.coins(u); got != 1 {
		t.Fatalf("after full refund balance = %d, want 1", got)
	}
}

// invoicePaid is the invoice event Stripe sends when a subscription charge succeeds.
func (e *env) invoicePaid(sub, uid, pi string, cents int64) {
	e.t.Helper()
	if c := e.event(uniq("evt"), "invoice.paid", map[string]any{
		"id": uniq("in"), "subscription": sub, "payment_intent": pi, "amount_paid": cents, "currency": "usd",
		"subscription_details": map[string]any{"metadata": map[string]string{"user_id": uid}},
	}); c != 200 {
		e.t.Fatalf("invoice.paid: %d", c)
	}
}

func (e *env) tierOf(uid string) string {
	e.t.Helper()
	_, b := e.call("GET", "/payments/balance", nil, uid)
	var a struct{ Tier string }
	decodeInto(e.t, b, &a)
	return a.Tier
}

func TestFullRefundEndsTheSubscriptionAndStopsBilling(t *testing.T) {
	e, st := needPay(t)
	u := e.user("RefundedPlan")
	sub := e.subscribe(u, "gold", "active", 30*24*time.Hour)
	pi := uniq("pi_sub")
	e.invoicePaid(sub, u, pi, 1999)
	if e.count(`SELECT COUNT(*) FROM payments WHERE user_id=$1::uuid AND type='subscription' AND stripe_subscription_id=$2 AND status='succeeded'`, u, sub) != 1 {
		t.Fatal("the subscription charge was not recorded")
	}
	// A second event for the same invoice does not record it twice.
	e.invoicePaid(sub, u, pi, 1999)
	if e.count(`SELECT COUNT(*) FROM payments WHERE stripe_id=$1`, pi) != 1 {
		t.Fatal("a repeated invoice was recorded twice")
	}

	// A partial refund leaves the plan alone.
	e.event(uniq("evt"), "charge.refunded", map[string]any{"id": uniq("ch"), "payment_intent": pi, "amount": 1999, "amount_refunded": 500})
	if e.tierOf(u) != "gold" || len(st.cancels) != 0 {
		t.Fatalf("a partial refund must not end the plan: tier %q cancels %v", e.tierOf(u), st.cancels)
	}

	// A full refund ends it now and cancels it at Stripe so it cannot bill again.
	full := map[string]any{"id": uniq("ch"), "payment_intent": pi, "amount": 1999, "amount_refunded": 1999}
	evt := uniq("evt")
	e.event(evt, "charge.refunded", full)
	if tier := e.tierOf(u); tier != "" {
		t.Fatalf("a refunded plan must end, tier %q", tier)
	}
	if len(st.cancels) != 1 || st.cancels[0] != sub {
		t.Fatalf("the subscription must be cancelled at Stripe once: %v", st.cancels)
	}
	// Stripe delivers the same event again: nothing more happens.
	e.event(evt, "charge.refunded", full)
	if len(st.cancels) != 1 {
		t.Fatalf("a replayed refund cancelled again: %v", st.cancels)
	}
	if e.count(`SELECT COUNT(*) FROM payments WHERE stripe_id=$1 AND status='refunded'`, pi) != 1 {
		t.Fatal("the payment was not marked refunded")
	}
}

func TestChargebackTakesCoinsBackAndEndsAPlan(t *testing.T) {
	e, st := needPay(t)

	// Coins: a dispute takes them back, once, even if the dispute event repeats.
	u := e.user("DisputedCoins")
	pi := uniq("pi_coins")
	e.event(uniq("evt"), "checkout.session.completed", map[string]any{"id": uniq("cs"), "mode": "payment",
		"payment_status": "paid", "payment_intent": pi, "amount_total": 999, "currency": "usd",
		"metadata": map[string]string{"user_id": u, "pack_id": "medium"}})
	if e.coins(u) != 600 {
		t.Fatalf("setup: %d", e.coins(u))
	}
	dispute := map[string]any{"id": uniq("dp"), "payment_intent": pi, "amount": 999}
	e.event(uniq("evt"), "charge.dispute.created", dispute)
	e.event(uniq("evt"), "charge.dispute.created", dispute) // a different event for the same dispute
	if e.coins(u) != 0 {
		t.Fatalf("a dispute must take the coins back exactly once, balance %d", e.coins(u))
	}

	// A plan: a dispute ends it and cancels it at Stripe.
	p := e.user("DisputedPlan")
	sub := e.subscribe(p, "platinum", "active", 30*24*time.Hour)
	spi := uniq("pi_plan")
	e.invoicePaid(sub, p, spi, 3999)
	e.event(uniq("evt"), "charge.dispute.created", map[string]any{"id": uniq("dp"), "payment_intent": spi})
	if e.tierOf(p) != "" {
		t.Fatalf("a disputed plan must end, tier %q", e.tierOf(p))
	}
	if len(st.cancels) != 1 || st.cancels[0] != sub {
		t.Fatalf("a disputed plan must be cancelled at Stripe: %v", st.cancels)
	}

	// A charge that is not ours changes nothing and is acknowledged.
	if c := e.event(uniq("evt"), "charge.dispute.created", map[string]any{"id": uniq("dp"), "payment_intent": "pi_somebody_else"}); c != 200 {
		t.Fatalf("a stranger's dispute must be acknowledged: %d", c)
	}
}

func TestNewerInvoiceShapeIsRecordedToo(t *testing.T) {
	e, st := needPay(t)
	u := e.user("NewShape")
	sub := e.subscribe(u, "silver", "active", 30*24*time.Hour)
	pi := uniq("pi_new")
	if c := e.event(uniq("evt"), "invoice.paid", map[string]any{
		"id": uniq("in"), "amount_paid": 999, "currency": "usd",
		"parent":   map[string]any{"subscription_details": map[string]any{"subscription": sub, "metadata": map[string]string{"user_id": u}}},
		"payments": map[string]any{"data": []map[string]any{{"payment": map[string]any{"payment_intent": pi}}}},
	}); c != 200 {
		t.Fatalf("invoice.paid: %d", c)
	}
	e.event(uniq("evt"), "charge.refunded", map[string]any{"id": uniq("ch"), "payment_intent": pi, "amount": 999, "amount_refunded": 999})
	if e.tierOf(u) != "" || len(st.cancels) != 1 {
		t.Fatalf("a refund of a newer-shaped invoice must end the plan: tier %q cancels %v", e.tierOf(u), st.cancels)
	}
}

func TestAFreeTrialInvoiceRecordsNothing(t *testing.T) {
	e, _ := needPay(t)
	u := e.user("Trial")
	sub := e.subscribe(u, "gold", "trialing", 7*24*time.Hour)
	e.invoicePaid(sub, u, uniq("pi_zero"), 0)
	if e.count(`SELECT COUNT(*) FROM payments WHERE user_id=$1::uuid AND type='subscription'`, u) != 0 {
		t.Fatal("a zero-amount invoice must not be recorded")
	}
}

func TestCheckoutAsksStripeToCollectTaxOnlyWhenTurnedOn(t *testing.T) {
	e, st := needPay(t)
	u := e.user("Taxless")
	if c, _ := e.call("POST", "/payments/coins", map[string]any{"pack_id": "medium"}, u); c != 200 && c != 201 {
		t.Fatalf("coins checkout: %d", c)
	}
	if f := st.last(); f.Get("automatic_tax[enabled]") != "" || f.Get("billing_address_collection") != "" {
		t.Fatalf("tax must be off unless it is turned on: %v", f)
	}

	e.withTax("inclusive")
	for _, req := range []struct{ path, key, val string }{
		{"/payments/coins", "pack_id", "medium"},
		{"/payments/subscribe", "tier", "silver"},
	} {
		if c, _ := e.call("POST", req.path, map[string]any{req.key: req.val}, u); c != 200 && c != 201 {
			t.Fatalf("%s: %d", req.path, c)
		}
		f := st.last()
		if f.Get("automatic_tax[enabled]") != "true" || f.Get("billing_address_collection") != "required" ||
			f.Get("line_items[0][price_data][tax_behavior]") != "inclusive" ||
			f.Get("line_items[0][price_data][product_data][tax_code]") != "txcd_10000000" {
			t.Fatalf("%s: tax settings missing from the Stripe checkout: %v", req.path, f)
		}
	}
}

func TestCoinsAreGrantedForThePriceBeforeTax(t *testing.T) {
	e, _ := needPay(t)
	u := e.user("TaxPayer")
	pay := func(subtotal, total int64) int {
		return e.event(uniq("evt"), "checkout.session.completed", map[string]any{"id": uniq("cs"), "mode": "payment",
			"payment_status": "paid", "payment_intent": uniq("pi"), "amount_subtotal": subtotal, "amount_total": total,
			"currency": "usd", "metadata": map[string]string{"user_id": u, "pack_id": "medium"}})
	}
	// $9.99 pack, $1.00 tax paid on top: the buyer paid $10.99 and still gets the coins.
	pay(999, 1099)
	if e.coins(u) != 600 {
		t.Fatalf("a purchase with tax on top must still grant the coins, balance %d", e.coins(u))
	}
	// A price below the catalog is still refused, whatever the total says.
	pay(500, 999)
	if e.coins(u) != 600 {
		t.Fatalf("a cheaper pack must not grant the dearer one's coins, balance %d", e.coins(u))
	}
	// The recorded payment is what was actually paid, tax included.
	if e.count(`SELECT COUNT(*) FROM payments WHERE user_id=$1::uuid AND type='coins' AND amount_cents=1099`, u) != 1 {
		t.Fatal("the payment should be recorded with the tax-inclusive amount")
	}
}

func (e *env) trialOffered(uid string) int {
	e.t.Helper()
	_, b := e.call("GET", "/payments/balance", nil, uid)
	var a struct {
		TrialDaysOffered int `json:"trial_days_offered"`
	}
	decodeInto(e.t, b, &a)
	return a.TrialDaysOffered
}

func TestTrialsAndPromoCodesAreOffByDefault(t *testing.T) {
	e, st := needPay(t)
	u := e.user("NoTrial")
	if e.trialOffered(u) != 0 {
		t.Fatal("no trial should be offered unless it is turned on")
	}
	if c, _ := e.call("POST", "/payments/subscribe", map[string]any{"tier": "silver"}, u); c != 200 && c != 201 {
		t.Fatalf("subscribe: %d", c)
	}
	f := st.last()
	if f.Get("subscription_data[trial_period_days]") != "" || f.Get("allow_promotion_codes") != "" {
		t.Fatalf("no trial or promo box by default: %v", f)
	}
}

func TestFirstSubscriptionGetsTheTrialOnlyOnce(t *testing.T) {
	e, st := needPay(t)
	e.withTrial(7, true)
	u := e.user("FirstTimer")

	if e.trialOffered(u) != 7 {
		t.Fatalf("a first-time member should be offered the trial, got %d days", e.trialOffered(u))
	}
	if c, _ := e.call("POST", "/payments/subscribe", map[string]any{"tier": "gold"}, u); c != 200 && c != 201 {
		t.Fatalf("subscribe: %d", c)
	}
	f := st.last()
	if f.Get("subscription_data[trial_period_days]") != "7" || f.Get("payment_method_collection") != "always" || f.Get("allow_promotion_codes") != "true" {
		t.Fatalf("trial, card-up-front and promo box expected on the first subscription: %v", f)
	}

	// Coin packs never get a trial or a promo box.
	if c, _ := e.call("POST", "/payments/coins", map[string]any{"pack_id": "small"}, u); c != 200 && c != 201 {
		t.Fatalf("coins: %d", c)
	}
	if f := st.last(); f.Get("subscription_data[trial_period_days]") != "" || f.Get("allow_promotion_codes") != "" {
		t.Fatalf("coin packs must not carry a trial or promo box: %v", f)
	}

	// The member is trialing: they have the plan's perks while it runs.
	sub := e.subscribe(u, "gold", "trialing", 7*24*time.Hour)
	if e.tierOf(u) != "gold" {
		t.Fatalf("a trialing member has the plan, got %q", e.tierOf(u))
	}
	// Once they have had a subscription, even a cancelled one, the trial is used up.
	e.subEvent("customer.subscription.deleted", sub, u, "gold", "canceled", 0)
	if e.trialOffered(u) != 0 {
		t.Fatalf("the trial must not be offered a second time, got %d", e.trialOffered(u))
	}
	if c, _ := e.call("POST", "/payments/subscribe", map[string]any{"tier": "gold"}, u); c != 200 && c != 201 {
		t.Fatalf("subscribe again: %d", c)
	}
	if f := st.last(); f.Get("subscription_data[trial_period_days]") != "" {
		t.Fatalf("a returning member must not get a trial: %v", f)
	}
	// A member who is already subscribed is not offered one either.
	other := e.user("Subscribed")
	e.subscribe(other, "silver", "active", 24*time.Hour)
	if e.trialOffered(other) != 0 {
		t.Fatal("a subscribed member is not offered a trial")
	}
}

func TestBalanceTellsTheAppTheRealPricesAndRenewalTerms(t *testing.T) {
	e, _ := needPay(t)
	u := e.user("Reader")
	type plan struct {
		Tier     string `json:"tier"`
		Cents    int64  `json:"price_cents"`
		Currency string `json:"currency"`
		Interval string `json:"interval"`
	}
	read := func() ([]plan, bool) {
		_, b := e.call("GET", "/payments/balance", nil, u)
		var a struct {
			Plans    []plan `json:"plans"`
			TaxExtra bool   `json:"tax_extra"`
		}
		decodeInto(t, b, &a)
		return a.Plans, a.TaxExtra
	}
	plans, extra := read()
	want := map[string]int64{"silver": 999, "gold": 1999, "platinum": 3999}
	if len(plans) != 3 {
		t.Fatalf("expected three plans, got %d", len(plans))
	}
	for _, p := range plans {
		if p.Cents != want[p.Tier] || p.Currency != "usd" || p.Interval != "month" {
			t.Fatalf("plan %s: %+v", p.Tier, p)
		}
		// What the app shows must be what Stripe is asked to charge.
		price, _ := payments.Price(entitlements.Tier(p.Tier))
		if price.Cents != p.Cents {
			t.Fatalf("balance says %d for %s but the checkout charges %d", p.Cents, p.Tier, price.Cents)
		}
	}
	if extra {
		t.Fatal("tax is not added on top unless automatic tax is on with exclusive prices")
	}
	e.withTax("exclusive")
	if _, extra := read(); !extra {
		t.Fatal("with exclusive tax on, the app must be told tax is added at checkout")
	}
	e.withTax("inclusive")
	if _, extra := read(); extra {
		t.Fatal("with inclusive tax the price already contains it")
	}
}

func TestASecondCheckoutClosesTheFirst(t *testing.T) {
	e, st := needPay(t)
	u := e.user("Impatient")
	post := func(tier string) {
		t.Helper()
		if c, _ := e.call("POST", "/payments/subscribe", map[string]any{"tier": tier}, u); c != 200 && c != 201 {
			t.Fatalf("subscribe %s: %d", tier, c)
		}
	}
	post("gold")
	if len(st.expired) != 0 {
		t.Fatalf("the first checkout has nothing to close: %v", st.expired)
	}
	post("silver") // the member changed their mind, or double-tapped
	if len(st.expired) != 1 || st.expired[0] != "cs_test_1" {
		t.Fatalf("the earlier checkout must be closed so it cannot also be paid: %v", st.expired)
	}
	post("gold")
	if len(st.expired) != 2 || st.expired[1] != "cs_test_2" {
		t.Fatalf("only the latest checkout stays open: %v", st.expired)
	}
	if e.count(`SELECT COUNT(*) FROM open_checkouts WHERE user_id=$1::uuid AND session_id='cs_test_3'`, u) != 1 {
		t.Fatal("the open checkout should be the latest one")
	}
	// Paying it finishes it.
	e.event(uniq("evt"), "checkout.session.completed", map[string]any{"id": "cs_test_3", "mode": "subscription", "payment_status": "paid"})
	if e.count(`SELECT COUNT(*) FROM open_checkouts WHERE user_id=$1::uuid`, u) != 0 {
		t.Fatal("a paid checkout is no longer open")
	}
	post("gold")
	// This one had nothing to expire (the paid session was forgotten), and expiring a finished one is harmless.
	if len(st.expired) != 2 {
		t.Fatalf("a finished checkout must not be expired again: %v", st.expired)
	}
}

func TestADoubleSubscriptionIsCancelledAndRefunded(t *testing.T) {
	// Two orders Stripe may deliver in: plan first then charge, or charge first then plan.
	for _, chargeFirst := range []bool{false, true} {
		e, st := needPay(t)
		u := e.user("DoublePayer")
		first := e.subscribe(u, "gold", "active", 30*24*time.Hour)
		e.invoicePaid(first, u, uniq("pi_first"), 1999)

		second, pi2 := uniq("sub"), uniq("pi_second")
		if chargeFirst {
			e.invoicePaid(second, u, pi2, 999)
		}
		e.subEvent("customer.subscription.created", second, u, "silver", "active", 30*24*time.Hour)
		if !chargeFirst {
			e.invoicePaid(second, u, pi2, 999)
		}

		if e.tierOf(u) != "gold" {
			t.Fatalf("chargeFirst=%v: the earlier plan must stay, tier %q", chargeFirst, e.tierOf(u))
		}
		if e.count(`SELECT COUNT(*) FROM subscriptions WHERE stripe_subscription_id=$1 AND duplicate AND status='canceled'`, second) != 1 {
			t.Fatalf("chargeFirst=%v: the second subscription was not marked as a cancelled duplicate", chargeFirst)
		}
		if len(st.cancels) != 1 || st.cancels[0] != second {
			t.Fatalf("chargeFirst=%v: the duplicate must be cancelled at Stripe: %v", chargeFirst, st.cancels)
		}
		if len(st.refunds) != 1 || st.refunds[0] != pi2 {
			t.Fatalf("chargeFirst=%v: the duplicate's payment must be refunded: %v", chargeFirst, st.refunds)
		}
	}
}

func TestALateSubscriptionEventDoesNotUndoNewerState(t *testing.T) {
	e, _ := needPay(t)
	u := e.user("OutOfOrder")
	sub := uniq("sub")
	t0 := time.Now().Add(-time.Hour)
	obj := func(status string) map[string]any {
		return map[string]any{"id": sub, "status": status, "cancel_at_period_end": false,
			"current_period_end": time.Now().Add(30 * 24 * time.Hour).Unix(),
			"metadata":           map[string]string{"user_id": u, "tier": "gold"}}
	}
	e.eventAt(uniq("evt"), "customer.subscription.updated", obj("active"), t0.Add(10*time.Minute))
	if e.tierOf(u) != "gold" {
		t.Fatalf("setup: %q", e.tierOf(u))
	}
	// An older event ("the renewal failed") arrives after the newer one ("it is active").
	e.eventAt(uniq("evt"), "customer.subscription.updated", obj("past_due"), t0)
	var status string
	if err := e.db.QueryRow(context.Background(), `SELECT status FROM subscriptions WHERE stripe_subscription_id=$1`, sub).Scan(&status); err != nil || status != "active" {
		t.Fatalf("a late older event must be ignored, status %q (%v)", status, err)
	}
	if e.count(`SELECT COUNT(*) FROM subscriptions WHERE stripe_subscription_id=$1 AND grace_until IS NOT NULL`, sub) != 0 {
		t.Fatal("a late older event started a grace period")
	}
	// A newer event still applies.
	e.eventAt(uniq("evt"), "customer.subscription.updated", obj("canceled"), t0.Add(20*time.Minute))
	if e.tierOf(u) != "" {
		t.Fatalf("a newer event must still apply, tier %q", e.tierOf(u))
	}
}

func (e *env) completedCheckout(uid, mode, customer string) {
	e.t.Helper()
	obj := map[string]any{"id": uniq("cs"), "mode": mode, "payment_status": "paid", "customer": customer,
		"metadata": map[string]string{"user_id": uid}}
	if c := e.event(uniq("evt"), "checkout.session.completed", obj); c != 200 {
		e.t.Fatalf("checkout.session.completed: %d", c)
	}
}

func TestTheStripeCustomerIsRememberedAndReused(t *testing.T) {
	e, st := needPay(t)
	u := e.user("Regular")
	buy := func(path, key, val string) url.Values {
		t.Helper()
		if c, _ := e.call("POST", path, map[string]any{key: val}, u); c != 200 && c != 201 {
			t.Fatalf("%s: %d", path, c)
		}
		return st.last()
	}
	// First time: no customer yet, so Stripe is asked to create one for next time.
	if f := buy("/payments/coins", "pack_id", "small"); f.Get("customer") != "" || f.Get("customer_creation") != "always" {
		t.Fatalf("a first coin checkout should create a customer: %v", f)
	}
	if e.count(`SELECT COUNT(*) FROM billing_customers WHERE user_id=$1::uuid`, u) != 0 {
		t.Fatal("no customer should be stored before a checkout completes")
	}
	cus := uniq("cus_regular")
	e.completedCheckout(u, "payment", cus)
	if e.count(`SELECT COUNT(*) FROM billing_customers WHERE user_id=$1::uuid AND stripe_customer_id=$2`, u, cus) != 1 {
		t.Fatal("the customer from a completed checkout was not remembered")
	}
	// A different customer id for the same member does not replace the first.
	e.completedCheckout(u, "payment", uniq("cus_other"))
	if e.count(`SELECT COUNT(*) FROM billing_customers WHERE user_id=$1::uuid AND stripe_customer_id=$2`, u, cus) != 1 {
		t.Fatal("the first customer must be kept")
	}

	// Every later checkout, coins or plan, reuses it.
	for _, req := range []struct{ path, key, val string }{{"/payments/coins", "pack_id", "medium"}, {"/payments/subscribe", "tier", "silver"}} {
		if f := buy(req.path, req.key, req.val); f.Get("customer") != cus || f.Get("customer_creation") != "" {
			t.Fatalf("%s should reuse the customer: %v", req.path, f)
		}
	}
	// With tax on, the saved address is kept up to date on that customer.
	e.withTax("exclusive")
	if f := buy("/payments/coins", "pack_id", "small"); f.Get("customer_update[address]") != "auto" {
		t.Fatalf("with tax on, the customer's address must be kept: %v", f)
	}

	// Someone else is unaffected.
	other := e.user("Newcomer")
	if c, _ := e.call("POST", "/payments/coins", map[string]any{"pack_id": "small"}, other); c != 200 && c != 201 {
		t.Fatalf("other: %d", c)
	}
	if f := st.last(); f.Get("customer") != "" {
		t.Fatalf("one member's customer was used for another: %v", f)
	}
}

func TestAnExistingSubscriberIsRecognisedFromTheirSubscription(t *testing.T) {
	e, _ := needPay(t)
	u := e.user("Before")
	sub, cus := uniq("sub"), uniq("cus_before")
	e.event(uniq("evt"), "customer.subscription.created", map[string]any{"id": sub, "status": "active", "customer": cus,
		"cancel_at_period_end": false, "current_period_end": time.Now().Add(24 * time.Hour).Unix(),
		"metadata": map[string]string{"user_id": u, "tier": "gold"}})
	if e.count(`SELECT COUNT(*) FROM billing_customers WHERE user_id=$1::uuid AND stripe_customer_id=$2`, u, cus) != 1 {
		t.Fatal("a subscriber who bought before customers were saved should be picked up from their subscription")
	}
}

func TestTheBillingPortalIsForTheCallersOwnAccount(t *testing.T) {
	e, st := needPay(t)
	owner, stranger := e.user("Owner"), e.user("Stranger")
	canManage := func(uid string) bool {
		_, b := e.call("GET", "/payments/balance", nil, uid)
		var a struct {
			CanManage bool `json:"can_manage_billing"`
		}
		decodeInto(t, b, &a)
		return a.CanManage
	}
	if c, _ := e.call("POST", "/payments/portal", nil, owner); c != 404 {
		t.Fatalf("no billing account yet: want 404, got %d", c)
	}
	if canManage(owner) {
		t.Fatal("no billing account yet, so nothing to manage")
	}
	cus := uniq("cus_owner")
	e.completedCheckout(owner, "subscription", cus)
	if !canManage(owner) {
		t.Fatal("after a checkout the member can manage billing")
	}
	c, body := e.call("POST", "/payments/portal", nil, owner)
	if c != 200 || !strings.Contains(string(body), "https://billing.stripe.test/portal") {
		t.Fatalf("portal: %d %s", c, body)
	}
	if len(st.portals) != 1 || st.portals[0].Get("customer") != cus || st.portals[0].Get("return_url") != "connectme://ok" {
		t.Fatalf("the portal must be opened for the caller's customer and return to the app: %v", st.portals)
	}
	// Another member cannot reach it, and there is no way to name someone else's customer.
	if c, _ := e.call("POST", "/payments/portal", nil, stranger); c != 404 {
		t.Fatalf("a member without a billing account must not get the owner's portal: %d", c)
	}
	if c, _ := e.call("POST", "/payments/portal", map[string]any{"customer": cus}, stranger); c != 404 && c != 400 {
		t.Fatalf("a customer id in the request must not be honoured: %d", c)
	}
	if len(st.portals) != 1 {
		t.Fatalf("the stranger caused a portal to be opened: %v", st.portals)
	}
}
