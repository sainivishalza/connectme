package integration

import (
	"strings"
	"testing"
)

// A drink is anonymous to the person who receives it. The screen never showed
// the sender, but the API once handed the recipient's app the sender's profile
// reference, which is the same reference the guest feed uses, so a modified app
// could tell which anonymous guest card sent it. "The screen ignores it" is not
// anonymity: the response itself must carry nothing that names or joins to the
// sender. Staff can still find the sender from the opaque drink id.
func TestDrinkNeverNamesItsSender(t *testing.T) {
	e := setup(t)
	lat, lng := randomBase()
	hotelID := e.hotel(lat, lng)

	sender, recipient, stranger := e.user("Sender Sam"), e.user("Recipient Rae"), e.user("Stranger Sue")
	e.locate(sender, lat, lng)
	e.locate(recipient, lat+0.0003, lng+0.0003)
	for _, u := range []string{sender, recipient} {
		if c, b := e.call("POST", "/geo/checkin", map[string]string{"hotel_id": hotelID}, u); c != 201 {
			t.Fatalf("check-in: %d %s", c, b)
		}
	}
	// Refs rotate on check-in, so read the sender's current one only now.
	senderRef := e.refOf(sender)
	if c, b := e.call("POST", "/geo/hotels/"+hotelID+"/drink", map[string]string{"to_ref": e.refOf(recipient)}, sender); c != 204 {
		t.Fatalf("drink: %d %s", c, b)
	}

	c, body := e.call("GET", "/geo/hotels/"+hotelID+"/drinks", nil, recipient)
	if c != 200 {
		t.Fatalf("drinks: %d %s", c, body)
	}
	var out struct {
		Drinks []map[string]any `json:"drinks"`
	}
	decodeInto(t, body, &out)
	if len(out.Drinks) != 1 {
		t.Fatalf("want one drink, got %s", body)
	}
	for key := range out.Drinks[0] {
		if key != "id" && key != "created_at" {
			t.Errorf("a drink carries only its id and time, but has %q: %s", key, body)
		}
	}
	for what, secret := range map[string]string{
		"sender's user id":       sender,
		"sender's profile ref":   senderRef,
		"sender's display name":  "Sender Sam",
		"a from_ref field":       "from_ref",
		"a sender or from field": "sender",
	} {
		if strings.Contains(strings.ToLower(string(body)), strings.ToLower(secret)) {
			t.Errorf("the drinks response contains %s: %s", what, body)
		}
	}
	drinkID, _ := out.Drinks[0]["id"].(string)
	if drinkID == "" {
		t.Fatalf("a drink needs an opaque id so it can be reported: %s", body)
	}

	// Only staff can turn that id into a sender, and doing so leaves a trail.
	path := "/moderation/drinks/" + drinkID + "/sender"
	for who, uid := range map[string]string{"recipient": recipient, "sender": sender, "stranger": stranger} {
		if c, _ := e.call("GET", path, nil, uid); c != 403 {
			t.Errorf("%s resolving a drink sender: want 403, got %d", who, c)
		}
	}
	mod := e.newUser("moderator", true, "Mod")
	if n := e.count(`SELECT COUNT(*) FROM staff_audit_log WHERE action='resolve_drink_sender' AND actor_id=$1`, mod); n != 0 {
		t.Fatalf("no resolve should be logged yet, got %d", n)
	}
	c, body = e.callAs("GET", path, nil, mod, "moderator")
	if c != 200 {
		t.Fatalf("moderator resolving a drink: %d %s", c, body)
	}
	var got struct {
		DrinkID   string `json:"drink_id"`
		SenderRef string `json:"sender_ref"`
	}
	decodeInto(t, body, &got)
	if got.DrinkID != drinkID || got.SenderRef != senderRef {
		t.Fatalf("resolved the wrong sender: %s", body)
	}
	if n := e.count(`SELECT COUNT(*) FROM staff_audit_log WHERE action='resolve_drink_sender' AND actor_id=$1 AND target_user_id=$2`, mod, sender); n != 1 {
		t.Fatalf("resolving a drink sender must be audited against the sender, got %d", n)
	}
	for _, bad := range []string{"00000000-0000-0000-0000-000000000000", "not-an-id"} {
		if c, _ := e.callAs("GET", "/moderation/drinks/"+bad+"/sender", nil, mod, "moderator"); c != 404 {
			t.Errorf("unknown drink %q: want 404, got %d", bad, c)
		}
	}
}
