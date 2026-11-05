-- Paywall and purchase steps taken in the app, so we can see which offers
-- members find worth buying. First-party only: nothing is sent to anyone else.
--
-- Only fixed values can be written (an event name from a short list, a screen
-- name from a short list, and a plan or pack id), never free text, so no message,
-- profile content or location can end up here. The member id is dropped when
-- the account is erased. Collection is behind the "analytics" admin switch,
-- which ships off.
CREATE TABLE analytics_events (
  id         BIGSERIAL PRIMARY KEY,
  user_id    UUID REFERENCES users(id) ON DELETE SET NULL,
  name       VARCHAR(32) NOT NULL,
  source     VARCHAR(32) NOT NULL DEFAULT '',
  item       VARCHAR(32) NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_analytics_name_time ON analytics_events (name, created_at DESC);
CREATE INDEX idx_analytics_user_time ON analytics_events (user_id, created_at DESC);
