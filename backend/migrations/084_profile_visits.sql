-- "Who viewed my profile", opt-in on both sides. A row says that one Open-mode
-- member opened another's full profile; one row per pair, updated on each visit.
-- A visit is only recorded when both members chose to show visits, so the table
-- holds nothing about people who never agreed. It is deleted after 14 days
-- (retention subject profile_visits) and with either account.
CREATE TABLE profile_visits (
  viewer_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  target_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  last_visit_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (viewer_id, target_id),
  CHECK (viewer_id <> target_id)
);
CREATE INDEX idx_profile_visits_target ON profile_visits (target_id, last_visit_at DESC);

-- The member's choice. Off by default: being recorded as someone who looked is
-- something a person agrees to, not something they have to find and switch off.
ALTER TABLE profiles ADD COLUMN show_visits BOOLEAN NOT NULL DEFAULT FALSE;
