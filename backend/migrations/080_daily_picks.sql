-- Daily picks: up to three members chosen for a member each day.
--
-- A day starts at 06:00 UTC for everyone (internal/picks). The first time a
-- member asks for their picks that day they are chosen and remembered, so they
-- do not change until the next day. daily_pick_runs records that a day was
-- chosen, including a day with no picks, so an empty day is not chosen again
-- later the same day.
--
-- A pick's id is random and belongs to one viewer, one day and one member. It
-- is the only name the app uses for an anonymous pick, so it means nothing
-- anywhere else (not the member's profile reference, not their user id).
--
-- Both tables go when either member is erased, and the retention job deletes
-- rows after two days (internal/retention).
CREATE TABLE daily_pick_runs (
  viewer_id  UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  pick_day   DATE NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (viewer_id, pick_day)
);
CREATE INDEX idx_daily_pick_runs_day ON daily_pick_runs (pick_day);

CREATE TABLE daily_picks (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  viewer_id  UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  pick_day   DATE NOT NULL,
  position   SMALLINT NOT NULL CHECK (position BETWEEN 1 AND 3),
  target_id  UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  FOREIGN KEY (viewer_id, pick_day) REFERENCES daily_pick_runs (viewer_id, pick_day) ON DELETE CASCADE,
  UNIQUE (viewer_id, pick_day, position),
  UNIQUE (viewer_id, pick_day, target_id),
  CHECK (viewer_id <> target_id)
);
CREATE INDEX idx_daily_picks_target ON daily_picks (target_id);
