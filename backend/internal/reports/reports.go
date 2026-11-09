// Package reports is the one place a report is made. A report is a member's
// (or the system's) note to staff about another member or about something they
// made: it names who, why, what the reporter saw, and optionally the object it is
// about. Every report in the app goes through File, so a report is validated the
// same way wherever it starts, and the rest of what staff see and do with reports
// (who may see which kind, what is kept) has one place to live.
package reports

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
)

// ErrInvalid wraps every refusal of a filing that could never be a report. It is
// a programming or input error, not a database one, so nothing is sent.
var ErrInvalid = errors.New("invalid report")

const (
	// MaxEvidence is the most evidence lines one report carries.
	MaxEvidence = 50
	// maxReasonLen is the width of the reason column.
	maxReasonLen = 50
)

// memberReasons are the reasons a member can choose when reporting.
var memberReasons = map[string]bool{
	"spam": true, "harassment": true, "fake_profile": true, "inappropriate_content": true,
	"underage": true, "scam": true, "other": true,
}

// systemReasons are filed only by the system, never chosen by a member.
var systemReasons = map[string]bool{
	"auto_review": true, // content a screen flagged for a person to look at
	"csam_hit":    true, // a known-abuse match; admins only (AdminOnly)
}

const (
	// ReasonCSAMHit is the report filed when a scanner matches known abuse.
	ReasonCSAMHit = "csam_hit"
	// ReasonAutoReview is the report filed when a screen flags content for a person.
	ReasonAutoReview = "auto_review"
)

// AdminOnly reports whether reports with this reason are hidden from ordinary
// staff. The CSAM trail has its own admin-only, audited routes, so such a report
// must not show in the queue, in a member's history, or in any count a moderator
// sees: a count is a way of learning that one exists.
func AdminOnly(reason string) bool { return reason == ReasonCSAMHit }

// AdminOnlyReasons lists the reasons AdminOnly is true for, to be passed to a
// query as a parameter (NOT (reason = ANY($n::text[]))), so no query repeats the
// names or builds SQL from them.
func AdminOnlyReasons() []string { return []string{ReasonCSAMHit} }

// SystemReasons lists the reasons only the system files. A statistic about what
// members report leaves these out.
func SystemReasons() []string { return []string{ReasonAutoReview, ReasonCSAMHit} }

// MemberReason reports whether a member may choose the reason.
func MemberReason(r string) bool { return memberReasons[r] }

// KnownReason reports whether the reason is one reports can carry.
func KnownReason(r string) bool { return memberReasons[r] || systemReasons[r] }

// Execer is what File needs of the database: a pool, or a transaction when the
// report must be made together with something else (a suspension, say).
type Execer interface {
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
}

// Filing is one report to be made.
type Filing struct {
	// Reporter is the member making the report; empty for the system.
	Reporter string
	// Reported is the member the report is about.
	Reported string
	Reason   string
	// Details says what kind of thing was reported ("forum thread").
	Details string
	// Evidence is what staff should see, kept with the report so it survives the
	// content being deleted.
	Evidence []string
	// RefKind and RefID name the object the report is about, when there is one
	// ("drink", "masked_room"); both or neither.
	RefKind string
	RefID   string
	// Once files nothing if this reporter already reported this object. The
	// decision is made in the same statement, so two taps cannot both file.
	Once bool
}

func invalid(format string, a ...any) error {
	return fmt.Errorf("%w: %s", ErrInvalid, fmt.Sprintf(format, a...))
}

func validate(f Filing) error {
	if _, err := uuid.Parse(f.Reported); err != nil {
		return invalid("the reported member is not an id")
	}
	if f.Reporter != "" {
		if _, err := uuid.Parse(f.Reporter); err != nil {
			return invalid("the reporter is not an id")
		}
		if f.Reporter == f.Reported {
			return invalid("a member cannot report themself")
		}
	}
	if len(f.Reason) > maxReasonLen {
		return invalid("the reason is longer than %d characters", maxReasonLen)
	}
	if !KnownReason(f.Reason) {
		return invalid("unknown reason %q", f.Reason)
	}
	if (f.RefKind == "") != (f.RefID == "") {
		return invalid("a ref needs both a kind and an id")
	}
	if f.RefID != "" {
		if _, err := uuid.Parse(f.RefID); err != nil {
			return invalid("the ref is not an id")
		}
	}
	if len(f.Evidence) > MaxEvidence {
		return invalid("more than %d evidence lines", MaxEvidence)
	}
	if f.Once && (f.RefID == "" || f.Reporter == "") {
		return invalid("Once needs a reporter and an object")
	}
	return nil
}

const insertSQL = `INSERT INTO reports (reporter_id, reported_id, reason, details, evidence, ref_kind, ref_id)
	VALUES ($1::uuid, $2::uuid, $3, $4, $5::jsonb, $6, $7::uuid)`

const insertOnceSQL = `INSERT INTO reports (reporter_id, reported_id, reason, details, evidence, ref_kind, ref_id)
	SELECT $1::uuid, $2::uuid, $3, $4, $5::jsonb, $6::text, $7::uuid
	 WHERE NOT EXISTS (SELECT 1 FROM reports WHERE reporter_id = $1::uuid AND ref_kind = $6::text AND ref_id = $7::uuid)`

// File makes the report. It returns whether one was made: false only when Once
// is set and the reporter had already reported the object.
func File(ctx context.Context, q Execer, f Filing) (bool, error) {
	if err := validate(f); err != nil {
		return false, err
	}
	lines := f.Evidence
	if lines == nil {
		lines = []string{}
	}
	ev, err := json.Marshal(lines)
	if err != nil {
		return false, err
	}
	var reporter, refKind, refID any // nil is SQL NULL
	if f.Reporter != "" {
		reporter = f.Reporter
	}
	if f.RefID != "" {
		refKind, refID = f.RefKind, f.RefID
	}
	sql := insertSQL
	if f.Once {
		sql = insertOnceSQL
	}
	tag, err := q.Exec(ctx, sql, reporter, f.Reported, f.Reason, f.Details, string(ev), refKind, refID)
	if err != nil {
		return false, err
	}
	return tag.RowsAffected() > 0, nil
}
