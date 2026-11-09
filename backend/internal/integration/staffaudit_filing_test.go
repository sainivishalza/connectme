package integration

import (
	"context"
	"errors"
	"testing"

	"connectme/internal/staffaudit"
)

// staffaudit.Record against the real table, in the two forms callers use: with
// the pool (a read that only needs a trace) and inside the transaction of the
// action it records.

func TestRecordWritesTheEntryWithEverythingTheLogHolds(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	mod := e.newUser("moderator", true, "Auditor")
	target := e.user("Looked at")

	err := staffaudit.Record(ctx, e.db, staffaudit.Entry{Actor: mod, Role: "moderator", Action: "view_user", TargetUser: target, Detail: map[string]any{"reason": "report", "n": 2}})
	if err != nil {
		t.Fatal(err)
	}
	var role, action, detail string
	if err := e.db.QueryRow(ctx, `SELECT actor_role, action, detail::text FROM staff_audit_log WHERE actor_id=$1::uuid AND target_user_id=$2::uuid`, mod, target).Scan(&role, &action, &detail); err != nil {
		t.Fatal(err)
	}
	if role != "moderator" || action != "view_user" || detail != `{"n": 2, "reason": "report"}` {
		t.Errorf("role %q action %q detail %s", role, action, detail)
	}
}

func TestAnEntryRecordedInATransactionGoesWithIt(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	admin := e.newUser("admin", true, "Toggler")

	tx, err := e.db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if err := staffaudit.Record(ctx, tx, staffaudit.Entry{Actor: admin, Role: "admin", Action: "feature_toggle", Detail: map[string]any{"feature": "x"}}); err != nil {
		t.Fatal(err)
	}
	_ = tx.Rollback(ctx)
	if e.count(`SELECT COUNT(*) FROM staff_audit_log WHERE actor_id=$1::uuid`, admin) != 0 {
		t.Error("an entry written in a transaction that rolls back must not exist: the action and its record stand or fall together")
	}
}

func TestAnInvalidEntryIsNeverStored(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	member := e.user("Not staff")
	err := staffaudit.Record(ctx, e.db, staffaudit.Entry{Actor: member, Role: "user", Action: "view_user"})
	if !errors.Is(err, staffaudit.ErrInvalid) {
		t.Fatalf("want ErrInvalid, got %v", err)
	}
	if e.count(`SELECT COUNT(*) FROM staff_audit_log WHERE actor_id=$1::uuid`, member) != 0 {
		t.Error("nothing may be stored")
	}
}
