-- Security events of ordinary accounts: sign-ins (good and bad), lockouts,
-- refresh-token reuse, password changes and resets, sign-outs and erasure.
-- (What staff do is in staff_audit_log.)
--
-- Personal data is kept to what an investigation needs: the user id, a coarse
-- network (an IPv4 /24 or IPv6 /48, never the full address), and for a sign-in
-- to an unknown email only a short one-way hash, so repeated guesses at one
-- address can be seen without storing the address. Never a password, token,
-- email address or request body.
--
-- Append-only: rows cannot be edited, and can be deleted only once they are
-- older than the retention period. The one permitted update is the foreign-key
-- SET NULL that happens when a user is erased.
CREATE TABLE auth_audit_log (
  id         BIGSERIAL PRIMARY KEY,
  user_id    UUID REFERENCES users(id) ON DELETE SET NULL,
  event      VARCHAR(32) NOT NULL,
  reason     VARCHAR(32) NOT NULL DEFAULT '',
  email_hash VARCHAR(16) NOT NULL DEFAULT '',
  network    VARCHAR(45) NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_auth_audit_user  ON auth_audit_log (user_id, created_at DESC);
CREATE INDEX idx_auth_audit_time  ON auth_audit_log (created_at DESC);
CREATE INDEX idx_auth_audit_email ON auth_audit_log (email_hash, created_at DESC) WHERE email_hash <> '';

CREATE FUNCTION auth_audit_guard() RETURNS trigger AS $$
BEGIN
  IF TG_OP = 'UPDATE'
     AND NEW.id = OLD.id AND NEW.event = OLD.event AND NEW.reason = OLD.reason
     AND NEW.email_hash = OLD.email_hash AND NEW.network = OLD.network
     AND NEW.created_at = OLD.created_at AND NEW.user_id IS NULL THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' AND OLD.created_at < NOW() - INTERVAL '180 days' THEN
    RETURN OLD;
  END IF;
  RAISE EXCEPTION 'auth_audit_log is append-only';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER auth_audit_no_change BEFORE UPDATE OR DELETE ON auth_audit_log
  FOR EACH ROW EXECUTE FUNCTION auth_audit_guard();
