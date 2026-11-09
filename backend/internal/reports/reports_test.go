package reports

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
)

// fakeDB records the one statement File sends and answers with a row count.
type fakeDB struct {
	sql  string
	args []any
	rows int64
	err  error
	n    int
}

func (f *fakeDB) Exec(_ context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	f.n++
	f.sql, f.args = sql, args
	return pgconn.NewCommandTag("INSERT 0 " + string(rune('0'+f.rows))), f.err
}

const (
	reporter = "11111111-1111-1111-1111-111111111111"
	reported = "22222222-2222-2222-2222-222222222222"
	ref      = "33333333-3333-3333-3333-333333333333"
)

func ok() Filing {
	return Filing{Reporter: reporter, Reported: reported, Reason: "spam", Details: "post comment", Evidence: []string{"buy now"}}
}

func TestFileSendsOneInsertWithTheValuesGiven(t *testing.T) {
	db := &fakeDB{rows: 1}
	created, err := File(context.Background(), db, ok())
	if err != nil || !created {
		t.Fatalf("created=%v err=%v", created, err)
	}
	if db.n != 1 || !strings.Contains(db.sql, "INSERT INTO reports") {
		t.Fatalf("one INSERT INTO reports expected, got %d calls: %s", db.n, db.sql)
	}
	if db.args[0] != reporter || db.args[1] != reported || db.args[2] != "spam" || db.args[3] != "post comment" {
		t.Errorf("reporter, reported, reason and details must come first: %v", db.args)
	}
	var ev []string
	if err := json.Unmarshal([]byte(db.args[4].(string)), &ev); err != nil || len(ev) != 1 || ev[0] != "buy now" {
		t.Errorf("evidence must be a JSON array of the lines given: %v (%v)", db.args[4], err)
	}
	if db.args[5] != nil || db.args[6] != nil {
		t.Errorf("a report about a person has no ref: %v %v", db.args[5], db.args[6])
	}
}

func TestASystemReportHasNoReporterAndNoEvidenceIsAnEmptyList(t *testing.T) {
	db := &fakeDB{rows: 1}
	f := Filing{Reported: reported, Reason: "auto_review", Details: "video: blocked upload"}
	if _, err := File(context.Background(), db, f); err != nil {
		t.Fatal(err)
	}
	if db.args[0] != nil {
		t.Errorf("an automatic flag has no reporter, so NULL: %v", db.args[0])
	}
	if db.args[4] != "[]" {
		t.Errorf("no evidence is an empty list, not null: %v", db.args[4])
	}
}

func TestAReportAboutAnObjectCarriesItsKindAndId(t *testing.T) {
	db := &fakeDB{rows: 1}
	f := ok()
	f.RefKind, f.RefID = "masked_room", ref
	if _, err := File(context.Background(), db, f); err != nil {
		t.Fatal(err)
	}
	if db.args[5] != "masked_room" || db.args[6] != ref {
		t.Errorf("ref kind and id must be sent: %v %v", db.args[5], db.args[6])
	}
}

func TestOnceFilesNothingASecondTimeForTheSameObject(t *testing.T) {
	db := &fakeDB{rows: 0}
	f := ok()
	f.RefKind, f.RefID, f.Once = "drink", ref, true
	created, err := File(context.Background(), db, f)
	if err != nil || created {
		t.Fatalf("a repeat must report created=false without error: %v %v", created, err)
	}
	if !strings.Contains(db.sql, "NOT EXISTS") {
		t.Errorf("Once must be decided in the same statement, so two taps cannot both file: %s", db.sql)
	}
}

