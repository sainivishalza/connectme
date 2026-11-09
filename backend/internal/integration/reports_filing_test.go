package integration

import (
	"context"
	"errors"
	"testing"

	"connectme/internal/reports"

	"github.com/google/uuid"
)

// reports.File against the real database: the SQL itself, in each form it takes
// (a plain report, a system report, a report about an object, and a report that
// may be made only once). The unit tests use a fake database and cannot see a
// type error in the statement.

func TestFileMakesAReportWithEverythingStaffNeed(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	reporter, reported := e.user("Reporter"), e.user("Reported")

	created, err := reports.File(ctx, e.db, reports.Filing{
		Reporter: reporter, Reported: reported, Reason: "scam", Details: "forum thread",
		Evidence: []string{"title", "body with 'quotes' and \"double quotes\""},
	})
	if err != nil || !created {
		t.Fatalf("created=%v err=%v", created, err)
	}
	var reason, details, status string
	var evidence string
	if err := e.db.QueryRow(ctx, `SELECT reason, details, status, evidence::text FROM reports WHERE reporter_id=$1::uuid AND reported_id=$2::uuid`, reporter, reported).Scan(&reason, &details, &status, &evidence); err != nil {
		t.Fatal(err)
	}
	if reason != "scam" || details != "forum thread" || status != "open" {
		t.Errorf("reason %q details %q status %q", reason, details, status)
	}
	if evidence != `["title", "body with 'quotes' and \"double quotes\""]` {
		t.Errorf("evidence must round-trip as the lines given: %s", evidence)
	}
}

func TestASystemReportHasNoReporter(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	reported := e.user("Flagged")
	if _, err := reports.File(ctx, e.db, reports.Filing{Reported: reported, Reason: "auto_review", Details: "video: blocked upload", Evidence: []string{"blocked"}}); err != nil {
		t.Fatal(err)
	}
	if e.count(`SELECT COUNT(*) FROM reports WHERE reported_id=$1::uuid AND reporter_id IS NULL AND reason='auto_review' AND ref_kind IS NULL AND ref_id IS NULL`, reported) != 1 {
		t.Error("an automatic flag must have no reporter and no ref")
	}
}

func TestAReportOnceFilesOnlyTheFirstTime(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	reporter, reported := e.user("Reporter"), e.user("Sender")
	object := uuid.NewString()
	f := reports.Filing{Reporter: reporter, Reported: reported, Reason: "harassment", RefKind: "drink", RefID: object, Once: true}

	first, err := reports.File(ctx, e.db, f)
	if err != nil || !first {
		t.Fatalf("the first report must be made: %v %v", first, err)
	}
	second, err := reports.File(ctx, e.db, f)
	if err != nil || second {
		t.Fatalf("a repeat must file nothing and not fail: %v %v", second, err)
	}
	if e.count(`SELECT COUNT(*) FROM reports WHERE reporter_id=$1::uuid AND ref_kind='drink' AND ref_id=$2::uuid`, reporter, object) != 1 {
		t.Error("exactly one report about the object")
	}
	// Another reporter may still report the same object.
	other := f
	other.Reporter = e.user("Second reporter")
	if ok, err := reports.File(ctx, e.db, other); err != nil || !ok {
		t.Errorf("a different reporter can report the same object: %v %v", ok, err)
	}
}

func TestAReportCanBeMadeInsideATransactionAndGoesWithIt(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	reported := e.user("Suspended")
	tx, err := e.db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := reports.File(ctx, tx, reports.Filing{Reported: reported, Reason: "csam_hit", Details: "profile_photo: scanner match, account suspended"}); err != nil {
		t.Fatal(err)
	}
	_ = tx.Rollback(ctx)
	if e.count(`SELECT COUNT(*) FROM reports WHERE reported_id=$1::uuid`, reported) != 0 {
		t.Error("a report made in a transaction that is rolled back must not exist")
	}
}

func TestAnInvalidReportNeverReachesTheDatabase(t *testing.T) {
	e := setup(t)
	reported := e.user("Reported")
	_, err := reports.File(context.Background(), e.db, reports.Filing{Reported: reported, Reason: "because"})
	if !errors.Is(err, reports.ErrInvalid) {
		t.Fatalf("want ErrInvalid, got %v", err)
	}
	if e.count(`SELECT COUNT(*) FROM reports WHERE reported_id=$1::uuid`, reported) != 0 {
		t.Error("nothing may be stored")
	}
}
