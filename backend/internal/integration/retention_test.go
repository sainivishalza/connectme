package integration

import (
	"context"
	"testing"

	"connectme/internal/retention"
)

func TestOldRecordsAreDeletedAndRecentOnesKept(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	u := e.user("Retained")
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := e.db.Exec(ctx, sql, args...); err != nil {
			t.Fatalf("%s: %v", sql, err)
		}
	}
	// Each pair is (too old, still within its period).
	exec(`INSERT INTO auth_audit_log (user_id, event, created_at) VALUES ($1::uuid,'login_ok', NOW() - INTERVAL '200 days'), ($1::uuid,'login_ok', NOW() - INTERVAL '10 days')`, u)
	exec(`INSERT INTO analytics_events (user_id, name, created_at) VALUES ($1::uuid,'paywall_viewed', NOW() - INTERVAL '500 days'), ($1::uuid,'paywall_viewed', NOW() - INTERVAL '100 days')`, u)
	old, fresh := uniq("evt_old"), uniq("evt_new")
	exec(`INSERT INTO stripe_events (id, received_at) VALUES ($1, NOW() - INTERVAL '60 days'), ($2, NOW() - INTERVAL '1 day')`, old, fresh)
	exec(`INSERT INTO email_tokens (user_id, purpose, token_hash, expires_at) VALUES
		($1::uuid,'verify_email', decode(md5(random()::text),'hex'), NOW() - INTERVAL '60 days'),
		($1::uuid,'reset_password', decode(md5(random()::text),'hex'), NOW() + INTERVAL '1 hour')`, u)
	exec(`INSERT INTO open_checkouts (user_id, session_id, created_at) VALUES ($1::uuid,'cs_stale', NOW() - INTERVAL '3 days')`, u)

	deleted, err := retention.Purge(ctx, e.db)
	if err != nil {
		t.Fatal(err)
	}
	for table, minimum := range map[string]int{"auth_audit_log": 1, "analytics_events": 1, "stripe_events": 1, "email_tokens": 1, "open_checkouts": 1} {
		if deleted[table] < minimum {
			t.Errorf("%s: deleted %d, want at least %d", table, deleted[table], minimum)
		}
	}

	gone := map[string]string{
		"a 200-day-old audit event":   `SELECT COUNT(*) FROM auth_audit_log WHERE user_id=$1::uuid AND created_at < NOW() - INTERVAL '181 days'`,
		"a 500-day-old analytics row": `SELECT COUNT(*) FROM analytics_events WHERE user_id=$1::uuid AND created_at < NOW() - INTERVAL '400 days'`,
		"an expired old token":        `SELECT COUNT(*) FROM email_tokens WHERE user_id=$1::uuid AND expires_at < NOW() - INTERVAL '30 days'`,
		"a stale open checkout":       `SELECT COUNT(*) FROM open_checkouts WHERE user_id=$1::uuid`,
	}
	for what, q := range gone {
		if e.count(q, u) != 0 {
			t.Errorf("%s was not deleted", what)
		}
	}
	if e.count(`SELECT COUNT(*) FROM stripe_events WHERE id=$1`, old) != 0 {
		t.Error("an old Stripe event id was not deleted")
	}
	kept := map[string]int{
		"a recent audit event":     e.count(`SELECT COUNT(*) FROM auth_audit_log WHERE user_id=$1::uuid AND created_at > NOW() - INTERVAL '181 days'`, u),
		"a recent analytics row":   e.count(`SELECT COUNT(*) FROM analytics_events WHERE user_id=$1::uuid AND created_at > NOW() - INTERVAL '400 days'`, u),
		"a live reset token":       e.count(`SELECT COUNT(*) FROM email_tokens WHERE user_id=$1::uuid AND expires_at > NOW()`, u),
		"a recent Stripe event id": e.count(`SELECT COUNT(*) FROM stripe_events WHERE id=$1`, fresh),
	}
	for what, n := range kept {
		if n != 1 {
			t.Errorf("%s must be kept, found %d", what, n)
		}
	}
}
