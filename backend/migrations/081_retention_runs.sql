-- A record of each retention run: which subject, when, how many rows it deleted,
-- how many it held back, and whether it failed. It holds no row content and no
-- member identifier, only counts and a short error message, so staff can see
-- that cleanup is running without it becoming a data store of its own. The
-- retention job deletes rows after 30 days (internal/retention).
CREATE TABLE retention_runs (
  id      BIGSERIAL PRIMARY KEY,
  subject VARCHAR(60) NOT NULL,
  ran_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  deleted INTEGER NOT NULL DEFAULT 0,
  held    INTEGER NOT NULL DEFAULT 0,
  took_ms INTEGER NOT NULL DEFAULT 0,
  error   VARCHAR(200) NOT NULL DEFAULT ''
);
CREATE INDEX idx_retention_runs_subject ON retention_runs (subject, ran_at DESC);
CREATE INDEX idx_retention_runs_ran_at ON retention_runs (ran_at);
