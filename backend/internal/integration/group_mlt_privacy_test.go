package integration

import (
	"context"
	"regexp"
	"strings"
	"testing"
)

// Most Likely To lists every member of both groups of a group match. It used to
// name them by profile reference, the same value they have in the nearby feed,
// so an anonymous member of the other group could be matched to their nearby
// card. The response must carry nothing that names a person outside the round:
// not a profile reference, not a user id, and not a handle that survives into
// the next round.
func TestMostLikelyToNeverHandsOutARealReferenceOrAHandleThatCarriesOver(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	a1, a2, b1, gm := e.matchedDoubles(t)

	// Everyone in the match is anonymous, so a real reference would identify a nearby card.
	e.exec(`UPDATE profiles SET mode='incognito', display_name='Real Name'
	         WHERE user_id IN (SELECT m.user_id FROM group_members m JOIN group_matches g ON m.group_id IN (g.group_a, g.group_b) WHERE g.id=$1::uuid)`, gm)
	rows, err := e.db.Query(ctx, `SELECT m.user_id::text, p.public_ref::text FROM group_members m
	  JOIN group_matches g ON m.group_id IN (g.group_a, g.group_b) JOIN profiles p ON p.user_id=m.user_id WHERE g.id=$1::uuid`, gm)
	if err != nil {
		t.Fatal(err)
	}
	var secrets []string // every real identifier of every member
	for rows.Next() {
		var uid, ref string
		if err := rows.Scan(&uid, &ref); err != nil {
			t.Fatal(err)
		}
		secrets = append(secrets, uid, ref)
	}
	rows.Close()
	if len(secrets) != 8 {
		t.Fatalf("expected the four members' ids and references, got %d values", len(secrets))
	}
	assertClean := func(where, raw string) {
		t.Helper()
		for _, s := range secrets {
			if strings.Contains(raw, s) {
				t.Errorf("%s carries a real identifier (%s...): %s", where, s[:8], raw)
			}
		}
		if strings.Contains(raw, "Real Name") {
			t.Errorf("%s names an anonymous member: %s", where, raw)
		}
	}

	base := "/games/group/" + gm + "/mlt"
	c, st, raw := e.mltCall("POST", base+"/start", nil, a1)
	if c != 200 || len(st.Candidates) != 4 {
		t.Fatalf("start: %d %s", c, raw)
	}
	assertClean("the start response", raw)
	handle := regexp.MustCompile(`^[0-9a-f]{24}$`)
	first := map[string]bool{}
	for _, cd := range st.Candidates {
		if !handle.MatchString(cd.ID) {
			t.Errorf("a candidate id should be a round handle, got %q", cd.ID)
		}
		first[cd.ID] = true
	}

	// Voting by handle works and shows only totals; voting by a real reference is refused.
	if c, _, _ := e.mltCall("POST", base+"/vote", map[string]string{"poll_id": st.PollID, "candidate": secrets[1]}, a1); c != 422 {
		t.Errorf("a profile reference must not be accepted as a vote: %d", c)
	}
	target := st.Candidates[0].ID
	c, v, raw := e.mltCall("POST", base+"/vote", map[string]string{"poll_id": st.PollID, "candidate": target}, a1)
	if c != 200 || v.MyVote != target {
		t.Fatalf("vote by handle: %d %s", c, raw)
	}
	assertClean("the vote response", raw)
	total := 0
	for _, cd := range v.Candidates {
		if cd.Count != nil {
			total += *cd.Count
		}
	}
	if total != 1 {
		t.Errorf("the vote should count once, got %d", total)
	}
	// The other group's member, and a second member of the first, see the same.
	for who, uid := range map[string]string{"the other group's member": b1, "a friend": a2} {
		_, _, r := e.mltCall("GET", base, nil, uid)
		assertClean(who+"'s view", r)
	}

	// A handle means nothing outside its round: the next round issues new ones.
	e.exec(`UPDATE group_polls SET closed_at=NOW() WHERE group_match_id=$1::uuid AND closed_at IS NULL`, gm)
	c, st2, raw2 := e.mltCall("POST", base+"/start", nil, a1)
	if c != 200 || len(st2.Candidates) != 4 || st2.PollID == st.PollID {
		t.Fatalf("second round: %d %s", c, raw2)
	}
	assertClean("the second round", raw2)
	for _, cd := range st2.Candidates {
		if first[cd.ID] {
			t.Errorf("handle %q was issued in the first round and again in the second, so it can be followed across rounds", cd.ID)
		}
	}
	// And a handle from the first round does not vote in the second.
	if c, _, _ := e.mltCall("POST", base+"/vote", map[string]string{"poll_id": st2.PollID, "candidate": target}, a1); c != 422 {
		t.Errorf("a handle from another round must be refused: %d", c)
	}
}
