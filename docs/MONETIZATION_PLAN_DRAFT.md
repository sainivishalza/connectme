# Monetization plan: Phase 2 draft (nothing here is built)

**Status: DRAFT for the owner to approve or change.** It was written while the four open questions were unanswered, so every number and rule below rests on an assumption that is marked **[assumption]**. Change any of them and the plan changes with it.

## What already exists (built before this draft)

Failed-payment grace (3 days), refund and chargeback reversal, one open checkout per member, duplicate-subscription cancel and refund, late-event protection, one Stripe customer per member with a billing portal, optional tax, optional trial and promo codes, server-sent prices with renewal wording, first-party analytics (off until switched on), retention jobs. See `docs/MONETIZATION_AUDIT.md`.

The Day Pass below fits on top of this without changing how entitlements are checked: a pass is a row that is active until a fixed `expires_at`, and `entitlements.ActiveCondition` already means "active and not past `expires_at`".

## Questions only the owner can answer

1. **Countries at launch?** Prices, currency and tax depend on it. **[assumption]** US/UK/EU/CA/AU plus India.
2. **Platforms at launch?** **[assumption]** Android first, web second, iOS later.
3. **How do the apps bill?** Store rules require Google Play Billing on Android and Apple In-App Purchase on iOS for digital goods. Recommendation: **RevenueCat** in front of both stores, Stripe kept for web only. This is also the launch blocker R1 in the audit, so it needs a decision before any store release.
4. **Are $9.99 / $19.99 / $39.99 final?** **[assumption]** they are placeholders.

## 1. Pricing ladder

The cheapest option is the first purchase and must feel like an impulse buy, so it is a **one-time, non-renewing** payment.

| Plan | Length | Renews? | Gives | US / EU price **[assumption]** | India price **[assumption]** |
|---|---|---|---|---|---|
| **Day Pass** | 24 hours | **No. One-time.** | Gold-level perks for a day | $0.99 (test $1.49) | ₹29 (test ₹49) |
| Weekly | 7 days | Yes, weekly until cancelled | Gold | $7.99 | ₹149 |
| Monthly | 1 month | Yes | Silver $9.99, Gold $19.99, Platinum $39.99 (as today) | unchanged | ₹299 / ₹599 / ₹1199 |
| 3-month | 3 months | Yes | Gold at about 25% off monthly | $44.99 | ₹1399 |

Reasoning: the Day Pass is about 12% of the Weekly price in the US, the cost of a small coffee, so "why not" is easy. In India the same logic gives ₹29, the price of a tea. A weekly price near 4x the Monthly would make the monthly plan look like the obvious step up.

### Day Pass rules (recommended)

- **Repeatable, with a 7-day cooldown.** Anyone can buy a pass, but not again within 7 days. Without a cooldown a member could buy seven passes a week for $6.93 and never need the Weekly plan; the cooldown keeps the ladder honest and is easy to explain ("one pass a week").
- **Not while subscribed.** The button is hidden, so nobody pays for what they already have.
- **At expiry:** one honest card, shown once: "Your Day Pass has ended. Keep seeing who likes you: Weekly $7.99." No countdown and nothing that resets.
- **Upgrade credit:** if the member buys Weekly within 24 hours after a pass ended, the pass price is taken off the first week (a one-time Stripe coupon). Real money off, stated plainly.
- **Stacking:** a member who buys Weekly while a pass is running gets Weekly from that moment; the rest of the pass is simply absorbed (no queue to explain).

## 2. What each level gets

Platinum-only perks stay Platinum-only, so the pass does not undercut the top plan.

| Feature | Free | Day Pass | Weekly / Gold | Monthly Silver / Gold / Platinum |
|---|---|---|---|---|
| Likes per day | 50 | unlimited | unlimited | unlimited |
| See who liked you (names) | count only | **yes** | yes | Gold and up |
| Rewind last pass | no | **yes** | yes | Gold and up |
| Boost | 20 coins | **1 free boost** | 1 a week | Gold 1 a week, Platinum unlimited |
| Super Likes | 5 coins each | 5 free | 5 a day | 5 a day |
| Invisible mode | no | no | yes | Gold and up |
| Priority matching, VIP badge | no | no | no | Platinum |
| Messaging | unlimited | unlimited | unlimited | unlimited |

