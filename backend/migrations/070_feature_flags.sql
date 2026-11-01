-- Runtime on/off switches for optional features, flipped from the admin panel.
-- A row exists only for a feature an admin has switched explicitly; with no row
-- the feature uses the default written in internal/featureflags. Who changed
-- what is also recorded in staff_audit_log.
CREATE TABLE feature_flags (
  key        VARCHAR(40) PRIMARY KEY,
  enabled    BOOLEAN NOT NULL,
  updated_by UUID REFERENCES users(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