func TestFileRefusesWhatCannotBeAReport(t *testing.T) {
	long := strings.Repeat("x", 51)
	many := make([]string, MaxEvidence+1)
	for i := range many {
		many[i] = "x"
	}
	cases := map[string]func(*Filing){
		"no reported member":         func(f *Filing) { f.Reported = "" },
		"reported is not an id":      func(f *Filing) { f.Reported = "not-a-uuid" },
		"reporter is not an id":      func(f *Filing) { f.Reporter = "nope" },
		"reporting yourself":         func(f *Filing) { f.Reporter = f.Reported },
		"no reason":                  func(f *Filing) { f.Reason = "" },
		"an unknown reason":          func(f *Filing) { f.Reason = "because" },
		"a reason too long to store": func(f *Filing) { f.Reason = long },
		"a ref kind without an id":   func(f *Filing) { f.RefKind = "drink" },
		"a ref id without a kind":    func(f *Filing) { f.RefID = ref },
		"a ref id that is not an id": func(f *Filing) { f.RefKind, f.RefID = "drink", "x" },
		"too much evidence":          func(f *Filing) { f.Evidence = many },
		"once without a ref":         func(f *Filing) { f.Once = true },
		"once without a reporter":    func(f *Filing) { f.Once, f.RefKind, f.RefID, f.Reporter = true, "drink", ref, "" },
	}
	for name, mutate := range cases {
		db := &fakeDB{rows: 1}
		f := ok()
		mutate(&f)
		created, err := File(context.Background(), db, f)
		if err == nil || !errors.Is(err, ErrInvalid) || created {
			t.Errorf("%s: want ErrInvalid and nothing filed, got created=%v err=%v", name, created, err)
		}
		if db.n != 0 {
			t.Errorf("%s: nothing may reach the database", name)
		}
	}
}

func TestADatabaseErrorIsReturnedNotHidden(t *testing.T) {
	boom := errors.New("boom")
	created, err := File(context.Background(), &fakeDB{err: boom}, ok())
	if !errors.Is(err, boom) || created {
		t.Fatalf("created=%v err=%v", created, err)
	}
}

func TestEveryReasonAMemberCanChooseIsAKnownReason(t *testing.T) {
	for _, r := range []string{"spam", "harassment", "fake_profile", "inappropriate_content", "underage", "scam", "other"} {
		if !KnownReason(r) || !MemberReason(r) {
			t.Errorf("%s must be a reason a member can choose", r)
		}
	}
	for _, r := range []string{"auto_review", "csam_hit"} {
		if !KnownReason(r) {
			t.Errorf("%s must be a known system reason", r)
		}
		if MemberReason(r) {
			t.Errorf("%s is filed by the system; a member must never be able to choose it", r)
		}
	}
	if KnownReason("") || KnownReason("anything else") {
		t.Error("an unknown reason is not known")
	}
}

func TestOnlyTheCSAMReportIsHiddenFromOrdinaryStaff(t *testing.T) {
	if !AdminOnly("csam_hit") {
		t.Error("a CSAM report is admin-only")
	}
	for _, r := range []string{"spam", "harassment", "fake_profile", "inappropriate_content", "underage", "scam", "other", "auto_review", ""} {
		if AdminOnly(r) {
			t.Errorf("%q must be visible to ordinary staff", r)
		}
	}
	if got := AdminOnlyReasons(); len(got) != 1 || got[0] != "csam_hit" {
		t.Errorf("the admin-only reasons: %v", got)
	}
}

func TestTheListsAgreeWithTheRules(t *testing.T) {
	for _, r := range AdminOnlyReasons() {
		if !AdminOnly(r) || !KnownReason(r) || MemberReason(r) {
			t.Errorf("%s must be admin-only, known, and never chosen by a member", r)
		}
	}
	system := map[string]bool{}
	for _, r := range SystemReasons() {
		system[r] = true
		if MemberReason(r) || !KnownReason(r) {
			t.Errorf("%s is a system reason: known, and not one a member can choose", r)
		}
	}
	for _, r := range AdminOnlyReasons() {
		if !system[r] {
			t.Errorf("an admin-only reason (%s) is filed by the system, so it is in SystemReasons", r)
		}
	}
	if !system["auto_review"] || !system["csam_hit"] || len(system) != 2 {
		t.Errorf("the system reasons are auto_review and csam_hit: %v", system)
	}
}
