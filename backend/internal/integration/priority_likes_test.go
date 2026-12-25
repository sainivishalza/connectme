package integration

import (
	"encoding/json"
	"testing"
	"time"
)

// Likes from VIP (Platinum) members come first in "Likes you": above super
// likes, which in turn stay above ordinary ones. A lapsed plan counts for nothing.
func TestVIPLikesComeFirstInLikesYou(t *testing.T) {
	e, _ := needPay(t)
	me := e.user("Receiver")
	vip, lapsed, star, plain := e.user("Vip"), e.user("Lapsed"), e.user("Star"), e.user("Plain")
	e.subscribe(me, "gold", "active", 30*24*time.Hour)
	e.subscribe(vip, "platinum", "active", 30*24*time.Hour)
	e.subscribe(lapsed, "platinum", "active", -time.Hour)

	like := func(from, action string) {
		t.Helper()
		e.exec(`INSERT INTO swipes (actor_id, target_id, action, created_at) VALUES ($1::uuid,$2::uuid,$3,NOW())`, from, me, action)
	}
	// The VIP liked first, so recency alone would put them last.
	like(vip, "like")
	like(star, "superlike")
	like(lapsed, "like")
	like(plain, "like")

	c, b := e.call("GET", "/matching/likes-you", nil, me)
	if c != 200 {
		t.Fatalf("likes-you: %d %s", c, b)
	}
	var r struct {
		Profiles []struct {
			Ref string `json:"ref"`
		} `json:"profiles"`
	}
	if err := json.Unmarshal(b, &r); err != nil {
		t.Fatal(err)
	}
	var got []string
	for _, p := range r.Profiles {
		got = append(got, p.Ref)
	}
	want := []string{e.refOf(vip), e.refOf(star), e.refOf(plain), e.refOf(lapsed)}
	if len(got) != len(want) {
		t.Fatalf("likes: %v", got)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Fatalf("order: got %v want %v", got, want)
		}
	}
}
