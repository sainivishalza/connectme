package users

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"connectme/internal/testenv"
)

// exploreWorld puts a made-up city somewhere unused, a member living in it, and
// a viewer far away who has not been there.
func exploreWorld(t *testing.T) (e *env, viewer, local string, lat, lng float64) {
	e = setup(t, allowAll{})
	lat, lng = testenv.RandomBase()
	e.svc.SetCities([]City{{Key: "testville", Name: "Testville", Lat: lat, Lng: lng}})
	viewer = e.user(true, "Explorer", "b")
	local = e.user(true, "Local", "b")
	e.locate(local, lat+0.004, lng+0.004)
	e.locate(viewer, lat+9, lng) // far from the city
	return e, viewer, local, lat, lng
}

func (e *env) nearbyNames(viewer, query string) (names []string, code int, raw string) {
	e.t.Helper()
	code, body, _ := e.do("GET", "/users/nearby?radius_km=25"+query, nil, viewer)
	var res struct {
		Results []PublicProfile `json:"results"`
	}
	_ = json.Unmarshal(body, &res)
	for _, p := range res.Results {
		n := p.DisplayName
		if p.Anonymous {
			n = "(anonymous)"
		}
		names = append(names, n)
	}
	return names, code, string(body)
}

func (e *env) storedLocation(uid string) (lat, lng float64) {
	e.t.Helper()
	if err := e.db.QueryRow(context.Background(), `SELECT ST_Y(location::geometry), ST_X(location::geometry) FROM profiles WHERE user_id=$1`, uid).Scan(&lat, &lng); err != nil {
		e.t.Fatal(err)
	}
	return lat, lng
}

func TestExploringACityShowsThePeopleThereAndChangesNothingAboutYou(t *testing.T) {
	e, viewer, _, _, _ := exploreWorld(t)
	beforeLat, beforeLng := e.storedLocation(viewer)

	if names, _, raw := e.nearbyNames(viewer, ""); len(names) != 0 {
		t.Fatalf("control: from where you really are, nobody is near: %s", raw)
	}
	names, code, raw := e.nearbyNames(viewer, "&city=testville")
	if code != 200 || len(names) != 1 || names[0] != "Local" {
		t.Fatalf("exploring the city shows who lives there: %d %s", code, raw)
	}
	if lat, lng := e.storedLocation(viewer); lat != beforeLat || lng != beforeLng {
		t.Fatalf("exploring must never change where you are: %v,%v became %v,%v", beforeLat, beforeLng, lat, lng)
	}
}

func TestNobodyInTheCitySeesSomeoneWhoIsOnlyExploringIt(t *testing.T) {
	e, viewer, local, _, _ := exploreWorld(t)
	e.nearbyNames(viewer, "&city=testville")
	if names, _, raw := e.nearbyNames(local, ""); len(names) != 0 {
		t.Fatalf("an explorer does not appear in the city they browse: %s", raw)
	}
}

func TestAMemberWithNoLocationCanStillExploreACity(t *testing.T) {
	e, _, _, _, _ := exploreWorld(t)
	nowhere := e.user(true, "Nowhere", "b")
	if _, code, _ := e.nearbyNames(nowhere, ""); code == 200 {
		t.Fatal("control: plain Nearby still needs a location")
	}
	names, code, raw := e.nearbyNames(nowhere, "&city=testville")
	if code != 200 || len(names) != 1 {
		t.Fatalf("exploring needs no location of your own: %d %s", code, raw)
	}
}

func TestAnUnknownCityIsRefusedAndTheListNeverCarriesCoordinates(t *testing.T) {
	e, viewer, _, _, _ := exploreWorld(t)
	for _, c := range []string{"atlantis", "TESTVILLE", "testville%27%3B--", "13.7,100.5"} {
		if _, code, _ := e.nearbyNames(viewer, "&city="+c); code != 422 && code != 400 {
			t.Errorf("city=%q: want 400 or 422, got %d", c, code)
		}
	}
	code, body, _ := e.do("GET", "/users/cities", nil, viewer)
	if code != 200 || !strings.Contains(string(body), `"key":"testville"`) || !strings.Contains(string(body), `"name":"Testville"`) {
		t.Fatalf("the list names the cities: %d %s", code, body)
	}
	for _, leak := range []string{"lat", "lng", "coord"} {
		if strings.Contains(string(body), leak) {
			t.Errorf("the list must carry names only, not %q: %s", leak, body)
		}
	}
	req := httptest.NewRequest("GET", "/users/cities", strings.NewReader(""))
	rec := httptest.NewRecorder()
	e.root.ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("no token: want 401, got %d", rec.Code)
	}
}

func TestExploringKeepsEveryRuleOfNearby(t *testing.T) {
	e, viewer, local, lat, lng := exploreWorld(t)
	ctx := context.Background()
	hidden := e.user(true, "Invisible one", "b")
	e.locate(hidden, lat+0.003, lng+0.003)
	veiled := e.user(true, "Veiled one", "b")
	e.locate(veiled, lat+0.002, lng+0.002)
	hotel := e.user(true, "Hotel one", "b")
	e.locate(hotel, lat+0.001, lng+0.001)
	blocked := e.user(true, "Blocked one", "b")
	e.locate(blocked, lat+0.005, lng+0.005)
	exec := func(sql string, args ...any) {
		if _, err := e.db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	exec(`UPDATE profiles SET invisible=true WHERE user_id=$1`, hidden)
	exec(`UPDATE profiles SET mode='incognito' WHERE user_id=$1`, veiled)
	exec(`UPDATE profiles SET mode='hotel' WHERE user_id=$1`, hotel)
	exec(`INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1,$2)`, viewer, blocked)
	_ = local

	names, code, raw := e.nearbyNames(viewer, "&city=testville")
	if code != 200 {
		t.Fatalf("%d %s", code, raw)
	}
	got := map[string]int{}
	for _, n := range names {
		got[n]++
	}
	if got["Local"] != 1 || got["(anonymous)"] != 1 || len(names) != 2 {
		t.Fatalf("want Local, plus one anonymous card for the Incognito member, and nobody invisible, in a hotel or blocked: %v (%s)", names, raw)
	}
	if strings.Contains(raw, "Veiled one") {
		t.Fatalf("an Incognito member is still anonymous when explored: %s", raw)
	}
}

// Someone boosted ranks first wherever they are in range, so Nearby checks for
// boosted people around the point being searched before it settles for the
// nearest ring. Exploring a city must check around the city, not around where
// the explorer really is.
func TestAMemberBoostedInTheCityRanksFirstWhenExploringIt(t *testing.T) {
	e, viewer, _, lat, lng := exploreWorld(t)
	second := e.user(true, "Second local", "b")
	e.locate(second, lat+0.003, lng+0.001)
	boosted := e.user(true, "Boosted far out", "b")
	e.locate(boosted, lat+0.14, lng) // about 15 km from the centre
	if _, err := e.db.Exec(context.Background(), `UPDATE profiles SET boosted_until = NOW() + INTERVAL '30 minutes' WHERE user_id=$1`, boosted); err != nil {
		t.Fatal(err)
	}
	names, code, raw := e.nearbyNames(viewer, "&city=testville&limit=2")
	if code != 200 || len(names) != 2 || names[0] != "Boosted far out" {
		t.Fatalf("the boosted member should come first, then the nearest: %v (%d %s)", names, code, raw)
	}
}
