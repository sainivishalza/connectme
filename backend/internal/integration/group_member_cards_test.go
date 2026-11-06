package integration

import (
	"context"
	"strings"
	"testing"
)

// Seen from the other group of a group match, an Incognito member is just
// "Anonymous": not their profile reference (the same value they have in the
// nearby feed), and not the details that would find their nearby card. Your own
// group's members are your friends and keep their cards.
func TestOtherGroupsIncognitoMembersAreNotShownByReference(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	a1, a2, _, gm := e.matchedDoubles(t)

	var mine, theirs string
	if err := e.db.QueryRow(ctx, `SELECT group_id::text FROM group_members WHERE user_id=$1 LIMIT 1`, a1).Scan(&mine); err != nil {
		t.Fatal(err)
	}
	if err := e.db.QueryRow(ctx, `SELECT CASE WHEN group_a::text=$2 THEN group_b ELSE group_a END::text FROM group_matches WHERE id=$1::uuid`, gm, mine).Scan(&theirs); err != nil {
		t.Fatal(err)
	}
	e.exec(`UPDATE profiles SET mode='incognito', intro='Pottery on Sundays', mood='Out for pizza'
	         WHERE user_id IN (SELECT user_id FROM group_members WHERE group_id=$1::uuid)`, theirs)
	rows, err := e.db.Query(ctx, `SELECT p.public_ref::text FROM profiles p JOIN group_members m ON m.user_id=p.user_id WHERE m.group_id=$1::uuid`, theirs)
	if err != nil {
		t.Fatal(err)
	}
	var theirRefs []string
	for rows.Next() {
		var r string
		if err := rows.Scan(&r); err != nil {
			t.Fatal(err)
		}
		theirRefs = append(theirRefs, r)
	}
	rows.Close()
	if len(theirRefs) != 2 {
		t.Fatalf("expected the other double, got %d members", len(theirRefs))
	}

	c, body := e.call("GET", "/groups/matches", nil, a1)
	if c != 200 {
		t.Fatalf("group matches: %d %s", c, body)
	}
	s := string(body)
	for _, ref := range theirRefs {
		if strings.Contains(s, ref) {
			t.Errorf("an Incognito member of the other group is shown by their profile reference: %s", s)
		}
	}
	for what, secret := range map[string]string{"their intro": "Pottery on Sundays", "their status": "Out for pizza"} {
		if strings.Contains(s, secret) {
			t.Errorf("the other group's Incognito member leaks %s: %s", what, s)
		}
	}
	if !strings.Contains(s, "member:"+theirs) {
		t.Errorf("an anonymous member of the other group should be shown by an alias scoped to that group: %s", s)
	}

	// Structure, not only strings: each member of the other group is exactly an
	// anonymous stand-in with an alias, and carries no field that could be a
	// reference, a distance, an intro, a status, lifestyle answers or a name.
	var gms struct {
		Matches []struct {
			Other struct {
				Members []map[string]any `json:"members"`
			} `json:"other_group"`
		} `json:"matches"`
	}
	decodeInto(t, body, &gms)
	seen := 0
	for _, m := range gms.Matches {
		for _, mem := range m.Other.Members {
			seen++
			for key := range mem {
				switch key {
				case "ref", "anonymous", "mode", "tags":
				default:
					t.Errorf("an anonymous member of the other group carries an unexpected field %q: %v", key, mem)
				}
			}
			if ref, _ := mem["ref"].(string); !strings.HasPrefix(ref, "member:"+theirs+":") {
				t.Errorf("member ref should be the group-scoped alias, got %q", ref)
			}
			if anon, _ := mem["anonymous"].(bool); !anon {
				t.Errorf("member should be marked anonymous: %v", mem)
			}
		}
	}
	if seen != 2 {
		t.Errorf("expected the other double's two members, saw %d", seen)
	}

	// The alias must not move when a member changes mode: it comes from the
	// order people joined, so switching Incognito -> Hotel -> Incognito is not a
	// signal. (A member who switches to Open is shown in full, which is their choice.)
	aliases := func() map[string]bool {
		t.Helper()
		_, b := e.call("GET", "/groups/matches", nil, a1)
		var x struct {
			Matches []struct {
				Other struct {
					Members []map[string]any `json:"members"`
				} `json:"other_group"`
			} `json:"matches"`
		}
		decodeInto(t, b, &x)
		out := map[string]bool{}
		for _, m := range x.Matches {
			for _, mem := range m.Other.Members {
				ref, _ := mem["ref"].(string)
				out[ref] = true
			}
		}
		return out
	}
	first := aliases()
	e.exec(`UPDATE profiles SET mode='hotel' WHERE user_id IN (SELECT user_id FROM group_members WHERE group_id=$1::uuid)`, theirs)
	e.exec(`UPDATE profiles SET mode='incognito' WHERE user_id IN (SELECT user_id FROM group_members WHERE group_id=$1::uuid)`, theirs)
	second := aliases()
	if len(first) != 2 || len(second) != 2 {
		t.Fatalf("expected two aliases each time, got %v and %v", first, second)
	}
	for ref := range first {
		if !second[ref] {
			t.Errorf("alias %q changed after a mode change: %v -> %v", ref, first, second)
		}
	}

	// Your own group is your friends: their cards are unchanged.
	if c, own := e.call("GET", "/groups/"+mine, nil, a1); c != 200 || !strings.Contains(string(own), e.refOf(a2)) {
		t.Errorf("your own group's members must keep their cards: %d %s", c, own)
	}
}
