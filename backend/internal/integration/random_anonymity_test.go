package integration

import (
	"context"
	"strings"
	"testing"
)

// A stranger from the random queue is anonymous. A profile's reference is the
// same value in the nearby feed, so handing it out would let anyone compare it
// with the cards around them and find the stranger; the card's details (intro,
// status, distance...) would do the same without any reference. So the partner
// is known by an alias that names the pairing, the card is cut down to interest
// tags, and report and block go by the pairing.
func TestRandomPairingPartnerCannotBeJoinedToANearbyCard(t *testing.T) {
	e := setup(t)
	e.freshQueue()
	lat, lng := randomBase()
	a, b, outsider := e.user("Alice Real"), e.user("Bob Real"), e.user("Outsider")
	e.exec(`UPDATE profiles SET tags='{hiking,jazz}', intro='Museums on weekdays', mood='Out for pizza' WHERE user_id IN ($1,$2)`, a, b)
	e.locate(a, lat, lng)
	e.locate(b, lat+0.001, lng)

	e.randJoin(a)
	sb := e.randJoin(b)
	if sb.State != "matched" || sb.Session == nil {
		t.Fatalf("not paired: %+v", sb)
	}
	matchID := sb.Session.MatchID
	alias := "pairing:" + matchID
	refA := e.refOf(a)

	assertNoOneNamed := func(where string, body []byte) {
		t.Helper()
		s := string(body)
		for what, secret := range map[string]string{
			"the partner's profile reference": refA,
			"the partner's intro":             "Museums on weekdays",
			"the partner's status":            "Out for pizza",
			"a distance":                      `"distance"`,
			"a quiz percentage":               `"quiz_match"`,
			"lifestyle details":               `"details"`,
		} {
			if strings.Contains(s, secret) {
				t.Errorf("%s contains %s: %s", where, what, s)
			}
		}
		if !strings.Contains(s, alias) {
			t.Errorf("%s should name the partner by the pairing alias %q: %s", where, alias, s)
		}
		if !strings.Contains(s, "hiking") {
			t.Errorf("%s should still give the interest tags to talk about: %s", where, s)
		}
	}
	_, status := e.call("GET", "/random/status", nil, b)
	assertNoOneNamed("the pairing status", status)
	_, list := e.call("GET", "/matching/matches", nil, b)
	assertNoOneNamed("the matches list", list)

	// Report and block still work, by the pairing.
	if c, body := e.call("POST", "/moderation/reports", map[string]any{"ref": alias, "reason": "spam"}, b); c/100 != 2 {
		t.Fatalf("report by pairing alias: %d %s", c, body)
	}
	if n := e.count(`SELECT COUNT(*) FROM reports WHERE reporter_id=$1 AND reported_id=$2`, b, a); n != 1 {
		t.Fatalf("the report should be about the partner, got %d", n)
	}
	// Only the two people in the pairing can use its alias.
	if c, _ := e.call("POST", "/moderation/reports", map[string]any{"ref": alias, "reason": "spam"}, outsider); c != 404 {
		t.Errorf("a stranger using someone else's pairing alias: want 404, got %d", c)
	}
	// An alias only ever names a random pairing, never an ordinary match.
	carol := e.user("Carol Real")
	e.swipe(a, e.refOf(carol), "like")
	e.swipe(carol, e.refOf(a), "like")
	var ordinary string
	u1, u2 := a, carol
	if u2 < u1 {
		u1, u2 = u2, u1
	}
	if err := e.db.QueryRow(context.Background(), `SELECT id::text FROM matches WHERE user1_id=$1 AND user2_id=$2 AND origin<>'random'`, u1, u2).Scan(&ordinary); err != nil {
		t.Fatalf("ordinary match: %v", err)
	}
	if code, _ := e.call("POST", "/moderation/reports", map[string]any{"ref": "pairing:" + ordinary, "reason": "spam"}, a); code != 404 {
		t.Errorf("a pairing alias naming an ordinary match: want 404, got %d", code)
	}
	if code, body := e.call("POST", "/moderation/blocks", map[string]string{"ref": alias}, b); code != 204 {
		t.Fatalf("block by pairing alias: %d %s", code, body)
	}
	if n := e.count(`SELECT COUNT(*) FROM blocks WHERE blocker_id=$1 AND blocked_id=$2`, b, a); n != 1 {
		t.Errorf("the partner should be blocked, got %d", n)
	}
	if n := e.count(`SELECT COUNT(*) FROM matches WHERE id=$1::uuid AND status='rejected'`, matchID); n != 1 {
		t.Error("blocking the partner should end the pairing")
	}
}
