# Monetization audit (Phase 1, read-only)

Nothing was changed to produce this report. It describes the code as of this commit.

## What the code answers

| Question | Answer from the code |
|---|---|
| Payment provider | **Stripe Checkout only** (hosted page), created server-side in `backend/internal/payments/stripe.go`. No Apple In-App Purchase, no Google Play Billing, no RevenueCat (`mobile/pubspec.yaml` has no billing package). |
| Platforms | Flutter app with `android/`, `ios/` and `web/` targets. Only Android has been run on a device so far. |
| Current pricing | Monthly only, USD: Silver $9.99, Gold $19.99, Platinum $39.99 (`payments/catalog.go`). Coin packs $0.99 to $99.99. |
| Target countries | **Not found in the code or docs.** `docs/AUDIT.md` lists "legal review for target markets: not done". Needed for Phase 2. |

## A. Payments and subscriptions

| Feature | Exists? | Location | Notes |
|---|---|---|---|
| Subscription plans | ⚠️ partial | `payments/catalog.go:29-33` | Three monthly tiers only. No daily, weekly, 3-month or yearly plan. USD only. |
| One-time purchases | ✅ | `catalog.go:47-54`, `service.go BuyCoins` | Six coin packs. |
| Server-side prices | ✅ | `service.go Subscribe/BuyCoins` | Client sends a tier or pack id, never an amount. Test: `TestCheckoutUsesServerSidePrices`. |
| Free trial / intro offer | ❌ | n/a | `trialing` status is accepted in `entitlements.go` but nothing creates a trial. |
| Coupons / promo codes | ❌ | n/a | No `allow_promotion_codes`, no discount code. |
| Renewal | ✅ | `webhook.go onSubscription` | Driven by Stripe `customer.subscription.*` events. |
| Cancellation | ✅ | `service.go Cancel`, app `SubscriptionScreen` | Cancels at period end via Stripe; local state changes only when the webhook confirms. |
| Refund | ⚠️ partial | `webhook.go onRefund` | Full refund of a **coin** purchase claws coins back. Refunded **subscriptions** are not handled. Partial refunds only logged. |
| Failed payment / grace period | ❌ | n/a | `invoice.payment_failed` is not handled. `past_due` is not in the "active" list, so perks vanish at once with no grace period. |
| Disputes / chargebacks | ❌ | n/a | `charge.dispute.*` is not handled. |
| Webhook signature | ✅ | `stripe.go VerifySignature` | HMAC-SHA256 over the raw body, constant-time compare, 5-minute tolerance. Tests: `TestVerifySignature`, `TestWebhookSecurity`. |
| Webhook idempotency | ✅ | `webhook.go:41-48` | Event id stored in the same transaction as its effects. Coins are keyed by session id in `coin_ledger` (`ON CONFLICT (ref)`). Tests: `TestCoinsGrantedExactlyOnce`. |
| Amount check on coin purchases | ✅ | `webhook.go:92-96` | Refuses to grant coins if the amount paid differs from the catalog. |
| Entitlement storage and checks | ✅ server-side | `entitlements/entitlements.go ActiveTierSQL`, `subscriptions` table | One SQL definition of "active". Enforced in `matching/service.go`, `matching/matches.go`, `users/perks.go`, `sponsors/service.go`. The app only displays state. |
| Tax / VAT | ❌ | `stripe.go CreateCheckout` | No `automatic_tax`; no tax handling at all. |
| Currencies | ❌ | `catalog.go Currency = "usd"` | Single currency. |
| Store billing | ❌ | n/a | See risk R1. |

## B. Premium features and paywalls

| Feature | Free | Silver | Gold | Platinum | Where enforced |
|---|---|---|---|---|---|
| Likes per day | 50 | unlimited | unlimited | unlimited | `matching/service.go:98-111` (day boundary is 00:00 **UTC**) |
| Super Likes | 5 coins each | 5 free per day, then 5 coins each | same | same | `matching/service.go:109-118`, `SuperLikeCoins = 5` |
| See who liked you | count only | count only | **names** | names | `matching/matches.go:239` |
| Rewind | no | no | yes | yes | `matching/matches.go:301` |
| Free boost | no (20 coins) | no | 1 per week | unlimited | `matching/matches.go:31` |
| Invisible mode | no | no | yes | yes | `users/perks.go:25` |
| Priority matching, VIP badge | no | no | no | yes | `entitlements.go` |
| Top picks | 3 a day | 3 a day | 10 | 10 | `matching/toppicks.go:13-14,39` |
| No ads | no | yes | yes | yes | `sponsors/service.go:250` |
| Messaging limits | none (30 messages a minute rate limit only) | | | | `chat/handler.go:18` |
| Advanced filters, read receipts | not gated / not found | | | | |

Paywall and upsell moments in the app:

| Moment | Exists? | Location | Behaviour |
|---|---|---|---|
| Daily like limit reached | ✅ | `discover_screen.dart:200,220,237` | Dialog from the server's message, button to `/profile/premium`. |
| "Likes you" locked | ✅ | `discover_screen.dart:411-418` | Shows the **real** count and "Upgrade to Gold to see who." (no fake or blurred profiles). |
| Profile "Plan" and "Coins" cards | ✅ | `profile_screen.dart:388-390` | Plain links. |
| Plan screen | ⚠️ | `payments_screens.dart`, `tier_card.dart` | Three cards, "Most popular" badge on Gold. |
| After a match, after expiry, first-purchase offer | ❌ | n/a | None. |

## C. Virtual items

