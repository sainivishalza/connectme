package integration

import (
	"context"
	"fmt"
	"math/rand"
	"testing"

	"connectme/internal/retention"
)

// Each subject says how long it keeps a record. This holds the deleting to what
// the registry says: a row a day older than the period is deleted and a row a
// day younger stays, so the stated period and the SQL cannot drift apart.
func TestEverySubjectDeletesAtItsStatedPeriod(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	member := e.user("Period")

	type timed struct {
		subject string
		days    int
		// insert adds one row aged ageDays, tagged with tag, and returns the SQL that counts it.
		insert func(ageDays int, tag string) (count string, args []any)
	}
	cases := []timed{
		{"auth_audit_log", 181, func(age int, tag string) (string, []any) {
			e.exec(fmt.Sprintf(`INSERT INTO auth_audit_log (user_id, event, reason, created_at) VALUES ($1::uuid,'login_ok',$2, NOW() - INTERVAL '%d days')`, age), member, tag)
			return `SELECT COUNT(*) FROM auth_audit_log WHERE user_id=$1::uuid AND reason=$2`, []any{member, tag}
		}},
		{"analytics_events", 400, func(age int, tag string) (string, []any) {
			e.exec(fmt.Sprintf(`INSERT INTO analytics_events (user_id, name, item, created_at) VALUES ($1::uuid,'paywall_viewed',$2, NOW() - INTERVAL '%d days')`, age), member, tag)
			return `SELECT COUNT(*) FROM analytics_events WHERE user_id=$1::uuid AND item=$2`, []any{member, tag}
		}},
		{"stripe_events", 35, func(age int, tag string) (string, []any) {
			e.exec(fmt.Sprintf(`INSERT INTO stripe_events (id, received_at) VALUES ($1, NOW() - INTERVAL '%d days')`, age), tag)
			return `SELECT COUNT(*) FROM stripe_events WHERE id=$1`, []any{tag}
		}},
		{"email_tokens", 30, func(age int, tag string) (string, []any) {
			e.exec(fmt.Sprintf(`INSERT INTO email_tokens (user_id, purpose, token_hash, expires_at) VALUES ($1::uuid,'verify_email', decode(md5($2),'hex'), NOW() - INTERVAL '%d days')`, age), member, tag)
			return `SELECT COUNT(*) FROM email_tokens WHERE user_id=$1::uuid AND token_hash=decode(md5($2),'hex')`, []any{member, tag}
		}},
		{"open_checkouts", 2, func(age int, tag string) (string, []any) {
			// one open checkout per member, so each row gets its own
			e.exec(fmt.Sprintf(`INSERT INTO open_checkouts (user_id, session_id, created_at) VALUES ($1::uuid,$2, NOW() - INTERVAL '%d days')`, age), e.user("Checkout "+tag), tag)
			return `SELECT COUNT(*) FROM open_checkouts WHERE session_id=$1`, []any{tag}
		}},
		{"path_points", 2, func(age int, tag string) (string, []any) {
			// one row per member and window, so each row gets its own member
			m := e.user("Path " + tag)
			e.exec(fmt.Sprintf(`INSERT INTO path_points (user_id, cell_lat, cell_lng, window_start) VALUES ($1::uuid, 1, 1, NOW() - INTERVAL '%d days')`, age), m)
			return `SELECT COUNT(*) FROM path_points WHERE user_id=$1::uuid`, []any{m}
		}},
		{"profile_visits", 14, func(age int, tag string) (string, []any) {
			// one row per viewer and target, so each row gets its own pair of members
			viewer, target := e.user("Viewer "+tag), e.user("Target "+tag)
			e.exec(fmt.Sprintf(`INSERT INTO profile_visits (viewer_id, target_id, last_visit_at) VALUES ($1::uuid,$2::uuid, NOW() - INTERVAL '%d days')`, age), viewer, target)
			return `SELECT COUNT(*) FROM profile_visits WHERE viewer_id=$1::uuid AND target_id=$2::uuid`, []any{viewer, target}
		}},
		{"retention_runs", 30, func(age int, tag string) (string, []any) {
			e.exec(fmt.Sprintf(`INSERT INTO retention_runs (subject, ran_at) VALUES ($1, NOW() - INTERVAL '%d days')`, age), tag)
			return `SELECT COUNT(*) FROM retention_runs WHERE subject=$1`, []any{tag}
		}},
	}

	type probe struct {
		sql  string
		args []any
	}
	older, younger := map[string]probe{}, map[string]probe{}
	for _, c := range cases {
		k := rand.Int63()
		o, y := fmt.Sprintf("o%d", k), fmt.Sprintf("y%d", k) // short: some columns are 32 characters
		oq, oa := c.insert(c.days+1, o)
		yq, ya := c.insert(c.days-1, y)
		older[c.subject], younger[c.subject] = probe{oq, oa}, probe{yq, ya}
	}

	if _, err := retention.Purge(ctx, e.db); err != nil {
		t.Fatal(err)
	}
	for _, c := range cases {
		if n := e.count(older[c.subject].sql, older[c.subject].args...); n != 0 {
			t.Errorf("%s: a record a day older than %d days must be deleted, %d remain", c.subject, c.days, n)
		}
		if n := e.count(younger[c.subject].sql, younger[c.subject].args...); n != 1 {
			t.Errorf("%s: a record a day younger than %d days must stay, found %d", c.subject, c.days, n)
		}
	}

	// Every subject the registry lists with a number of days is covered here, so a
	// new one cannot be added without its period being held to the SQL.
	covered := map[string]bool{
		"daily_pick_runs": true, // pick days: TestRetentionRuleKeepsTheRightPickDaysAtFixedInstants
		"group_td":        true, // by a game's last move and its room: TestGroupTruthOrDareGamesDoNotOutliveTheirGroupMatchOrAWeekOfSilence
	}
	for _, c := range cases {
		covered[c.subject] = true
	}
	for _, s := range retention.Default(e.db).Subjects() {
		if !covered[s.Name] {
			t.Errorf("%s is registered but its period is not held to the SQL here: add it to this test", s.Name)
		}
	}
}
