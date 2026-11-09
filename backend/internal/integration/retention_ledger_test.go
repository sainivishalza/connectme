package integration

import (
	"context"
	"errors"
	"strings"
	"testing"
	"time"

	"connectme/internal/retention"

	"github.com/jackc/pgx/v5/pgxpool"
)

// The retention run ledger: each subject's run is written down, so "is cleanup
// running, and what did it do" can be answered from the database.

// ledgerMark is the newest ledger row so far. A test counts only rows after it,
// so rows written just before it by another test (or a scheduler) do not count.
func ledgerMark(e *env) int {
	return e.count(`SELECT COALESCE(MAX(id), 0)::int FROM retention_runs`)
}

func TestEachRetentionRunIsRecordedInTheLedger(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	u := e.user("Ledger")
	e.exec(`INSERT INTO auth_audit_log (user_id, event, created_at) VALUES ($1::uuid,'login_ok', NOW() - INTERVAL '300 days')`, u)
	mark := ledgerMark(e)

	reg := retention.Default(e.db)
	results := reg.RunOnce(ctx, e.db)
	if len(results) != len(reg.Subjects()) {
		t.Fatalf("every subject should have run, got %d of %d", len(results), len(reg.Subjects()))
	}
	for _, s := range reg.Subjects() {
		n := e.count(`SELECT COUNT(*) FROM retention_runs WHERE subject=$1 AND id > $2 AND error=''`, s.Name, mark)
		if n != 1 {
			t.Errorf("%s: want one clean ledger row for this run, found %d", s.Name, n)
		}
	}
	if e.count(`SELECT COUNT(*) FROM retention_runs WHERE subject='auth_audit_log' AND id > $1 AND deleted >= 1`, mark) != 1 {
		t.Error("the ledger must say the old audit event was deleted")
	}
}

func TestAFailingSubjectIsRecordedWithAShortenedError(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	mark := ledgerMark(e)
	name := uniq("failing")
	reg := retention.NewRegistry(retention.NewDBLedger(e.db))
	if err := reg.Register(retention.Subject{
		Name: name, Keep: "1 day", Why: "a test", Every: time.Hour,
		Purge: func(context.Context, *pgxpool.Pool) (retention.Outcome, error) {
			return retention.Outcome{}, errors.New(strings.Repeat("x", 500))
		},
	}); err != nil {
		t.Fatal(err)
	}
	okName := uniq("fine")
	if err := reg.Register(retention.Subject{
		Name: okName, Keep: "1 day", Why: "a test", Every: time.Hour,
		Purge: func(context.Context, *pgxpool.Pool) (retention.Outcome, error) {
			return retention.Outcome{Deleted: 3, Held: 2}, nil
		},
	}); err != nil {
		t.Fatal(err)
	}
	reg.RunOnce(ctx, e.db)

	if e.count(`SELECT COUNT(*) FROM retention_runs WHERE subject=$1 AND id > $2 AND length(error)=200`, name, mark) != 1 {
		t.Error("a failure must be recorded with its error cut to 200 characters")
	}
	if e.count(`SELECT COUNT(*) FROM retention_runs WHERE subject=$1 AND id > $2 AND deleted=3 AND held=2 AND error=''`, okName, mark) != 1 {
		t.Error("the subject after the failing one must still run and be recorded with its counts")
	}
}

func TestTheLedgerIsKeptThirtyDaysAndNoLonger(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	old, recent := uniq("ledger-old"), uniq("ledger-recent")
	e.exec(`INSERT INTO retention_runs (subject, ran_at) VALUES ($1, NOW() - INTERVAL '31 days'), ($2, NOW() - INTERVAL '29 days')`, old, recent)

	if _, err := retention.Purge(ctx, e.db); err != nil {
		t.Fatal(err)
	}
	if e.count(`SELECT COUNT(*) FROM retention_runs WHERE subject=$1`, old) != 0 {
		t.Error("a ledger row older than 30 days must be deleted")
	}
	if e.count(`SELECT COUNT(*) FROM retention_runs WHERE subject=$1`, recent) != 1 {
		t.Error("a ledger row younger than 30 days must stay")
	}
}