The pass is built so one day shows the **best** things: seeing who liked you, a boost, rewind. Core matching and messaging stay free for everyone, always.

## 3. Consumables

Keep the six coin packs as they are ($0.99 to $99.99). Coins already pay for boosts, Super Likes and gifts, and members who do not want a plan use them. **Recommendation: add no new consumables now.** More SKUs would dilute the one clear first step, the Day Pass.

## 4. Where offers appear (and where they do not)

Every offer states the price, the length and whether it renews, before any button. Default selection is **never** a recurring plan unless the member picked it.

| Moment | Headline | Offer shown | Rule |
|---|---|---|---|
| Daily like limit reached | "You've used today's 50 likes" | Day Pass first, Weekly beneath | Shown once per day, easy to close |
| Tap "Likes you" (free) | "12 people like you" (the real count) | Day Pass | Only real numbers, no blurred fake profiles |
| After a match | "It's a match" then, once, "Be seen first for 30 minutes" | Boost for coins | Never blocks chatting |
| Day Pass ended | "Your Day Pass has ended" | Weekly with the credit | Shown once |
| Plan screen | all plans | Day Pass card first and largest | Terms under every card |

**Never:** a fake or resetting timer, fake scarcity, blurred likes that do not exist, an offer tied to loneliness or an emotional state, anything that blocks messaging or matching to force a purchase.

## 5. Data model (for later)

- `subscriptions`: add `kind` (`subscription` or `pass`). A pass row has `status='active'`, no Stripe subscription id, and `expires_at = paid_at + 24h` exactly. `ActiveCondition` needs no change.
- `payments.type`: add `pass` (migration alters the CHECK constraint).
- `pass_purchases(user_id, paid_at)`: enforces the 7-day cooldown in SQL, not only in the app.
- API: `POST /payments/pass` (Stripe Checkout in `payment` mode, server-side price, metadata `pass=day`); `GET /payments/balance` gains `pass_available`, `pass_ends_at`, `pass_price`.
- Webhook: `checkout.session.completed` for a pass creates the row once (idempotent on the session id); a refund or dispute of that payment ends the pass (the reversal code already handles payments by type).
- Feature flag for the whole thing; migrations are additive.

## 6. Tests the build must include

Pass ends at exactly 24 hours; cooldown refuses a second pass inside 7 days; blocked while subscribed; webhook replay credits once; forged webhook and tampered price refused; refund ends the pass; an expired pass cannot reach a Gold-only route; one member's pass never entitles another; double-tap buys once.

## 7. Funnel and targets **[assumption]**

Events already collected (when the switch is on): `paywall_viewed`, `plan_selected`, `pack_selected`, `upsell_dismissed`. Phase 3 adds server-side `pass_purchased` and `pass_upgraded`.

| Step | First target |
|---|---|
| Offer seen to Day Pass bought | 3% to 5% of members shown it |
| Day Pass to a paid plan within 7 days | 15% to 25% |
| Refund and chargeback rate | under 2% |
| Paid retention at 30 / 60 / 90 days | track first, then set targets |

Queries for these are in `docs/MONETIZATION_METRICS.md`.

## 8. Rollout and A/B

1. Ship behind the feature flag, off. Turn it on for 10% of members.
2. Price test: Day Pass $0.99 against $1.49 (₹29 against ₹49), assigned by a stable hash of the member id so a person always sees one price. This needs a small server-side assignment (no remote-config product needed); the variant is stored with each purchase.
3. Read the funnel for two weeks. Keep the price that earns more per member shown the offer, not per purchase, and check refunds before widening.
4. Roll to everyone only after the store-billing route (R1) is in place for the Android app.

## 9. Compliance checklist before launch

Price, length and "no auto-renewal" on the Day Pass card; renewal terms on recurring plans (done); cancel in the app (done) and in the store; tax collected (built, off until configured); Google Play and Apple billing for in-app purchases (**R1, not built**); 18+ gate (done); privacy notice names the analytics (needed before the switch is turned on).
