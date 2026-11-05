-- A renewal that fails does not end a member's plan at once: Stripe retries the
-- card, and the member keeps their perks until grace_until. The application sets
-- it when Stripe reports the subscription as past_due and clears it when the
-- subscription is active again. NULL means no grace period is running.
ALTER TABLE subscriptions ADD COLUMN grace_until TIMESTAMPTZ;
