# Monetization metrics

These queries read two things: the paywall steps the app reports (`analytics_events`, only while the **Purchase analytics** switch is on) and the money records the server already keeps (`subscriptions`, `payments`). Run them in `psql` or any SQL tool against the production database, read-only.

Dates below use the last 30 days; change the interval to suit.

## 1. Which offers get seen and picked

```sql
SELECT source,
       COUNT(*) FILTER (WHERE name = 'paywall_viewed')    AS offers_shown,
       COUNT(*) FILTER (WHERE name = 'plan_selected')     AS plans_picked,
       COUNT(*) FILTER (WHERE name = 'pack_selected')     AS packs_picked,
       COUNT(*) FILTER (WHERE name = 'upsell_dismissed')  AS dismissed
  FROM analytics_events
 WHERE created_at > NOW() - INTERVAL '30 days'
 GROUP BY source
 ORDER BY offers_shown DESC;
```

## 2. Offer to paid, by the place the member first saw an offer

A member counts as converted when a subscription or a coin payment of theirs started within 24 hours after the offer was shown.

```sql
WITH shown AS (
  SELECT DISTINCT ON (user_id, source) user_id, source, created_at
    FROM analytics_events
   WHERE name = 'paywall_viewed' AND user_id IS NOT NULL
     AND created_at > NOW() - INTERVAL '30 days'
   ORDER BY user_id, source, created_at
)
SELECT s.source,
       COUNT(*) AS members_shown,
       COUNT(*) FILTER (WHERE EXISTS (
         SELECT 1 FROM subscriptions sub
          WHERE sub.user_id = s.user_id AND sub.started_at BETWEEN s.created_at AND s.created_at + INTERVAL '24 hours')
         OR EXISTS (
         SELECT 1 FROM payments p
          WHERE p.user_id = s.user_id AND p.type = 'coins' AND p.status = 'succeeded'
            AND p.created_at BETWEEN s.created_at AND s.created_at + INTERVAL '24 hours')) AS members_paid
  FROM shown s
 GROUP BY s.source
 ORDER BY members_shown DESC;
```

## 3. Trials

```sql
-- Trials started, and how many turned into a paid subscription.
SELECT date_trunc('week', started_at) AS week,
       COUNT(*) AS trials_started,
       COUNT(*) FILTER (WHERE status = 'active')   AS now_paying,
       COUNT(*) FILTER (WHERE status = 'canceled') AS cancelled
  FROM subscriptions
 WHERE started_at > NOW() - INTERVAL '90 days'
 GROUP BY 1 ORDER BY 1;
```

(Trials need `STRIPE_TRIAL_DAYS` above 0. Until then `trialing` rows do not exist and every row here is a direct purchase.)

## 4. Refunds and chargebacks

```sql
SELECT type,
       COUNT(*)                                          AS payments,
       COUNT(*) FILTER (WHERE status = 'refunded')       AS refunded,
       COUNT(*) FILTER (WHERE status = 'disputed')       AS disputed,
       ROUND(100.0 * COUNT(*) FILTER (WHERE status IN ('refunded','disputed')) / NULLIF(COUNT(*), 0), 2) AS pct_reversed
  FROM payments
 WHERE type IN ('subscription', 'coins') AND created_at > NOW() - INTERVAL '30 days'
 GROUP BY type;
```

## 5. Revenue per member

```sql
-- Collected money (tax included) per member who paid, last 30 days.
SELECT COUNT(DISTINCT user_id)                                   AS paying_members,
       ROUND(SUM(amount_cents) / 100.0, 2)                       AS collected,
       ROUND(SUM(amount_cents) / 100.0 / NULLIF(COUNT(DISTINCT user_id), 0), 2) AS per_paying_member
  FROM payments
 WHERE status = 'succeeded' AND type IN ('subscription', 'coins')
   AND created_at > NOW() - INTERVAL '30 days';

-- Per active member (needs the member count: users who were active in the same window).
SELECT ROUND(
         (SELECT COALESCE(SUM(amount_cents), 0) FROM payments
           WHERE status = 'succeeded' AND type IN ('subscription', 'coins') AND created_at > NOW() - INTERVAL '30 days') / 100.0
         / NULLIF((SELECT COUNT(*) FROM profiles WHERE last_active > NOW() - INTERVAL '30 days'), 0), 2) AS per_active_member;
```

## 6. Do members stay subscribed?

```sql
-- Of the members whose first subscription started 30, 60 or 90+ days ago, how many are still active.
WITH firsts AS (
  SELECT DISTINCT ON (user_id) user_id, started_at
    FROM subscriptions ORDER BY user_id, started_at
)
SELECT CASE WHEN f.started_at <= NOW() - INTERVAL '90 days' THEN '90+ days'
            WHEN f.started_at <= NOW() - INTERVAL '60 days' THEN '60-90 days'
            ELSE '30-60 days' END AS cohort,
       COUNT(*) AS members,
       COUNT(*) FILTER (WHERE EXISTS (
         SELECT 1 FROM subscriptions s
          WHERE s.user_id = f.user_id AND s.status IN ('active','trialing') AND (s.expires_at IS NULL OR s.expires_at > NOW()))) AS still_subscribed
  FROM firsts f
 WHERE f.started_at <= NOW() - INTERVAL '30 days'
 GROUP BY 1 ORDER BY 1;
```

## What is not measured yet

- **Day Pass and A/B tests of price or copy:** neither exists. Both need the Phase 2 plan to be approved first.
- **Why a member left:** the app records no reason, on purpose.
- **Anything that depends on message content or profile content:** never collected.
