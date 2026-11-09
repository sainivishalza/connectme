// Package retention deletes records that are no longer needed, so personal data
// is not kept longer than its purpose requires. Each rule says how long and why.
package retention

import (
	"context"
	"log/slog"
	"time"

	"connectme/pkg/metrics"

	"github.com/jackc/pgx/v5/pgxpool"
)

// rule is one table and how long its rows are kept.
type rule struct {
	name string
	// sql deletes the rows that are too old; it takes no parameters.
	sql string
}

// rules, with the reason for each period.
var rules = []rule{
	// Security events are for investigating a suspected break-in; six months is
	// enough to notice one. (The table's own trigger refuses earlier deletes.)
	{"auth_audit_log", `DELETE FROM auth_audit_log WHERE created_at < NOW() - INTERVAL '181 days'`},
	// Purchase-funnel counts are compared year on year at most.
	{"analytics_events", `DELETE FROM analytics_events WHERE created_at < NOW() - INTERVAL '400 days'`},
	// Stripe retries an event for about three days and a signed payload older than
	// five minutes is refused anyway, so old event ids guard against nothing.
	{"stripe_events", `DELETE FROM stripe_events WHERE received_at < NOW() - INTERVAL '35 days'`},
	// A reset or verification link is useless a month after it expired or was used.
	{"email_tokens", `DELETE FROM email_tokens WHERE expires_at < NOW() - INTERVAL '30 days' OR used_at < NOW() - INTERVAL '30 days'`},
	// A Stripe checkout page expires within a day, so a record older than two is stale.
	{"open_checkouts", `DELETE FROM open_checkouts WHERE created_at < NOW() - INTERVAL '2 days'`},
	// Daily picks are only read for today, and a member's earlier picks say who was
	// suggested to whom. Keep the current pick day and the two before it (a day
	// starts at 06:00 UTC, as in picks.PickDay); the picks go with their run.
	{"daily_pick_runs", DailyPicksRuleSQL},
}

// DailyPicksRuleSQL deletes a member's daily picks once they are more than two
// pick days old. A pick day starts at 06:00 UTC for everyone, which is why the
// date is NOW() less six hours. A test runs this exact statement at fixed
// instants and holds it to picks.PickDay, so the two cannot drift apart.
const DailyPicksRuleSQL = `DELETE FROM daily_pick_runs WHERE pick_day < ((NOW() AT TIME ZONE 'UTC') - INTERVAL '6 hours')::date - 2`

// Purge applies every rule once and returns how many rows each deleted.
func Purge(ctx context.Context, db *pgxpool.Pool) (map[string]int, error) {
	out := map[string]int{}
	var firstErr error
	for _, r := range rules {
		tag, err := db.Exec(ctx, r.sql)
		if err != nil {
			slog.Error("retention: purge failed", "table", r.name, "err", err)
			if firstErr == nil {
				firstErr = err
			}
			continue // one failing table must not stop the others
		}
		out[r.name] = int(tag.RowsAffected())
	}
	return out, firstErr
}

// StartJob purges every interval until ctx is cancelled.
func StartJob(ctx context.Context, db *pgxpool.Pool, interval time.Duration) {
	go func() {
		t := time.NewTicker(interval)
		defer t.Stop()
		for {
			started := time.Now()
			deleted, err := Purge(ctx, db)
			metrics.Job("retention", time.Since(started), err)
			for table, n := range deleted {
				metrics.JobItems("retention", table, n)
			}
			select {
			case <-ctx.Done():
				return
			case <-t.C:
			}
		}
	}()
}
