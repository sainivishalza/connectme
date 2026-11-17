// Package retention deletes records that are no longer needed, so personal data
// is not kept longer than its purpose requires.
//
// Every kind of record that is deleted by age is a Subject: a name, how long it
// is kept, why, what (if anything) holds a row back, and the function that
// deletes what is due. Subjects are registered once, run by one scheduler, and
// each run is written to a ledger, so "is cleanup running, and what did it do"
// has an answer.
package retention

import (
	"context"
	"fmt"
	"log/slog"
	"strings"
	"time"

	"connectme/pkg/metrics"

	"github.com/jackc/pgx/v5/pgxpool"
)

// Outcome is what one subject did in one run.
type Outcome struct {
	Deleted int // rows removed
	Held    int // rows that were due but are kept, because something holds them
	// Counts are named tallies for the metrics, when a job reports more than one
	// kind of thing ("purged_stays", "auto_checkouts"). Without them the metrics
	// get Deleted, under the subject's name.
	Counts map[string]int
}

// Subject is one kind of record that is deleted when it is too old.
type Subject struct {
	// Name is what the ledger and the metrics call it: usually the table.
	Name string
	// Keep says how long a record is kept, in words ("181 days").
	Keep string
	// Why says what the period is for.
	Why string
	// Hold says what stops a due record being deleted ("" when nothing does).
	Hold string
	// Every is how often it runs. A subject runs once when the server starts and
	// then every Every.
	Every time.Duration
	// Job is the name its runs are reported under in the metrics. Alerts watch
	// some of these names, so a job keeps the name it always had. "" means
	// "retention".
	Job string
	// Purge deletes what is due and reports what it did.
	Purge func(ctx context.Context, db *pgxpool.Pool) (Outcome, error)
}

func (s Subject) job() string {
	if s.Job == "" {
		return "retention"
	}
	return s.Job
}

// Result is one subject's part of one run.
type Result struct {
	Subject string
	Job     string
	Outcome
	Err  error
	Took time.Duration
}

// Ledger remembers each result.
type Ledger interface {
	Record(ctx context.Context, r Result) error
}

// Registry holds the subjects and runs them.
type Registry struct {
	subjects []Subject
	names    map[string]bool
	ledger   Ledger
	report   func(Result) // where a scheduled run is reported; the metrics unless a test swaps it
}

// NewRegistry makes an empty registry. A nil ledger records nothing.
func NewRegistry(l Ledger) *Registry {
	return &Registry{names: map[string]bool{}, ledger: l, report: reportMetrics}
}

// Register adds a subject. A subject must say what it is, how long it is kept,
// why, and how it is deleted, and two cannot share a name.
func (r *Registry) Register(s Subject) error {
	switch {
	case strings.TrimSpace(s.Name) == "":
		return fmt.Errorf("retention: a subject needs a name")
	case strings.TrimSpace(s.Keep) == "":
		return fmt.Errorf("retention: %s does not say how long it is kept", s.Name)
	case strings.TrimSpace(s.Why) == "":
		return fmt.Errorf("retention: %s does not say why it is kept that long", s.Name)
	case s.Purge == nil:
		return fmt.Errorf("retention: %s has no way to delete what is due", s.Name)
	case s.Every <= 0:
		return fmt.Errorf("retention: %s does not say how often it runs", s.Name)
	case r.names[s.Name]:
		return fmt.Errorf("retention: %s is registered twice", s.Name)
	}
	r.names[s.Name] = true
	r.subjects = append(r.subjects, s)
	return nil
}

// Subjects returns the registered subjects in the order they run.
func (r *Registry) Subjects() []Subject { return append([]Subject(nil), r.subjects...) }

