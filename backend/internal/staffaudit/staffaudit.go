// Package staffaudit is the one place a staff action is written to the audit
// log. The log is append-only (the table's trigger refuses updates and deletes)
// and staff must not be able to act or look without leaving a trace, so a failure
// to record is always returned to the caller, which fails the action.
//
// A caller that also changes data passes its transaction, so the action and its
// record commit or roll back together; a read that only needs a trace passes the
// pool.
package staffaudit

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"regexp"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
)

// ErrInvalid wraps every refusal of an entry that could not be an audit record.
var ErrInvalid = errors.New("invalid audit entry")

// maxActionLen is the width of the action column.
const maxActionLen = 40

// actionRE is the shape of an action name: lower-case words joined by
// underscores ("resolve_report", "investment_approve"). A free-text action would
// make the log unsearchable.
var actionRE = regexp.MustCompile(`^[a-z][a-z0-9_]+$`)

// Execer is what Record needs of the database: a pool, or a transaction.
type Execer interface {
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
}

// Entry is one staff action to record.
type Entry struct {
	// Actor is the staff member's user id, and Role their role at the time
	// ("moderator" or "admin").
	Actor string
	Role  string
	// Action names what they did, in the form actionRE allows.
	Action string
	// TargetUser and ReportID say who it was about and which report, when they apply.
	TargetUser string
	ReportID   string
	// Detail is structured context. Never put a password, token, email address or
	// message in it: the log is read by every admin.
	Detail map[string]any
}

func invalid(format string, a ...any) error {
	return fmt.Errorf("%w: %s", ErrInvalid, fmt.Sprintf(format, a...))
}

func validate(e Entry) (detail []byte, err error) {
	if _, perr := uuid.Parse(e.Actor); perr != nil {
		return nil, invalid("the actor is not an id")
	}
	if e.Role != "moderator" && e.Role != "admin" {
		return nil, invalid("the role must be moderator or admin, not %q", e.Role)
	}
	if len(e.Action) > maxActionLen || !actionRE.MatchString(e.Action) {
		return nil, invalid("the action %q is not a lower-case name of up to %d characters", e.Action, maxActionLen)
	}
	if e.TargetUser != "" {
		if _, perr := uuid.Parse(e.TargetUser); perr != nil {
			return nil, invalid("the target is not an id")
		}
	}
	if e.ReportID != "" {
		if _, perr := uuid.Parse(e.ReportID); perr != nil {
			return nil, invalid("the report is not an id")
		}
	}
	d := e.Detail
	if d == nil {
		d = map[string]any{}
	}
	detail, merr := json.Marshal(d)
	if merr != nil {
		return nil, invalid("the detail is not JSON: %v", merr)
	}
	return detail, nil
}

const insertSQL = `INSERT INTO staff_audit_log (actor_id, actor_role, action, target_user_id, report_id, detail)
	VALUES ($1::uuid, $2, $3, $4::uuid, $5::uuid, $6::jsonb)`

// Record appends the entry to the audit log. A failure is returned: the caller
// must not let the action stand without it.
func Record(ctx context.Context, q Execer, e Entry) error {
	detail, err := validate(e)
	if err != nil {
		return err
	}
	var target, report any // nil is SQL NULL
	if e.TargetUser != "" {
		target = e.TargetUser
	}
	if e.ReportID != "" {
		report = e.ReportID
	}
	_, err = q.Exec(ctx, insertSQL, e.Actor, e.Role, e.Action, target, report, string(detail))
	return err
}
