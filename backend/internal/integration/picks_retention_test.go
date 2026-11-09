package integration

import (
	"context"
	"strings"
	"testing"
	"time"

	"connectme/internal/picks"
	"connectme/internal/retention"
)

// A member's daily picks are only ever read for today, so older ones are dead
// weight that also says who was suggested to whom. They are kept for the current
// pick day and the two before it, then deleted with the picks that hang off them.
func TestDailyPicksAreKeptForTwoPickDaysAndThenDeleted(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	viewer, chosen := e.user("Pick viewer"), e.user("Pick chosen")

	// The pick day is whatever picks.PickDay says it is, so the rule cannot drift from it.
	dayAgo := func(n int) string { return picks.PickDay(time.Now().Add(-time.Duration(n) * 24 * time.Hour)) }
	for _, ago := range []int{0, 1, 2, 3, 10} {
		if _, err := e.db.Exec(ctx, `INSERT INTO daily_pick_runs (viewer_id, pick_day) VALUES ($1::uuid, $2::date)`, viewer, dayAgo(ago)); err != nil {
			t.Fatal(err)
		}
		if _, err := e.db.Exec(ctx, `INSERT INTO daily_picks (viewer_id, pick_day, position, target_id) VALUES ($1::uuid, $2::date, 1, $3::uuid)`, viewer, dayAgo(ago), chosen); err != nil {
			t.Fatal(err)
		}
	}

	deleted, err := retention.Purge(ctx, e.db)
	if err != nil {
		t.Fatal(err)
	}
	if deleted["daily_pick_runs"] < 2 {
		t.Errorf("daily_pick_runs: deleted %d, want at least 2", deleted["daily_pick_runs"])
	}

	for _, c := range []struct {
		ago  int
		kept bool
	}{{0, true}, {1, true}, {2, true}, {3, false}, {10, false}} {
		want := 0
		if c.kept {
			want = 1
		}
		runs := e.count(`SELECT COUNT(*) FROM daily_pick_runs WHERE viewer_id=$1::uuid AND pick_day=$2::date`, viewer, dayAgo(c.ago))
		rows := e.count(`SELECT COUNT(*) FROM daily_picks WHERE viewer_id=$1::uuid AND pick_day=$2::date`, viewer, dayAgo(c.ago))
		if runs != want || rows != want {
			t.Errorf("pick day %d days ago: %d runs and %d picks, want %d of each", c.ago, runs, rows, want)
		}
	}
}

// The retention rule counts pick days in SQL; the app counts them in Go. They
// must agree at every instant, above all around 06:00 UTC, where an error in the
// offset would delete today's picks or keep old ones. This runs the real rule
// with NOW() replaced by a fixed instant, inside a transaction that is rolled
// back, and checks that exactly the current pick day and the two before it stay.
func TestRetentionRuleKeepsTheRightPickDaysAtFixedInstants(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	viewer := e.user("Pick day viewer")
	rule := strings.ReplaceAll(retention.DailyPicksRuleSQL, "NOW()", "$1::timestamptz")

	for _, at := range []string{
		"2026-11-09T00:00:00Z", "2026-11-09T05:59:59Z", "2026-11-09T06:00:00Z", "2026-11-09T06:00:01Z",
		"2026-11-09T12:00:00Z", "2026-11-09T23:59:59Z", "2026-03-29T05:59:59Z", "2026-12-31T05:59:59Z", "2026-12-31T06:00:00Z",
	} {
		instant, err := time.Parse(time.RFC3339, at)
		if err != nil {
			t.Fatal(err)
		}
		today, err := time.Parse("2006-01-02", picks.PickDay(instant))
		if err != nil {
			t.Fatal(err)
		}
		tx, err := e.db.Begin(ctx)
		if err != nil {
			t.Fatal(err)
		}
		for ago := 0; ago <= 5; ago++ {
			if _, err := tx.Exec(ctx, `INSERT INTO daily_pick_runs (viewer_id, pick_day) VALUES ($1::uuid, $2::date)`, viewer, today.AddDate(0, 0, -ago).Format("2006-01-02")); err != nil {
				t.Fatal(err)
			}
		}
		if _, err := tx.Exec(ctx, rule, instant); err != nil {
			t.Fatal(err)
		}
		rows, err := tx.Query(ctx, `SELECT to_char(pick_day, 'YYYY-MM-DD') FROM daily_pick_runs WHERE viewer_id = $1::uuid ORDER BY pick_day DESC`, viewer)
		if err != nil {
			t.Fatal(err)
		}
		var kept []string
		for rows.Next() {
			var d string
			if err := rows.Scan(&d); err != nil {
				t.Fatal(err)
			}
			kept = append(kept, d)
		}
		rows.Close()
		_ = tx.Rollback(ctx)

		want := []string{today.Format("2006-01-02"), today.AddDate(0, 0, -1).Format("2006-01-02"), today.AddDate(0, 0, -2).Format("2006-01-02")}
		if strings.Join(kept, ",") != strings.Join(want, ",") {
			t.Errorf("at %s (pick day %s): kept %v, want %v", at, today.Format("2006-01-02"), kept, want)
		}
	}
}
