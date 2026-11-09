package integration

import (
	"context"
	"testing"

	"connectme/internal/reports"
)

// The staff view of a member counts the reports about them and lists the recent
// ones. A CSAM report is admin-only, so neither the counts nor the list may show
// it to ordinary staff.
func TestACSAMReportDoesNotShowInTheStaffViewOfTheMember(t *testing.T) {
	e := setup(t)
	mod := e.newUser("moderator", true, "Detail reader")
	member := e.user("Flagged in detail")
	ref := e.refOf(member)
	e.csamHit(member)

	view := func() (about, open, recent int) {
		t.Helper()
		c, b := e.callAs("GET", "/moderation/users/"+ref, nil, mod, "moderator")
		if c != 200 {
			t.Fatalf("staff view: %d %s", c, b)
		}
		var v struct {
			ReportsAbout int              `json:"reports_about"`
			OpenReports  int              `json:"open_reports"`
			Recent       []map[string]any `json:"recent_reports"`
		}
		decodeInto(t, b, &v)
		return v.ReportsAbout, v.OpenReports, len(v.Recent)
	}
	if about, open, recent := view(); about != 0 || open != 0 || recent != 0 {
		t.Fatalf("a CSAM report must not show to ordinary staff: reports_about=%d open_reports=%d recent=%d", about, open, recent)
	}

	// Control: an ordinary report about the same member is counted and listed.
	reporter := e.user("Ordinary reporter")
	if _, err := reports.File(context.Background(), e.db, reports.Filing{Reporter: reporter, Reported: member, Reason: "spam", Details: "profile"}); err != nil {
		t.Fatal(err)
	}
	if about, open, recent := view(); about != 1 || open != 1 || recent != 1 {
		t.Fatalf("an ordinary report is counted: reports_about=%d open_reports=%d recent=%d", about, open, recent)
	}
}
