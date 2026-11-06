package integration

import (
	"strings"
	"testing"
)

// "Looking for" (men, women, everyone) was saved on the profile but nothing
// ever read it, so setting it did nothing, and it is close to sexual-
// orientation data. It is no longer collected: older app builds still send it,
// so the API accepts and drops it. Values saved earlier are left alone until a
// purge is approved, but are never returned or exported.
func TestLookingForIsNoLongerCollected(t *testing.T) {
	e := setup(t)
	u := e.user("Lena")

	for _, v := range []string{"women", "banana"} {
		if c, b := e.call("PATCH", "/users/me", map[string]any{"bio": "hello", "looking_for": v}, u); c/100 != 2 {
			t.Fatalf("an older app sending looking_for=%q must not be refused: %d %s", v, c, b)
		}
	}
	if n := e.count(`SELECT COUNT(*) FROM profiles WHERE user_id=$1 AND looking_for IS NOT NULL`, u); n != 0 {
		t.Fatal("looking_for must not be stored any more")
	}

	// A value saved before this change stays in the database, and goes nowhere.
	e.exec(`UPDATE profiles SET looking_for='men' WHERE user_id=$1`, u)
	if _, me := e.call("GET", "/users/me", nil, u); strings.Contains(string(me), "looking_for") {
		t.Errorf("the profile must not return looking_for: %s", me)
	}
	if c, exp := e.call("GET", "/privacy/export", nil, u); c != 200 || strings.Contains(string(exp), "looking_for") {
		t.Errorf("the data export must not include looking_for: %d %s", c, exp)
	}
}
