package integration

import (
	"strings"
	"testing"
	"time"
)

// Text a member types that is shown to someone else must be screened first, and
// refused when screening cannot run. These surfaces were found by the column
// test (free_text_columns_test.go): a trusted contact's name and a date plan's
// place are emailed or texted to people outside the app, who never agreed to
// our terms, and a group date's venue and address are shown to every member of
// both groups.

func TestTextSentToATrustedContactIsScreened(t *testing.T) {
	e := setup(t)
	st := e.withAI()
	me := e.user("Careful Member")

	// A blocked name is refused and nothing is stored.
	c, b := e.call("POST", "/safety/contacts", map[string]string{"name": "BADWORD mum", "email": "mum@example.org"}, me)
	if c != 422 || !strings.Contains(string(b), "community rules") {
		t.Fatalf("blocked contact name: %d %s", c, b)
	}
	if n := e.count(`SELECT COUNT(*) FROM trusted_contacts WHERE user_id=$1`, me); n != 0 {
		t.Fatalf("a blocked name was stored: %d rows", n)
	}

	// Screening that cannot run refuses; it never lets the name through.
	e.breakAI(st, true)
	c, b = e.call("POST", "/safety/contacts", map[string]string{"name": "Mum", "email": "mum@example.org"}, me)
	e.wantUnavailable("contact name while the AI service errors", c, b)
	if n := e.count(`SELECT COUNT(*) FROM trusted_contacts WHERE user_id=$1`, me); n != 0 {
		t.Fatalf("an unscreened name was stored: %d rows", n)
	}
	e.breakAI(st, false)

	// A clean name works, and a plan's place is screened the same way.
	if c, b := e.call("POST", "/safety/contacts", map[string]string{"name": "Mum", "email": "mum@example.org"}, me); c != 201 {
		t.Fatalf("clean contact: %d %s", c, b)
	}
	e.exec(`UPDATE trusted_contacts SET confirmed_at=NOW() WHERE user_id=$1`, me)
	var contact string
	if err := e.db.QueryRow(t.Context(), `SELECT id::text FROM trusted_contacts WHERE user_id=$1`, me).Scan(&contact); err != nil {
		t.Fatal(err)
	}
	plan := func(place string) (int, []byte) {
		return e.call("POST", "/safety/plans", map[string]any{"contact_id": contact, "place": place,
			"meet_at": time.Now().Add(3 * time.Hour).UTC().Format(time.RFC3339), "checkin_after_min": 120}, me)
	}
	c, b = plan("BADWORD bar")
	if c != 422 || !strings.Contains(string(b), "community rules") {
		t.Fatalf("blocked place: %d %s", c, b)
	}
	e.breakAI(st, true)
	c, b = plan("The Corner Cafe")
	e.wantUnavailable("place while the AI service errors", c, b)
	e.breakAI(st, false)
	if n := e.count(`SELECT COUNT(*) FROM date_plans WHERE user_id=$1`, me); n != 0 {
		t.Fatalf("a refused place was stored: %d rows", n)
	}
	if c, b := plan("The Corner Cafe"); c != 201 {
		t.Fatalf("clean place: %d %s", c, b)
	}
}

func TestGroupDateVenueAndAddressAreScreened(t *testing.T) {
	e := setup(t)
	st := e.withAI()
	lat, lng := randomBase()
	a1, a2, ga := e.double(lat, lng, "dinner")
	b1, b2, gb := e.double(lat+0.001, lng+0.001, "dinner")
	e.groupMatch(ga, gb, a1)
	e.groupMatch(gb, ga, b1)
	e.groupMatch(ga, gb, a2)
	_, r := e.groupMatch(gb, ga, b2)
	if !r.Matched {
		t.Fatal("groups did not match")
	}
	start := time.Now().Add(48 * time.Hour).UTC().Format(time.RFC3339)
	sched := func(venue, addr string) (int, []byte) {
		return e.call("POST", "/groups/"+ga+"/schedule", map[string]any{"group_match_id": r.GroupMatchID, "venue": venue, "address": addr, "starts_at": start}, a1)
	}
	for _, c := range []struct{ what, venue, addr string }{
		{"venue", "BADWORD Bistro", "1 High Street"},
		{"address", "Bistro", "BADWORD Street"},
	} {
		code, b := sched(c.venue, c.addr)
		if code != 422 || !strings.Contains(string(b), "community rules") {
			t.Errorf("blocked %s: %d %s", c.what, code, b)
		}
	}
	e.breakAI(st, true)
	code, b := sched("Bistro", "1 High Street")
	e.wantUnavailable("group date while the AI service errors", code, b)
	e.breakAI(st, false)
	if n := e.count(`SELECT COUNT(*) FROM group_dates WHERE group_match_id=$1::uuid`, r.GroupMatchID); n != 0 {
		t.Fatalf("a refused group date was stored: %d rows", n)
	}
	if code, b := sched("Bistro", "1 High Street"); code != 201 {
		t.Fatalf("clean group date: %d %s", code, b)
	}
}
