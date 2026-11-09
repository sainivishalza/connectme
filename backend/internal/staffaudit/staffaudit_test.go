package staffaudit

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
)

type fakeDB struct {
	sql  string
	args []any
	err  error
	n    int
}

func (f *fakeDB) Exec(_ context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	f.n++
	f.sql, f.args = sql, args
	return pgconn.NewCommandTag("INSERT 0 1"), f.err
}

const (
	actor  = "11111111-1111-1111-1111-111111111111"
	target = "22222222-2222-2222-2222-222222222222"
	report = "33333333-3333-3333-3333-333333333333"
)

func entry() Entry {
	return Entry{Actor: actor, Role: "moderator", Action: "resolve_report", TargetUser: target, ReportID: report, Detail: map[string]any{"action": "ban"}}
}

func TestRecordSendsOneInsertWithTheValuesGiven(t *testing.T) {
	db := &fakeDB{}
	if err := Record(context.Background(), db, entry()); err != nil {
		t.Fatal(err)
	}
	if db.n != 1 || !strings.Contains(db.sql, "INSERT INTO staff_audit_log") {
		t.Fatalf("one INSERT INTO staff_audit_log expected: %d %s", db.n, db.sql)
	}
	if db.args[0] != actor || db.args[1] != "moderator" || db.args[2] != "resolve_report" || db.args[3] != target || db.args[4] != report {
		t.Errorf("actor, role, action, target and report first: %v", db.args)
	}
	var d map[string]any
	if err := json.Unmarshal([]byte(db.args[5].(string)), &d); err != nil || d["action"] != "ban" {
		t.Errorf("detail must be the JSON of the map given: %v (%v)", db.args[5], err)
	}
}

func TestOptionalIdsAreNullAndNoDetailIsAnEmptyObject(t *testing.T) {
	db := &fakeDB{}
	e := Entry{Actor: actor, Role: "admin", Action: "view_audit_log"}
	if err := Record(context.Background(), db, e); err != nil {
		t.Fatal(err)
	}
	if db.args[3] != nil || db.args[4] != nil {
		t.Errorf("no target and no report are NULL: %v %v", db.args[3], db.args[4])
	}
	if db.args[5] != "{}" {
		t.Errorf("no detail is an empty object, not null: %v", db.args[5])
	}
}

func TestRecordRefusesWhatCannotBeAnAuditEntry(t *testing.T) {
	cases := map[string]func(*Entry){
		"no actor":                 func(e *Entry) { e.Actor = "" },
		"an actor that is no id":   func(e *Entry) { e.Actor = "x" },
		"an ordinary member":       func(e *Entry) { e.Role = "user" },
		"no role":                  func(e *Entry) { e.Role = "" },
		"no action":                func(e *Entry) { e.Action = "" },
		"a one-letter action":      func(e *Entry) { e.Action = "x" },
		"capitals in the action":   func(e *Entry) { e.Action = "ResolveReport" },
		"a space in the action":    func(e *Entry) { e.Action = "resolve report" },
		"an action too long":       func(e *Entry) { e.Action = "a" + strings.Repeat("b", 40) },
		"a target that is no id":   func(e *Entry) { e.TargetUser = "x" },
		"a report that is no id":   func(e *Entry) { e.ReportID = "x" },
		"a detail that is no JSON": func(e *Entry) { e.Detail = map[string]any{"f": func() {}} },
	}
	for name, mutate := range cases {
		db := &fakeDB{}
		e := entry()
		mutate(&e)
		err := Record(context.Background(), db, e)
		if !errors.Is(err, ErrInvalid) {
			t.Errorf("%s: want ErrInvalid, got %v", name, err)
		}
		if db.n != 0 {
			t.Errorf("%s: nothing may reach the database", name)
		}
	}
}

func TestADatabaseErrorIsReturnedSoTheActionCanFailClosed(t *testing.T) {
	boom := errors.New("boom")
	if err := Record(context.Background(), &fakeDB{err: boom}, entry()); !errors.Is(err, boom) {
		t.Fatalf("a failure to record must be returned, not hidden: %v", err)
	}
}
