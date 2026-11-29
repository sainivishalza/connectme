package integration

import (
	"encoding/base64"
	"testing"
)

// Group members can ask for each other's keys again and again (the app does, to
// reach members who set it up later). Like the one-to-one request (decision 122),
// that must not use up more than one single-use key per member per day.
func TestAskingForGroupKeysAgainDoesNotDrainOneTimePrekeys(t *testing.T) {
	e := needChat(t)
	lat, lng := randomBase()
	a1, a2, ga := e.double(lat, lng, "hiking")
	b1, b2, gb := e.double(lat+0.002, lng, "hiking")
	e.groupMatch(ga, gb, a1)
	e.groupMatch(ga, gb, a2)
	e.groupMatch(gb, ga, b1)
	_, r := e.groupMatch(gb, ga, b2)
	if !r.Matched {
		t.Fatal("setup: expected group match")
	}
	gm := r.GroupMatchID

	mk := func(seed byte) string {
		b := make([]byte, 33)
		for i := range b {
			b[i] = seed
		}
		return base64.StdEncoding.EncodeToString(b)
	}
	users := []string{a1, a2, b1, b2}
	for i, u := range users {
		c, _ := e.call("POST", "/chat/keys", map[string]any{
			"registration_id": 200 + i, "identity_key": mk(byte(1 + i)), "signed_prekey_id": 1,
			"signed_prekey": mk(byte(20 + i)), "signed_prekey_sig": mk(byte(40 + i)),
			"one_time_prekeys": []map[string]any{
				{"key_id": 1, "public_key": mk(byte(60 + i))},
				{"key_id": 2, "public_key": mk(byte(80 + i))},
				{"key_id": 3, "public_key": mk(byte(100 + i))},
			},
		}, u)
		if c != 204 {
			t.Fatalf("upload keys %d: %d", i, c)
		}
	}
	left := func(u string) int {
		return e.count(`SELECT COUNT(*) FROM one_time_prekeys WHERE user_id=$1::uuid`, u)
	}
	type members struct {
		Members []struct {
			IdentityKey string `json:"identity_key"`
			PreKey      *struct {
				KeyID int `json:"key_id"`
			} `json:"prekey"`
		}
	}
	fetch := func(as string) (with int, total int) {
		c, body := e.call("GET", "/chat/groups/"+gm+"/keys", nil, as)
		if c != 200 {
			t.Fatalf("fetch: %d %s", c, body)
		}
		var m members
		decodeInto(t, body, &m)
		for _, x := range m.Members {
			if x.IdentityKey == "" {
				t.Fatalf("a member came without an identity key: %s", body)
			}
			if x.PreKey != nil {
				with++
			}
		}
		return with, len(m.Members)
	}

	if with, total := fetch(a1); with != 3 || total != 3 {
		t.Fatalf("first fetch: %d single-use keys for %d members, want 3 for 3", with, total)
	}
	for i := 0; i < 4; i++ {
		if with, total := fetch(a1); with != 0 || total != 3 {
			t.Fatalf("repeat fetch: %d single-use keys for %d members, want 0 for 3", with, total)
		}
	}
	for _, u := range []string{a2, b1, b2} {
		if n := left(u); n != 2 {
			t.Errorf("a member has %d single-use keys left after repeats, want 2", n)
		}
	}
	// The limit is per asker: another member still gets one.
	if with, _ := fetch(a2); with != 3 {
		t.Errorf("another asker got %d single-use keys, want 3", with)
	}
	// And it is per day.
	e.exec(`UPDATE group_prekey_fetches SET fetched_at = NOW() - INTERVAL '25 hours' WHERE requester = $1::uuid`, a1)
	if with, _ := fetch(a1); with != 3 {
		t.Errorf("a day later: %d single-use keys, want 3", with)
	}
}
