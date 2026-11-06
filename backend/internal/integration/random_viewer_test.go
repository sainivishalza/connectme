package integration

import "testing"

// The pairing card is per viewer: it shows only the interests the viewer and
// the stranger share. Two strangers with identical profiles show two different
// viewers two different cards, so a card cannot be matched to a nearby card by
// its tag list alone, and each viewer is told only what they already had in
// common with the stranger.
func TestRandomPairingCardShowsOnlySharedInterestsPerViewer(t *testing.T) {
	e := setup(t)
	e.freshQueue()
	s1, s2 := e.user("Stranger One"), e.user("Stranger Two")
	v1, v2 := e.user("Viewer One"), e.user("Viewer Two")
	e.exec(`UPDATE profiles SET tags='{hiking,jazz,chess,cooking}' WHERE user_id IN ($1,$2)`, s1, s2)
	e.exec(`UPDATE profiles SET tags='{hiking,chess,golf}' WHERE user_id=$1`, v1)
	e.exec(`UPDATE profiles SET tags='{jazz,cooking,sailing}' WHERE user_id=$1`, v2)

	e.randJoin(s1)
	if s := e.randJoin(v1); s.State != "matched" {
		t.Fatalf("first pairing: %+v", s)
	}
	e.freshQueue()
	e.randJoin(s2)
	if s := e.randJoin(v2); s.State != "matched" {
		t.Fatalf("second pairing: %+v", s)
	}

	tagsSeenBy := func(uid string) []string {
		t.Helper()
		_, body := e.call("GET", "/random/status", nil, uid)
		var st struct {
			Session struct {
				Peer struct {
					Tags []string `json:"tags"`
				} `json:"peer"`
			} `json:"session"`
		}
		decodeInto(t, body, &st)
		return st.Session.Peer.Tags
	}
	a, b := tagsSeenBy(v1), tagsSeenBy(v2)
	has := func(list []string, tag string) bool {
		for _, x := range list {
			if x == tag {
				return true
			}
		}
		return false
	}
	if len(a) != 2 || !has(a, "hiking") || !has(a, "chess") {
		t.Errorf("viewer one should see only hiking and chess, got %v", a)
	}
	if len(b) != 2 || !has(b, "jazz") || !has(b, "cooking") {
		t.Errorf("viewer two should see only jazz and cooking, got %v", b)
	}
	for _, leaked := range []string{"jazz", "cooking", "golf"} {
		if has(a, leaked) {
			t.Errorf("viewer one was shown %q, which they do not share with the stranger", leaked)
		}
	}
	for _, leaked := range []string{"hiking", "chess", "sailing"} {
		if has(b, leaked) {
			t.Errorf("viewer two was shown %q, which they do not share with the stranger", leaked)
		}
	}
}