// run runs one subject, times it and writes the ledger. A failing ledger does
// not undo a delete, so it is logged and nothing more.
func (r *Registry) run(ctx context.Context, db *pgxpool.Pool, s Subject) Result {
	started := time.Now()
	o, err := s.Purge(ctx, db)
	res := Result{Subject: s.Name, Job: s.job(), Outcome: o, Err: err, Took: time.Since(started)}
	if err != nil && ctx.Err() == nil {
		slog.Error("retention: purge failed", "subject", s.Name, "err", err)
	}
	if r.ledger != nil {
		if lerr := r.ledger.Record(ctx, res); lerr != nil && ctx.Err() == nil {
			slog.Error("retention: could not record a run", "subject", s.Name, "err", lerr)
		}
	}
	return res
}

// RunOnce runs every subject once, in order. One failing subject does not stop
// the others, and a failing ledger does not stop deleting. A cancelled context
// stops before the next subject.
func (r *Registry) RunOnce(ctx context.Context, db *pgxpool.Pool) []Result {
	var out []Result
	for _, s := range r.subjects {
		if ctx.Err() != nil {
			break
		}
		out = append(out, r.run(ctx, db, s))
	}
	return out
}

// Run runs the named subject once. It reports false for a name that is not
// registered.
func (r *Registry) Run(ctx context.Context, db *pgxpool.Pool, name string) (Result, bool) {
	for _, s := range r.subjects {
		if s.Name == name {
			return r.run(ctx, db, s), true
		}
	}
	return Result{}, false
}

// Start runs every subject once now and then on its own cadence, until ctx is
// cancelled. Each run is written to the ledger and reported to the metrics under
// the subject's job name.
func (r *Registry) Start(ctx context.Context, db *pgxpool.Pool) {
	for _, s := range r.subjects {
		go func() {
			t := time.NewTicker(s.Every)
			defer t.Stop()
			for {
				res := r.run(ctx, db, s)
				if ctx.Err() == nil {
					r.report(res)
					if res.Err == nil && res.Deleted > 0 {
						slog.Info("retention: deleted", "subject", s.Name, "deleted", res.Deleted, "held", res.Held)
					}
				}
				select {
				case <-ctx.Done():
					return
				case <-t.C:
				}
			}
		}()
	}
}

// jobMetric and itemMetric are where reports go; tests swap them.
var (
	jobMetric  = metrics.Job
	itemMetric = metrics.JobItems
)

// reportMetrics reports one run: a run of the subject's job, and what it did.
func reportMetrics(res Result) {
	jobMetric(res.Job, res.Took, res.Err)
	if res.Counts == nil {
		itemMetric(res.Job, res.Subject, res.Deleted)
		return
	}
	for kind, n := range res.Counts {
		itemMetric(res.Job, kind, n)
	}
}

// sqlSubject is a subject deleted by one statement that takes no parameters.
func sqlSubject(name, keep, why, sql string) Subject {
	return Subject{Name: name, Keep: keep, Why: why, Every: 6 * time.Hour, Purge: func(ctx context.Context, db *pgxpool.Pool) (Outcome, error) {
		tag, err := db.Exec(ctx, sql)
		if err != nil {
			return Outcome{}, err
		}
		return Outcome{Deleted: int(tag.RowsAffected())}, nil
	}}
}

// DailyPicksRuleSQL deletes a member's daily picks once they are more than two
// pick days old. A pick day starts at 06:00 UTC for everyone, which is why the
// date is NOW() less six hours. A test runs this exact statement at fixed
// instants and holds it to picks.PickDay, so the two cannot drift apart.
const DailyPicksRuleSQL = `DELETE FROM daily_pick_runs WHERE pick_day < ((NOW() AT TIME ZONE 'UTC') - INTERVAL '6 hours')::date - 2`

// groupTDSQL deletes a Truth or Dare game a week after its last move, and as soon
// as its room is gone: a masked room that no longer exists, or a group match that
// is not 'matched' any more (ended, or deleted with a group). A masked room's own
// games are also deleted with the room (games.ExpireMasked).
const groupTDSQL = `DELETE FROM group_td t
 WHERE t.updated_at < NOW() - INTERVAL '7 days'
    OR (NOT EXISTS (SELECT 1 FROM masked_rooms r WHERE r.id = t.room_id)
        AND NOT EXISTS (SELECT 1 FROM group_matches g WHERE g.id = t.room_id AND g.status = 'matched'))`