| Item | Exists? | Location | Notes |
|---|---|---|---|
| Coins | ✅ | `wallet/wallet.go`, `coin_ledger` | Append-only ledger; balance is the sum; refund can push it negative and spending is blocked until positive. |
| Boost | ✅ | `matching/matches.go`, `boost_log` | 20 coins (`BoostCoins`), or free by tier. |
| Gifts | ✅ | `payments/gifts.go`, `gift_catalog` | 10 to 80 coins; sends are idempotent by `request_id`. |
| Super Likes as a pack | ⚠️ | `matching/service.go` | Not a pack: each one beyond the allowance costs 5 coins. |

## D. Analytics and experiments

| Item | Exists? | Notes |
|---|---|---|
| Server counters | ⚠️ | `metrics.Event` (Prometheus): signup, login, match_created, push and others. **No payment or paywall event** (no paywall_viewed, purchase_started, purchase_completed). |
| Client analytics | ❌ | No analytics SDK in `pubspec.yaml`. |
| A/B tests, remote config | ❌ | None. Prices and copy are compiled in. |
| Revenue dashboard | ❌ | None (a Grafana dev stack exists for system metrics). |

## E. Compliance and risk

| Item | Status |
|---|---|
| Price shown before purchase | ⚠️ "$9.99/mo" labels exist, but they are **hard-coded in the app** (`tier_card.dart:15-22`) separately from the server catalog, so a price change on the server would leave the app showing the old price. |
| Auto-renewal disclosure | ❌ No "renews automatically until you cancel" text before purchase. |
| Cancel anytime | ✅ In-app cancel with a clear dialog. |
| Store billing rules | ❌ See R1. |
| 18+ gate | ✅ Server-side at registration. |
| Regional tax / VAT | ❌ |

## Risks and bugs found

| # | Severity | Finding |
|---|---|---|
| R1 | **Launch blocker** | Subscriptions and coins are digital goods sold through an external Stripe web page opened from the app. Apple (guideline 3.1.1) and Google Play require their own billing for these in a store-distributed app. Expect rejection, or removal after launch. |
| R2 | P1 | **Double subscription possible.** `Subscribe` checks "already subscribed" only when the checkout is created. Two checkouts opened before the first is paid can both be paid, giving two active subscriptions and double billing. Checkout creation also sends no idempotency key. |
| R3 | P1 | **No grace period or failed-payment handling.** A card that fails on renewal turns `past_due` and the member loses every perk immediately, with no notice. |
| R4 | P2 | **Out-of-order subscription events** overwrite state (last write wins, no event-time check), so a late older event can reinstate or cancel wrongly. |
| R5 | P2 | **Subscription refunds and disputes** do not revoke access. |
| R6 | P2 | **No tax collection** (`automatic_tax` unset): VAT/GST/sales tax not charged. |
| R7 | P2 | **No Stripe customer reuse**: each checkout creates a new Stripe customer (no saved card, no billing portal, duplicates). |
| R8 | P3 | Like limit resets at 00:00 **UTC**, not the member's local midnight (for India that is 05:30). |
| R9 | P3 | Price labels in the app are separate from the server catalog (drift risk). |

## What is solid (keep)

Server-side prices and entitlements; verified, replay-safe webhooks; amount check before granting coins; append-only coin ledger; honest "Likes you" count; messaging is not paywalled; cancel is easy.

## Needed from you before Phase 2

1. **Target countries** (drives price points, currency, tax, and whether Razorpay/UPI matters).
2. **Platforms at launch** (Android only, plus iOS, plus web?). This decides whether store billing is required.
3. **Billing route:** keep Stripe for web only and add Google Play Billing / Apple IAP for the apps (usually through RevenueCat), or sell on web only for now.
4. **Whether the current $9.99 / $19.99 / $39.99 prices are a decision or a placeholder.**

---

## Status after the first build round

Six gaps from this audit have been built, one commit each, with tests that fail when the change is removed. New behaviour that could cost money or collect data is **off by default**.

| Gap | Built | Default | Where |
|---|---|---|---|
| R3 Failed payment, no grace period | A failed renewal keeps the plan for 3 days; repeats of the same failure do not extend it; the app shows the deadline | on | `entitlements.ActiveCondition`, migration 072, `payments/webhook.go` |
| R5 Refunds and chargebacks | A full refund or a dispute ends a plan (and cancels it at Stripe) or takes coins back; partial refunds change nothing | on | `payments/webhook.go reversePayment`, migration 073 |
| R6 Tax | Stripe Tax at checkout; coin amounts are checked before tax | **off** (`STRIPE_AUTOMATIC_TAX`) | `payments/stripe.go`, `pkg/config` |
| Trial and promo codes | One free trial per account on a first subscription; promotion codes on subscriptions only | **off** (`STRIPE_TRIAL_DAYS`, `STRIPE_ALLOW_PROMO_CODES`) | `payments/service.go` |
| R9 and renewal disclosure | The server sends plan prices and renewal terms; each plan card says price, monthly renewal, how to cancel, any trial or tax | on | `GET /payments/balance`, `tier_card.dart` |
| Analytics | First-party paywall and purchase steps, fixed values only, funnel queries written | **off** (admin switch "Purchase analytics") | `internal/analytics`, migration 074, `docs/MONETIZATION_METRICS.md` |

Still open from the risk list: **R1** (store billing), **R2** (two checkouts can both be paid), **R4** (out-of-order events), **R7** (no Stripe customer reuse or billing portal), **R8** (UTC like-limit reset). A/B tests, the Day Pass and the pricing ladder wait for the Phase 2 plan.
