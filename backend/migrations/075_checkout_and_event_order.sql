-- One open subscription checkout per member: starting a second one expires the
-- first at Stripe, so two checkouts cannot both be paid.
CREATE TABLE open_checkouts (
  user_id    UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  session_id VARCHAR(255) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- duplicate marks a subscription that was opened while the member already had
-- one; it is cancelled and its payment refunded. last_event_at is the time of
-- the newest Stripe event applied to a subscription, so an older event that
-- arrives late is ignored instead of undoing newer state.
ALTER TABLE subscriptions
  ADD COLUMN duplicate     BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN last_event_at TIMESTAMPTZ;
