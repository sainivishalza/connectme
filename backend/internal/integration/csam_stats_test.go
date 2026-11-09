package integration

import (
	"context"
	"testing"

	"connectme/internal/reports"
)

// The CSAM report is visible to admins only, in its own audited trail. Ordinary
// staff see statistics about the report queue, and those must not give it away:
// recording a hit must not change any number a moderator is shown.
func TestACSAMHitDoesNotChangeWhatOrdinaryStaffSeeInTheStats(t *testing.T) {
	e := setup(t)
	mod := e.newUser("moderator", true, "Stats reader")
	stats := func() map[string]int {
		t.Helper()
		c, b := e.callAs("GET", "/moderation/stats", nil, mod, "moderator")
		if c != 200 {
			t.Fatalf("stats: %d %s", c, b)
		}
		var m map[string]int
		decodeInto(t, b, &m)
		return m
	}
	before := stats()

	member := e.user("Flagged")
	e.csamHit(member)
	fresh := stats() // the report is minutes old: the counts of recent reports would show it
	for _, k := range []string{"open_reports", "auto_flags_24h", "user_reports_24h"} {
		if before[k] != fresh[k] {
			t.Errorf("%s changed from %d to %d when a CSAM hit was recorded: ordinary staff can see that one happened", k, before[k], fresh[k])
		}
	}
	// Make it the oldest open report there is, so the age of the oldest shows it.
	e.exec(`UPDATE reports SET created_at = NOW() - INTERVAL '40 days' WHERE reason = 'csam_hit' AND reported_id = $1::uuid`, member)
	after := stats()

	if before["oldest_open_days"] != after["oldest_open_days"] {
		t.Errorf("oldest_open_days changed from %d to %d when a CSAM hit was recorded: ordinary staff can see that one happened", before["oldest_open_days"], after["oldest_open_days"])
	}
}

// A CSAM report must not show in the member search, in the appeals list, or in
// the daily report counts that ordinary staff open.
func TestACSAMReportDoesNotShowInMemberSearchAppealsOrDailyCounts(t *testing.T) {
	e := setup(t)
	mod := e.newUser("moderator", true, "Search reader")
	member := e.user("Flagged elsewhere")
	ref := e.refOf(member)

	today := func() int {
		t.Helper()
		c, b := e.callAs("GET", "/moderation/analytics?days=7", nil, mod, "moderator")
		if c != 200 {
			t.Fatalf("analytics: %d %s", c, b)
		}
		var a struct {
			Daily []struct {
				Reports int `json:"reports"`
			} `json:"daily"`
		}
		decodeInto(t, b, &a)
		if len(a.Daily) == 0 {
			t.Fatal("no daily counts")
		}
		return a.Daily[len(a.Daily)-1].Reports
	}
	before := today()
	e.csamHit(member)
	e.exec(`INSERT INTO appeals (user_id, message) VALUES ($1::uuid, 'please look again')`, member)

	if after := today(); after != before {
		t.Errorf("today's report count went from %d to %d when a CSAM hit was recorded", before, after)
	}
	c, b := e.callAs("GET", "/moderation/members?q="+ref, nil, mod, "moderator")
	if c != 200 {
		t.Fatalf("member search: %d %s", c, b)
	}
	var found struct {
		Members []struct {
			Ref         string `json:"ref"`
			OpenReports int    `json:"open_reports"`
		} `json:"members"`
	}
	decodeInto(t, b, &found)
	if len(found.Members) != 1 || found.Members[0].OpenReports != 0 {
		t.Errorf("a member whose only report is a CSAM hit must show no open reports in the search: %+v", found.Members)
	}
	c, b = e.callAs("GET", "/moderation/appeals", nil, mod, "moderator")
	if c != 200 {
		t.Fatalf("appeals: %d %s", c, b)
	}
	var appeals struct {
		Appeals []struct {
			UserRef      string `json:"user_ref"`
			ReportsAbout int    `json:"reports_about"`
		} `json:"appeals"`
	}
	decodeInto(t, b, &appeals)
	seen := false
	for _, a := range appeals.Appeals {
		if a.UserRef == ref {
			seen = true
			if a.ReportsAbout != 0 {
				t.Errorf("the appeal must not count the CSAM report: %d", a.ReportsAbout)
			}
		}
	}
	if !seen {
		t.Fatalf("setup: the appeal is not in the list: %s", b)
	}
}

// Ordinary staff may open a reported member's photos. A CSAM report must not be
// what gives them that access.
func TestACSAMReportDoesNotLetOrdinaryStaffOpenTheMembersPhotos(t *testing.T) {
	e := setup(t)
	mod := e.newUser("moderator", true, "Photo reader")
	member := e.user("Photographed")
	if c := uploadPhoto(e, member, jpegBytesFor(t)); c != 201 && c != 200 {
		t.Fatalf("setup: upload: %d", c)
	}
	var photoID string
	if err := e.db.QueryRow(context.Background(), `SELECT photos->0->>'id' FROM profiles WHERE user_id=$1::uuid`, member).Scan(&photoID); err != nil || photoID == "" {
		t.Fatalf("setup: no photo: %v", err)
	}
	path := "/moderation/users/" + e.refOf(member) + "/photos/" + photoID

	e.csamHit(member)
	if c, _ := e.callAs("GET", path, nil, mod, "moderator"); c != 404 {
		t.Fatalf("a CSAM report alone must not open the photos to ordinary staff: %d", c)
	}
	// Control: an ordinary open report does open them, so this test can tell the two apart.
	if _, err := reports.File(context.Background(), e.db, reports.Filing{Reporter: e.user("Complainant"), Reported: member, Reason: "spam", Details: "profile"}); err != nil {
		t.Fatal(err)
	}
	if c, _ := e.callAs("GET", path, nil, mod, "moderator"); c == 404 {
		t.Fatalf("an ordinary open report must still let staff open the photos (got %d)", c)
	}
}

// The member's own data export counts reports about them. A CSAM report must not
// be in that count: telling the person is not the export's job.
func TestACSAMReportIsNotInTheMembersOwnDataExport(t *testing.T) {
	e := setup(t)
	member := e.user("Exporter")
	about := func() int {
		t.Helper()
		c, b := e.call("GET", "/privacy/export", nil, member)
		if c != 200 {
			t.Fatalf("export: %d %s", c, b)
		}
		var ex struct {
			Reports map[string]int `json:"reports"`
		}
		decodeInto(t, b, &ex)
		return ex.Reports["about_you"]
	}
	before := about()
	e.csamHit(member)
	if after := about(); after != before {
		t.Errorf("about_you went from %d to %d when a CSAM hit was recorded", before, after)
	}
}
