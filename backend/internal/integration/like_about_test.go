package integration

import (
	"encoding/json"
	"strings"
	"testing"
	"time"
)

func (e *env) likeAbout(u, target, about, comment string) (int, string) {
	e.t.Helper()
	body := map[string]string{"target_ref": e.refOf(target), "action": "like"}
	if about != "" {
		body["about"] = about
	}
	if comment != "" {
		body["comment"] = comment
	}
	c, b := e.call("POST", "/matching/swipe", body, u)
	return c, string(b)
}

// A like can point at the one prompt or photo that caused it, so the other person
// sees what landed. Only a position is stored (never text), and it is shown under
// the same rule as the note: only when the sender is visible in full.
func TestALikeCanPointAtOnePromptOrPhotoAndOnlyWhenTheSenderIsVisible(t *testing.T) {
	e := setup(t)
	e.withStripe()
	lat, lng := randomBase()
	sender, receiver := e.located("Sender", lat, lng), e.located("Receiver", lat+0.002, lng)
	e.subscribe(receiver, "gold", "active", 24*time.Hour)

	for _, bad := range []string{"prompt:3", "photo:6", "photo:-1", "prompt:", "video:0", "prompt:1;drop", "PROMPT:1", " prompt:1", "prompt:01"} {
		if c, b := e.likeAbout(sender, receiver, bad, ""); c != 422 {
			t.Errorf("about=%q should be refused, got %d %s", bad, c, b)
		}
	}
	// A pass cannot point at anything.
	body := map[string]string{"target_ref": e.refOf(receiver), "action": "pass", "about": "prompt:1"}
	if c, _ := e.call("POST", "/matching/swipe", body, sender); c != 422 {
		t.Errorf("a pass with a pointer: %d", c)
	}

	if c, b := e.likeAbout(sender, receiver, "prompt:1", "Same answer here"); c != 200 {
		t.Fatalf("like about a prompt: %d %s", c, b)
	}
	var ly struct {
		Abouts map[string]string `json:"abouts"`
	}
	_, b := e.call("GET", "/matching/likes-you", nil, receiver)
	_ = json.Unmarshal(b, &ly)
	if ly.Abouts[e.refOf(sender)] != "prompt:1" {
		t.Errorf("likes-you lacks the pointer: %s", b)
	}

	// The receiver likes back about a photo: both sides see both pointers in the match.
	if c, b2 := e.likeAbout(receiver, sender, "photo:0", ""); c != 200 || !strings.Contains(b2, `"their_about":"prompt:1"`) {
		t.Fatalf("matching like should carry their pointer: %d %s", c, b2)
	}
	_, mb := e.call("GET", "/matching/matches", nil, receiver)
	if !strings.Contains(string(mb), `"their_about":"prompt:1"`) || !strings.Contains(string(mb), `"my_about":"photo:0"`) {
		t.Errorf("receiver's match view: %s", mb)
	}
	_, mb = e.call("GET", "/matching/matches", nil, sender)
	if !strings.Contains(string(mb), `"their_about":"photo:0"`) || !strings.Contains(string(mb), `"my_about":"prompt:1"`) {
		t.Errorf("sender's match view: %s", mb)
	}
}

func TestAnAnonymousSendersPointerIsNotShown(t *testing.T) {
	e := setup(t)
	e.withStripe()
	lat, lng := randomBase()
	anon, receiver := e.located("Hidden Sender", lat, lng), e.located("Receiver", lat+0.002, lng)
	e.subscribe(receiver, "gold", "active", 24*time.Hour)
	if c, b := e.call("POST", "/users/me/mode", map[string]string{"mode": "incognito"}, anon); c != 200 {
		t.Fatalf("mode: %d %s", c, b)
	}
	if c, b := e.likeAbout(anon, receiver, "photo:2", ""); c != 200 {
		t.Fatalf("anonymous like about a photo: %d %s", c, b)
	}
	_, b := e.call("GET", "/matching/likes-you", nil, receiver)
	if strings.Contains(string(b), "photo:2") || strings.Contains(string(b), `"abouts"`) {
		t.Errorf("an anonymous sender's pointer must not be shown: %s", b)
	}
	// The like that completes the match answers with the sender's pointer only when they are visible in full.
	c, b2 := e.likeAbout(receiver, anon, "", "")
	if c != 200 || !strings.Contains(b2, `"matched":true`) {
		t.Fatalf("matching like: %d %s", c, b2)
	}
	if strings.Contains(b2, "photo:2") {
		t.Errorf("the match answer must not carry an anonymous sender's pointer: %s", b2)
	}
}
