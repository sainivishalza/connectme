package integration

import (
	"encoding/json"
	"testing"
)

type latestMsg struct {
	MatchID   string `json:"match_id"`
	MessageID string `json:"message_id"`
	Read      bool   `json:"read"`
}

func (e *env) latest(uid string) map[string]latestMsg {
	e.t.Helper()
	c, b := e.call("GET", "/chat/latest", nil, uid)
	if c != 200 {
		e.t.Fatalf("latest: %d %s", c, b)
	}
	var r struct{ Latest []latestMsg }
	if err := json.Unmarshal(b, &r); err != nil {
		e.t.Fatal(err)
	}
	out := map[string]latestMsg{}
	for _, l := range r.Latest {
		out[l.MatchID] = l
	}
	return out
}

// The chat list marks what is new from this: the newest message the other
// person sent in each of the caller's own conversations, and nothing else.
func TestLatestIncomingMessagePerConversation(t *testing.T) {
	e := needChat(t)
	a, b, mid := e.matched()
	stranger := e.user("Stranger")

	if c, _ := e.call("GET", "/chat/latest", nil, ""); c != 401 {
		t.Errorf("without signing in: %d", c)
	}
	if got := e.latest(a); len(got) != 0 {
		t.Errorf("nothing sent yet: %+v", got)
	}

	e.send(b, mid, map[string]any{"type": "text", "ciphertext": ct("b-1")})
	_, second := e.send(b, mid, map[string]any{"type": "text", "ciphertext": ct("b-2")})
	e.send(a, mid, map[string]any{"type": "text", "ciphertext": ct("a-1")}) // my own is never news to me

	got := e.latest(a)
	if len(got) != 1 || got[mid].MessageID != second.ID || got[mid].Read {
		t.Errorf("for the recipient: %+v, want %s unread", got, second.ID)
	}
	if got := e.latest(stranger); len(got) != 0 {
		t.Errorf("a stranger sees someone's conversation: %+v", got)
	}

	if c, body := e.call("POST", "/chat/matches/"+mid+"/read", nil, a); c != 200 {
		t.Fatalf("read: %d %s", c, body)
	}
	if got := e.latest(a); !got[mid].Read {
		t.Errorf("after reading: %+v", got)
	}

	// A blocked conversation drops out for both sides.
	if c, body := e.call("POST", "/moderation/blocks", map[string]string{"ref": e.refOf(b)}, a); c >= 300 {
		t.Fatalf("block: %d %s", c, body)
	}
	for _, who := range []string{a, b} {
		if got := e.latest(who); len(got) != 0 {
			t.Errorf("after a block: %+v", got)
		}
	}
}