// ledgerSQL deletes ledger rows after 30 days: the ledger is a record that
// cleanup runs, not an archive.
const ledgerSQL = `DELETE FROM retention_runs WHERE ran_at < NOW() - INTERVAL '30 days'`

// Default is the registry the server runs: every subject we delete by age, with
// the reason for each period, recording to the database.
func Default(db *pgxpool.Pool) *Registry {
	r := NewRegistry(NewDBLedger(db))
	for _, s := range []Subject{
		sqlSubject("auth_audit_log", "181 days",
			"Security events are for investigating a suspected break-in; six months is enough to notice one. (The table's own trigger refuses earlier deletes.)",
			`DELETE FROM auth_audit_log WHERE created_at < NOW() - INTERVAL '181 days'`),
		sqlSubject("analytics_events", "400 days",
			"Purchase-funnel counts are compared year on year at most.",
			`DELETE FROM analytics_events WHERE created_at < NOW() - INTERVAL '400 days'`),
		sqlSubject("stripe_events", "35 days",
			"Stripe retries an event for about three days and a signed payload older than five minutes is refused anyway, so old event ids guard against nothing.",
			`DELETE FROM stripe_events WHERE received_at < NOW() - INTERVAL '35 days'`),
		sqlSubject("email_tokens", "30 days after they expired or were used",
			"A reset or verification link is useless a month after it expired or was used.",
			`DELETE FROM email_tokens WHERE expires_at < NOW() - INTERVAL '30 days' OR used_at < NOW() - INTERVAL '30 days'`),
		sqlSubject("open_checkouts", "2 days",
			"A Stripe checkout page expires within a day, so a record older than two is stale.",
			`DELETE FROM open_checkouts WHERE created_at < NOW() - INTERVAL '2 days'`),
		sqlSubject("daily_pick_runs", "the current pick day and the two before it",
			"Daily picks are only read for today, and earlier ones say who was suggested to whom. The picks go with their run.",
			DailyPicksRuleSQL),
		sqlSubject("group_td", "7 days without a move, or as soon as its group match or room is gone",
			"A Truth or Dare game is working state with member ids in it: nobody resumes one after a week, and one whose group match has ended or whose masked room is deleted can never be played again.",
			groupTDSQL),
		sqlSubject("path_points", "48 hours",
			"Crossed paths only compares the last two days; a point older than that can never make a crossing, and it says where a member was.",
			`DELETE FROM path_points WHERE window_start < NOW() - INTERVAL '48 hours'`),
		sqlSubject("profile_visits", "14 days",
			"A visit is only useful as a recent \"who looked\"; both people agreed to it, and a fortnight is long enough to see it.",
			`DELETE FROM profile_visits WHERE last_visit_at < NOW() - INTERVAL '14 days'`),
		sqlSubject("retention_runs", "30 days",
			"The ledger is a record that cleanup runs, not an archive.",
			ledgerSQL),
	} {
		if err := r.Register(s); err != nil {
			panic(err.Error()) // a programming error, found the first time the server starts
		}
	}
	return r
}

// Purge runs every default subject once, without recording, and returns how many
// rows each deleted. The first error, if any, is returned after all have run.
func Purge(ctx context.Context, db *pgxpool.Pool) (map[string]int, error) {
	reg := Default(db)
	reg.ledger = nil
	out := map[string]int{}
	var firstErr error
	for _, res := range reg.RunOnce(ctx, db) {
		if res.Err != nil {
			if firstErr == nil {
				firstErr = res.Err
			}
			continue
		}
		out[res.Subject] = res.Deleted
	}
	return out, firstErr
}
