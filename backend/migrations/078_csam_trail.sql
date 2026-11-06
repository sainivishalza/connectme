-- The CSAM trail (docs/CSAM_RUNBOOK.md, decision 262).
--
-- csam_hits records a scanner match. It must be:
--   * append-only: a row is never edited or deleted. Only three things may ever
--     change on it, each once and only from empty: that it was filed with an
--     authority (filed_at, filing_ref), and that counsel released the legal hold
--     (hold_released_*). Retention is explicit: indefinite, until counsel sets a
--     period, and then only a reviewed migration may relax this trigger.
--   * a legal hold: an account with an unreleased hit cannot be deleted by any
--     route, including a raw DELETE, because deleting it would sever the hit
--     from the person (user_id would be set to null) and cascade the staff
--     report away. Counsel releases the hold with a reference (see the
--     moderation API), and only then may the account go.

ALTER TABLE csam_hits
  ADD COLUMN filed_at          TIMESTAMPTZ,
  ADD COLUMN filing_ref        TEXT NOT NULL DEFAULT '',
  ADD COLUMN hold_released_at  TIMESTAMPTZ,
  ADD COLUMN hold_released_by  UUID REFERENCES users(id) ON DELETE SET NULL,
  ADD COLUMN hold_release_ref  TEXT NOT NULL DEFAULT '';

CREATE FUNCTION csam_hits_guard() RETURNS trigger AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'csam_hits is append-only';
  END IF;
  IF NEW.id = OLD.id
     AND NEW.content_sha256 = OLD.content_sha256
     AND NEW.source = OLD.source
     AND NEW.provider_ref = OLD.provider_ref
     AND NEW.created_at = OLD.created_at
     -- the person can only be cut loose from the record once counsel released the hold
     AND (NEW.user_id IS NOT DISTINCT FROM OLD.user_id OR (NEW.user_id IS NULL AND OLD.hold_released_at IS NOT NULL))
     -- filing is recorded once
     AND (NEW.filed_at IS NOT DISTINCT FROM OLD.filed_at OR OLD.filed_at IS NULL)
     AND (NEW.filing_ref = OLD.filing_ref OR OLD.filing_ref = '')
     -- the hold is released once
     AND (NEW.hold_released_at IS NOT DISTINCT FROM OLD.hold_released_at OR OLD.hold_released_at IS NULL)
     AND (NEW.hold_released_by IS NOT DISTINCT FROM OLD.hold_released_by OR OLD.hold_released_by IS NULL OR NEW.hold_released_by IS NULL)
     AND (NEW.hold_release_ref = OLD.hold_release_ref OR OLD.hold_release_ref = '')
  THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'csam_hits is append-only';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER csam_hits_append_only BEFORE UPDATE OR DELETE ON csam_hits
  FOR EACH ROW EXECUTE FUNCTION csam_hits_guard();

CREATE FUNCTION users_legal_hold() RETURNS trigger AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM csam_hits WHERE user_id = OLD.id AND hold_released_at IS NULL) THEN
    RAISE EXCEPTION 'legal hold: this account has an unreleased CSAM record and cannot be deleted';
  END IF;
  RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER users_legal_hold BEFORE DELETE ON users
  FOR EACH ROW EXECUTE FUNCTION users_legal_hold();
