package retention

import (
	"context"
	"errors"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// fakeLedger remembers what it was told.
type fakeLedger struct {
	got []Result
	err error
}

func (f *fakeLedger) Record(_ context.Context, r Result) error {
	f.got = append(f.got, r)
	return f.err
}

func subject(name string, deleted, held int, err error) Subject {
	return Subject{
		Name: name, Keep: "1 day", Why: "a reason", Every: time.Hour,
		Purge: func(context.Context, *pgxpool.Pool) (Outcome, error) {
			return Outcome{Deleted: deleted, Held: held}, err
		},
	}
}

func mustRegister(t *testing.T, r *Registry, s ...Subject) {
	t.Helper()
	for _, x := range s {
		if err := r.Register(x); err != nil {
			t.Fatalf("register %s: %v", x.Name, err)
		}
	}
}

func TestRunOnceRunsEverySubjectInOrderAndReportsWhatEachDid(t *testing.T) {
	r := NewRegistry(nil)
	mustRegister(t, r, subject("a", 3, 0, nil), subject("b", 0, 0, nil), subject("c", 7, 2, nil))
	res := r.RunOnce(context.Background(), nil)
	if len(res) != 3 {
		t.Fatalf("want 3 results, got %d", len(res))
	}
	want := []struct {
		name          string
		deleted, held int
	}{{"a", 3, 0}, {"b", 0, 0}, {"c", 7, 2}}
	for i, w := range want {
		if res[i].Subject != w.name || res[i].Deleted != w.deleted || res[i].Held != w.held || res[i].Err != nil {
			t.Errorf("result %d: %+v, want %+v", i, res[i], w)
		}
	}
}

func TestAFailingSubjectDoesNotStopTheOthersAndIsReported(t *testing.T) {
	boom := errors.New("boom")
	r := NewRegistry(nil)
	mustRegister(t, r, subject("first", 1, 0, nil), subject("broken", 0, 0, boom), subject("last", 5, 0, nil))
	res := r.RunOnce(context.Background(), nil)
	if len(res) != 3 {
		t.Fatalf("every subject must run, got %d results", len(res))
	}
	if !errors.Is(res[1].Err, boom) {
		t.Errorf("the failure must be reported on its own subject, got %+v", res[1])
	}
	if res[0].Err != nil || res[2].Err != nil || res[2].Deleted != 5 {
		t.Errorf("the others must be unaffected: %+v %+v", res[0], res[2])
	}
}

func TestEveryResultIsRecordedInTheLedgerIncludingFailures(t *testing.T) {
	l := &fakeLedger{}
	r := NewRegistry(l)
	mustRegister(t, r, subject("ok", 4, 1, nil), subject("bad", 0, 0, errors.New("nope")))
	r.RunOnce(context.Background(), nil)
	if len(l.got) != 2 {
		t.Fatalf("one ledger entry per subject, got %d", len(l.got))
	}
	if l.got[0].Subject != "ok" || l.got[0].Deleted != 4 || l.got[0].Held != 1 {
		t.Errorf("ledger entry for ok: %+v", l.got[0])
	}
	if l.got[1].Subject != "bad" || l.got[1].Err == nil {
		t.Errorf("ledger entry for bad must carry the error: %+v", l.got[1])
	}
}

func TestALedgerThatFailsDoesNotStopTheRun(t *testing.T) {
	l := &fakeLedger{err: errors.New("ledger down")}
	r := NewRegistry(l)
	mustRegister(t, r, subject("a", 1, 0, nil), subject("b", 2, 0, nil))
	res := r.RunOnce(context.Background(), nil)
	if len(res) != 2 || res[1].Deleted != 2 {
		t.Fatalf("deleting must not depend on the ledger: %+v", res)
	}
	if len(l.got) != 2 {
		t.Errorf("the ledger should still be tried for each subject, got %d", len(l.got))
	}
}

func TestRegisterRefusesADuplicateName(t *testing.T) {
	r := NewRegistry(nil)
	mustRegister(t, r, subject("dup", 0, 0, nil))
	if err := r.Register(subject("dup", 0, 0, nil)); err == nil {
		t.Fatal("two subjects with one name would hide each other in the ledger")
	}
}

func TestRegisterRefusesASubjectThatDoesNotSayWhatHowLongAndWhy(t *testing.T) {
	r := NewRegistry(nil)
	for name, s := range map[string]Subject{
		"no name":    {Keep: "1 day", Why: "x", Every: time.Hour, Purge: subject("n", 0, 0, nil).Purge},
		"no keep":    {Name: "n1", Why: "x", Every: time.Hour, Purge: subject("n", 0, 0, nil).Purge},
		"no why":     {Name: "n2", Keep: "1 day", Every: time.Hour, Purge: subject("n", 0, 0, nil).Purge},
		"no purge":   {Name: "n3", Keep: "1 day", Why: "x", Every: time.Hour},
		"blank":      {Name: "n4", Keep: "  ", Why: "x", Every: time.Hour, Purge: subject("n", 0, 0, nil).Purge},
		"no cadence": {Name: "n5", Keep: "1 day", Why: "x", Purge: subject("n", 0, 0, nil).Purge},
	} {
		if err := r.Register(s); err == nil {
			t.Errorf("%s: a subject must say what it is, how long it is kept and why", name)
		}
	}
	if len(r.Subjects()) != 0 {
		t.Errorf("none of those may be registered, got %d", len(r.Subjects()))
	}
}

func TestACancelledRunStopsBeforeTheNextSubject(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	r := NewRegistry(nil)
	mustRegister(t, r,
		Subject{Name: "stops", Keep: "1 day", Why: "x", Every: time.Hour, Purge: func(context.Context, *pgxpool.Pool) (Outcome, error) {
			cancel()
			return Outcome{Deleted: 1}, nil
		}},
		subject("never", 9, 0, nil),
	)
	res := r.RunOnce(ctx, nil)
	if len(res) != 1 || res[0].Subject != "stops" {
		t.Fatalf("a cancelled run must not start another subject: %+v", res)
	}
}

// The subjects we had before the registry, with the periods they had. Changing a
// period is a decision, so it has to show up here as a changed line.
func TestTheDefaultSubjectsAreTheRulesWeAlreadyHad(t *testing.T) {
	want := [][2]string{
		{"auth_audit_log", "181 days"},
		{"analytics_events", "400 days"},
		{"stripe_events", "35 days"},
		{"email_tokens", "30 days after they expired or were used"},
		{"open_checkouts", "2 days"},
		{"daily_pick_runs", "the current pick day and the two before it"},
		{"group_td", "7 days without a move, or as soon as its group match or room is gone"},
		{"path_points", "48 hours"},
		{"profile_visits", "14 days"},
		{"retention_runs", "30 days"},
	}
	got := Default(nil).Subjects()
	if len(got) != len(want) {
		t.Fatalf("want %d subjects, got %d", len(want), len(got))
	}
	for i, w := range want {
		if got[i].Name != w[0] || got[i].Keep != w[1] {
			t.Errorf("subject %d: %q kept %q, want %q kept %q", i, got[i].Name, got[i].Keep, w[0], w[1])
		}
		if strings.TrimSpace(got[i].Why) == "" {
			t.Errorf("%s has no reason", got[i].Name)
		}
		if got[i].Every != 6*time.Hour || got[i].job() != "retention" {
			t.Errorf("%s: runs every %v under job %q, want every 6h under job \"retention\"", got[i].Name, got[i].Every, got[i].job())
		}
	}
}

// counter is a subject that counts its runs.
func counter(name string, every time.Duration, runs *atomic.Int32) Subject {
	return Subject{Name: name, Keep: "1 day", Why: "a reason", Every: every,
		Purge: func(context.Context, *pgxpool.Pool) (Outcome, error) {
			runs.Add(1)
			return Outcome{Deleted: 1}, nil
		}}
}

func TestStartRunsEachSubjectAtOnceAndThenOnItsOwnCadence(t *testing.T) {
	var fast, slow atomic.Int32
	r := NewRegistry(nil)
	r.report = func(Result) {}
	mustRegister(t, r, counter("fast", 15*time.Millisecond, &fast), counter("slow", time.Hour, &slow))
	ctx, cancel := context.WithCancel(context.Background())
	r.Start(ctx, nil)
	time.Sleep(200 * time.Millisecond)
	if fast.Load() < 4 {
		t.Errorf("a subject that runs every 15ms should have run several times in 200ms, ran %d", fast.Load())
	}
	if slow.Load() != 1 {
		t.Errorf("a subject that runs every hour should have run once, at the start, ran %d", slow.Load())
	}
	cancel()
	time.Sleep(60 * time.Millisecond)
	after := fast.Load()
	time.Sleep(80 * time.Millisecond)
	if fast.Load() != after {
		t.Errorf("a cancelled scheduler must stop: %d runs became %d", after, fast.Load())
	}
}

func TestStartRecordsEveryRunInTheLedgerAndReportsIt(t *testing.T) {
	var runs atomic.Int32
	l := &lockedLedger{}
	var mu sync.Mutex
	var reported []Result
	r := NewRegistry(l)
	r.report = func(res Result) {
		mu.Lock()
		reported = append(reported, res)
		mu.Unlock()
	}
	mustRegister(t, r, counter("c", 10*time.Millisecond, &runs))
	ctx, cancel := context.WithCancel(context.Background())
	r.Start(ctx, nil)
	time.Sleep(100 * time.Millisecond)
	cancel()
	time.Sleep(40 * time.Millisecond)
	mu.Lock()
	defer mu.Unlock()
	if len(reported) == 0 || l.count() == 0 {
		t.Fatalf("every run must be recorded and reported: reported %d, ledger %d", len(reported), l.count())
	}
	if reported[0].Job != "retention" || reported[0].Subject != "c" {
		t.Errorf("a result carries its subject and its job: %+v", reported[0])
	}
}

type lockedLedger struct {
	mu sync.Mutex
	n  int
}

func (l *lockedLedger) Record(context.Context, Result) error {
	l.mu.Lock()
	l.n++
	l.mu.Unlock()
	return nil
}
func (l *lockedLedger) count() int { l.mu.Lock(); defer l.mu.Unlock(); return l.n }

func TestRunRunsOneSubjectByName(t *testing.T) {
	var a, b atomic.Int32
	r := NewRegistry(nil)
	mustRegister(t, r, counter("a", time.Hour, &a), counter("b", time.Hour, &b))
	res, ok := r.Run(context.Background(), nil, "b")
	if !ok || res.Subject != "b" || res.Deleted != 1 || a.Load() != 0 || b.Load() != 1 {
		t.Fatalf("only b should run: %+v ok=%v a=%d b=%d", res, ok, a.Load(), b.Load())
	}
	if _, ok := r.Run(context.Background(), nil, "missing"); ok {
		t.Error("an unknown subject is not run")
	}
}

func TestMetricsAreReportedUnderTheSubjectsOwnJobAndKinds(t *testing.T) {
	var jobs []string
	var items = map[string]int{}
	restore := metricSink(func(job string, _ time.Duration, err error) { jobs = append(jobs, job) },
		func(job, kind string, n int) { items[job+"/"+kind] += n })
	defer restore()

	reportMetrics(Result{Subject: "plain", Job: "retention", Outcome: Outcome{Deleted: 4}})
	reportMetrics(Result{Subject: "named", Job: "geo_retention", Outcome: Outcome{Deleted: 9, Counts: map[string]int{"purged_stays": 2, "auto_checkouts": 3}}})
	if len(jobs) != 2 || jobs[0] != "retention" || jobs[1] != "geo_retention" {
		t.Errorf("each result is a run of its own job: %v", jobs)
	}
	want := map[string]int{"retention/plain": 4, "geo_retention/purged_stays": 2, "geo_retention/auto_checkouts": 3}
	for k, n := range want {
		if items[k] != n {
			t.Errorf("%s: %d, want %d (all: %v)", k, items[k], n, items)
		}
	}
	if _, wrong := items["geo_retention/named"]; wrong {
		t.Error("a subject with named counts reports those, not its total under its own name")
	}
}

// metricSink swaps where metrics go, for the length of a test.
func metricSink(job func(string, time.Duration, error), items func(string, string, int)) func() {
	oj, oi := jobMetric, itemMetric
	jobMetric, itemMetric = job, items
	return func() { jobMetric, itemMetric = oj, oi }
}
