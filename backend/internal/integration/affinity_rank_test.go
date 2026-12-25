package integration

import (
	"encoding/json"
	"testing"
)

// Among people equally near, those who share an interest with someone the
// viewer has liked come first. Distance still wins over shared interests.
func TestNearbyPrefersTheInterestsOfPeopleYouLiked(t *testing.T) {
	e := setup(t)
	me, liked := e.user("Viewer"), e.user("LikedBefore")
	alike, other, farAlike := e.user("Alike"), e.user("Other"), e.user("FarAlike")
	e.locate(me, 13.7563, 100.5018)
	for _, u := range []string{alike, other} {
		e.locate(u, 13.7570, 100.5025)
	}
	e.locate(farAlike, 13.8463, 100.5018) // about 10 km away
	tags := func(u, tag string, activeDaysAgo int) {
		e.exec(`UPDATE profiles SET tags = ARRAY[$2], last_active = NOW() - make_interval(days => $3) WHERE user_id = $1::uuid`, u, tag, activeDaysAgo)
	}
	tags(liked, "jazz", 0)
	tags(alike, "jazz", 5)
	tags(other, "golf", 0) // more recently active, so first without affinity
	tags(farAlike, "jazz", 0)

	order := func() []string {
		t.Helper()
		c, b := e.call("GET", "/users/nearby?radius_km=25&limit=50", nil, me)
		if c != 200 {
			t.Fatalf("nearby: %d %s", c, b)
		}
		var r struct {
			Results []struct {
				Ref string `json:"ref"`
			} `json:"results"`
		}
		if err := json.Unmarshal(b, &r); err != nil {
			t.Fatal(err)
		}
		mine := map[string]string{e.refOf(alike): "alike", e.refOf(other): "other", e.refOf(farAlike): "far"}
		var got []string
		for _, p := range r.Results {
			if n := mine[p.Ref]; n != "" {
				got = append(got, n)
			}
		}
		return got
	}
	if got := order(); len(got) != 3 || got[0] != "other" {
		t.Fatalf("before any like, recent activity decides: %v", got)
	}
	e.exec(`INSERT INTO swipes (actor_id, target_id, action) VALUES ($1::uuid,$2::uuid,'like')`, me, liked)
	if got := order(); len(got) != 3 || got[0] != "alike" || got[1] != "other" || got[2] != "far" {
		t.Fatalf("after liking a jazz fan: %v", got)
	}
}
