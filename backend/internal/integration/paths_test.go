package integration

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"
)

// Crossed paths: two members who both switched it on, who were near each other in
// the same two-hour window while the app was open, see each other for 48 hours.
// It is built to say as little as possible: no map, no place, no exact time and no
// count, and it records nothing for anyone who did not choose it.

type pathCard struct {
	Ref         string `json:"ref"`
	DisplayName string `json:"display_name"`
	Anonymous   bool   `json:"anonymous"`
	When        string `json:"when"`
}

func (e *env) pathsOn(uid string, on bool) {
	e.t.Helper()
	if c, b := e.call("PUT", "/paths/me", map[string]bool{"enabled": on}, uid); c != 200 {
		e.t.Fatalf("paths on=%v: %d %s", on, c, b)
	}
}

// crossings is what the member's Crossed paths list shows: whether it is on, the names, and the raw body.
func (e *env) crossings(uid string) (enabled bool, cards []pathCard, raw string) {
	e.t.Helper()
	c, b := e.call("GET", "/paths", nil, uid)
	if c != 200 {
		e.t.Fatalf("crossings: %d %s", c, b)
	}
	var res struct {
		Enabled bool       `json:"enabled"`
		Results []pathCard `json:"results"`
	}
	if err := json.Unmarshal(b, &res); err != nil {
		e.t.Fatal(err)
	}
	return res.Enabled, res.Results, string(b)
}

func (e *env) names(cards []pathCard) []string {
	out := []string{}
	for _, c := range cards {
		out = append(out, c.DisplayName)
	}
	return out
}

func (e *env) pathPoints(uid string) int {
	return e.count(`SELECT COUNT(*) FROM path_points WHERE user_id=$1::uuid`, uid)
}

// alignWindows puts everyone's stored points in the same two-hour window, so a test
// cannot straddle the moment a window ends.
func (e *env) alignWindows(uids ...string) {
	e.t.Helper()
	e.exec(`UPDATE path_points SET window_start = date_bin('2 hours', NOW(), TIMESTAMPTZ '2000-01-01') WHERE user_id = ANY($1::uuid[])`, uids)
}

// pathsWorld is two members who opted in and were near each other, and one who was far away.
func pathsWorld(t *testing.T) (e *env, a, b, far string, lat, lng float64) {
	e = setup(t)
	lat, lng = randomBase()
	a, b, far = e.user("Anna"), e.user("Ben"), e.user("Faraway")
	for _, u := range []string{a, b, far} {
		e.pathsOn(u, true)
	}
	e.locate(a, lat, lng)
	e.locate(b, lat+0.003, lng+0.003)
	e.locate(far, lat+0.6, lng+0.6)
	e.alignWindows(a, b, far)
	return
}

func TestTwoMembersWhoWereNearEachOtherAtTheSameTimeSeeEachOther(t *testing.T) {
	e, a, b, far, _, _ := pathsWorld(t)
	for _, c := range []struct{ viewer, want string }{{a, "Ben"}, {b, "Anna"}} {
		on, cards, raw := e.crossings(c.viewer)
		if !on || len(cards) != 1 || cards[0].DisplayName != c.want || cards[0].When == "" || cards[0].Anonymous {
			t.Fatalf("%s should see only %s, with a coarse time: %s", c.viewer, c.want, raw)
		}
	}
	if _, cards, raw := e.crossings(far); len(cards) != 0 {
		t.Fatalf("someone far away crossed nobody's path: %s", raw)
	}
}

func TestACrossingSaysNothingExactAboutWhereOrWhen(t *testing.T) {
	e, a, _, _, lat, _ := pathsWorld(t)
	_, cards, raw := e.crossings(a)
	if len(cards) != 1 {
		t.Fatalf("control: one crossing: %s", raw)
	}
	switch cards[0].When {
	case "hours", "day", "days":
	default:
		t.Errorf("the time is one of three steps, never a clock time: %q", cards[0].When)
	}
	for _, leak := range []string{"cell", "lat", "lng", "latitude", "longitude", "window", "count", "times", "T00:", "Z\""} {
		if strings.Contains(raw, leak) {
			t.Errorf("the list must carry no place, window or count; it contains %q: %s", leak, raw)
		}
	}
	if strings.Contains(raw, strings.TrimSuffix(strings.TrimSuffix(jsonNumber(lat), "0"), "0")) && len(jsonNumber(lat)) > 4 {
		t.Errorf("a coordinate must never appear: %s", raw)
	}
}

func jsonNumber(f float64) string { b, _ := json.Marshal(f); return string(b) }

func TestNothingIsRecordedOrShownForAMemberWhoDidNotChooseIt(t *testing.T) {
	e := setup(t)
	lat, lng := randomBase()
	on, off := e.user("Opted in"), e.user("Not opted in")
	e.pathsOn(on, true)
	e.locate(on, lat, lng)
	e.locate(off, lat+0.002, lng+0.002)
	e.alignWindows(on, off)

	if n := e.pathPoints(off); n != 0 {
		t.Fatalf("a member who did not opt in must have no points stored: %d", n)
	}
	if _, cards, raw := e.crossings(on); len(cards) != 0 {
		t.Fatalf("a member who did not opt in is not shown: %s", raw)
	}
	enabled, cards, raw := e.crossings(off)
	if enabled || len(cards) != 0 {
		t.Fatalf("it works both ways: someone who is not opted in sees nothing: %s", raw)
	}
}

func TestOnlyTheSameTimeWindowAndNearbyCellsCount(t *testing.T) {
	e, a, b, _, _, _ := pathsWorld(t)
	if _, cards, _ := e.crossings(a); len(cards) != 1 {
		t.Fatal("control: they crossed")
	}
	e.exec(`UPDATE path_points SET window_start = window_start - INTERVAL '4 hours' WHERE user_id=$1::uuid`, b)
	if _, cards, raw := e.crossings(a); len(cards) != 0 {
		t.Fatalf("different two-hour windows do not cross: %s", raw)
	}
}

func TestOnlyAnOpenMemberIsRecordedAndShown(t *testing.T) {
	e := setup(t)
	lat, lng := randomBase()
	open, veiled, hotel, invisible := e.user("Open"), e.user("Veiled"), e.user("Hotel"), e.user("Invisible")
	for _, u := range []string{open, veiled, hotel, invisible} {
		e.pathsOn(u, true)
	}
	e.exec(`UPDATE profiles SET mode='incognito' WHERE user_id=$1::uuid`, veiled)
	e.exec(`UPDATE profiles SET mode='hotel' WHERE user_id=$1::uuid`, hotel)
	e.exec(`UPDATE profiles SET invisible=true WHERE user_id=$1::uuid`, invisible)
	for i, u := range []string{open, veiled, hotel, invisible} {
		e.locate(u, lat+float64(i)*0.001, lng)
	}
	for _, u := range []string{veiled, hotel, invisible} {
		if n := e.pathPoints(u); n != 0 {
			t.Errorf("an anonymous member must not be recorded: %s has %d points", u, n)
		}
	}
	if _, cards, raw := e.crossings(open); len(cards) != 0 {
		t.Fatalf("nobody anonymous may appear: %s", raw)
	}
}

func TestAMemberWhoGoesAnonymousAfterwardsStopsAppearingAtOnce(t *testing.T) {
	e, a, b, _, _, _ := pathsWorld(t)
	if _, cards, _ := e.crossings(a); len(cards) != 1 {
		t.Fatal("control: they crossed")
	}
	e.exec(`UPDATE profiles SET mode='incognito' WHERE user_id=$1::uuid`, b)
	if _, cards, raw := e.crossings(a); len(cards) != 0 {
		t.Fatalf("someone who is Incognito now must not be listed: %s", raw)
	}
}

func TestBlocksAndEarlierSwipesAreRespected(t *testing.T) {
	e, a, b, _, _, _ := pathsWorld(t)
	e.exec(`INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1::uuid,$2::uuid)`, a, b)
	if _, cards, raw := e.crossings(a); len(cards) != 0 {
		t.Fatalf("a blocked member is not shown to the blocker: %s", raw)
	}
	if _, cards, raw := e.crossings(b); len(cards) != 0 {
		t.Fatalf("and the blocker is not shown to the blocked member: %s", raw)
	}
	e.exec(`DELETE FROM blocks`)
	e.exec(`INSERT INTO swipes (actor_id, target_id, action) VALUES ($1::uuid,$2::uuid,'pass')`, a, b)
	if _, cards, raw := e.crossings(a); len(cards) != 0 {
		t.Fatalf("someone already passed is not shown again: %s", raw)
	}
}

func TestTurningItOffDeletesEverythingStoredAboutYou(t *testing.T) {
	e, a, _, _, _, _ := pathsWorld(t)
	if e.pathPoints(a) == 0 {
		t.Fatal("control: a point was stored")
	}
	e.pathsOn(a, false)
	if n := e.pathPoints(a); n != 0 {
		t.Fatalf("turning it off deletes the points: %d left", n)
	}
	if n := e.count(`SELECT COUNT(*) FROM path_optins WHERE user_id=$1::uuid`, a); n != 0 {
		t.Fatalf("and the choice itself: %d", n)
	}
	if on, cards, _ := e.crossings(a); on || len(cards) != 0 {
		t.Fatal("and the list is empty")
	}
}

func TestNothingIsRecordedWhileTheFeatureIsSwitchedOff(t *testing.T) {
	e := setup(t)
	lat, lng := randomBase()
	u := e.user("Flagged")
	e.pathsOn(u, true)
	e.exec(`UPDATE feature_flags SET enabled=false WHERE key='paths'`)
	defer e.exec(`UPDATE feature_flags SET enabled=true WHERE key='paths'`)
	e.locate(u, lat, lng)
	if n := e.pathPoints(u); n != 0 {
		t.Fatalf("with the admin switch off nothing may be stored: %d", n)
	}
	if c, _ := e.call("GET", "/paths", nil, u); c != 404 {
		t.Fatalf("with the switch off the route does not exist: %d", c)
	}
}

func TestSendingALocationNeverFailsBecauseOfThisFeature(t *testing.T) {
	e := setup(t)
	lat, lng := randomBase()
	u := e.user("Plain")
	e.locate(u, lat, lng) // has not opted in: still 204
	e.locate(u, lat, lng)
}

func TestTheChoiceIsExplicitAuthenticatedAndNeverPartlyApplied(t *testing.T) {
	e := setup(t)
	u := e.user("Choice")
	for name, body := range map[string]string{
		"missing":       `{}`,
		"unknown field": `{"enabled":true,"role":"admin"}`,
		"not a boolean": `{"enabled":"yes"}`,
	} {
		if c, _ := e.raw("PUT", "/paths/me", []byte(body), u); c != 400 && c != 422 {
			t.Errorf("%s: want 400 or 422, got %d", name, c)
		}
	}
	if c, _ := e.raw("PUT", "/paths/me", []byte(`{"enabled":true}`), ""); c != 401 {
		t.Errorf("no sign-in: want 401, got %d", c)
	}
	if c, _ := e.raw("GET", "/paths", nil, ""); c != 401 {
		t.Errorf("no sign-in: want 401, got %d", c)
	}
	var s struct {
		Enabled bool `json:"enabled"`
	}
	c, b := e.call("GET", "/paths/me", nil, u)
	_ = json.Unmarshal(b, &s)
	if c != 200 || s.Enabled {
		t.Fatalf("off by default, and refused requests changed nothing: %d %s", c, b)
	}
}

func TestEachPersonAppearsOnceHoweverOftenTheyWereNear(t *testing.T) {
	e := setup(t)
	lat, lng := randomBase()
	k := int(lat / 0.01)
	a, b := e.user("Once A"), e.user("Once B")
	e.pathsOn(a, true)
	e.pathsOn(b, true)
	e.locate(a, cellMiddle(k), lng)
	e.locate(b, cellMiddle(k), lng)   // the same cell as A
	e.locate(b, cellMiddle(k+1), lng) // and the next one, in the same window
	e.alignWindows(a, b)
	if n := e.pathPoints(b); n != 2 {
		t.Fatalf("control: B has two points near A: %d", n)
	}
	if _, cards, raw := e.crossings(a); len(cards) != 1 {
		t.Fatalf("one entry per person, never a count of crossings: %s", raw)
	}
}

func TestTheDataExportListsTheChoiceAndTheAreasStoredAboutYou(t *testing.T) {
	e, a, _, _, lat, lng := pathsWorld(t)
	c, body := e.call("GET", "/privacy/export", nil, a)
	if c != 200 {
		t.Fatalf("export: %d %s", c, body)
	}
	var ex struct {
		Paths struct {
			Enabled bool `json:"enabled"`
			Points  []struct {
				Window string  `json:"window"`
				Lat    float64 `json:"area_lat"`
				Lng    float64 `json:"area_lng"`
			} `json:"points"`
		} `json:"crossed_paths"`
	}
	if err := json.Unmarshal(body, &ex); err != nil {
		t.Fatal(err)
	}
	if !ex.Paths.Enabled || len(ex.Paths.Points) != 1 || ex.Paths.Points[0].Window == "" {
		t.Fatalf("the export lists the choice and the one stored point: %+v", ex.Paths)
	}
	p := ex.Paths.Points[0]
	if d := p.Lat - lat; d < -0.006 || d > 0.006 || p.Lng-lng < -0.006 || p.Lng-lng > 0.006 {
		t.Errorf("the area is the middle of the grid cell, about a kilometre wide: %v,%v for %v,%v", p.Lat, p.Lng, lat, lng)
	}
	if p.Lat == lat || p.Lng == lng {
		t.Error("the exact position must not be what the export holds")
	}
}

// cellMiddle is the latitude or longitude in the middle of grid cell k.
func cellMiddle(k int) float64 { return (float64(k) + 0.5) * 0.01 }

func TestNeighbouringCellsCountButCellsTwoApartDoNot(t *testing.T) {
	e := setup(t)
	lat, lng := randomBase()
	k := int(lat / 0.01)
	a, near, apart := e.user("Cell A"), e.user("Next door"), e.user("Two apart")
	for _, u := range []string{a, near, apart} {
		e.pathsOn(u, true)
	}
	e.locate(a, cellMiddle(k), lng)
	e.locate(near, cellMiddle(k+1), lng) // the next cell
	e.locate(apart, cellMiddle(k+2), lng)
	e.alignWindows(a, near, apart)
	_, cards, raw := e.crossings(a)
	got := e.names(cards)
	if len(got) != 1 || got[0] != "Next door" {
		t.Fatalf("the next cell crosses, two cells away does not: %s", raw)
	}
}

func TestOnlyTheLastFortyEightHoursCount(t *testing.T) {
	e, a, b, _, _, _ := pathsWorld(t)
	e.exec(`UPDATE path_points SET window_start = window_start - INTERVAL '3 days' WHERE user_id = ANY($1::uuid[])`, []string{a, b})
	if _, cards, raw := e.crossings(a); len(cards) != 0 {
		t.Fatalf("a crossing older than 48 hours is not shown even before the cleanup runs: %s", raw)
	}
}

func TestOnlyMembersWhoStillQualifyAreListed(t *testing.T) {
	e, a, b, _, _, _ := pathsWorld(t)
	for name, change := range map[string]string{
		"a member who is no longer opted in": `DELETE FROM path_optins WHERE user_id = '%s'`,
		"a banned member":                    `UPDATE users SET is_banned = true WHERE id = '%s'`,
		"an unverified member":               `UPDATE users SET is_verified = false WHERE id = '%s'`,
	} {
		e.exec(fmt.Sprintf(change, b))
		if _, cards, raw := e.crossings(a); len(cards) != 0 {
			t.Errorf("%s must not be listed (the point stays until it expires): %s", name, raw)
		}
		e.exec(`UPDATE users SET is_banned = false, is_verified = true WHERE id = $1::uuid`, b)
		e.exec(`INSERT INTO path_optins (user_id) VALUES ($1::uuid) ON CONFLICT DO NOTHING`, b)
	}
	if _, cards, _ := e.crossings(a); len(cards) != 1 {
		t.Fatal("control: restored, they are listed again")
	}
}

func TestSomeoneAlreadyMatchedWithIsNotShownAgain(t *testing.T) {
	e, a, b, _, _, _ := pathsWorld(t)
	e.exec(`INSERT INTO matches (user1_id, user2_id, status, mode) VALUES (LEAST($1::uuid,$2::uuid), GREATEST($1::uuid,$2::uuid), 'matched', 'open')`, a, b)
	if _, cards, raw := e.crossings(a); len(cards) != 0 {
		t.Fatalf("a match is already made: %s", raw)
	}
}

func TestTheMostRecentCrossingIsFirst(t *testing.T) {
	e := setup(t)
	lat, lng := randomBase()
	me, recent, older := e.user("Me"), e.user("Recent"), e.user("Older")
	for _, u := range []string{me, recent, older} {
		e.pathsOn(u, true)
	}
	// Me was near both in two different windows.
	e.locate(me, lat, lng)
	e.locate(recent, lat+0.001, lng)
	e.locate(older, lat+0.002, lng)
	e.exec(`UPDATE path_points SET window_start = date_bin('2 hours', NOW(), TIMESTAMPTZ '2000-01-01') WHERE user_id = ANY($1::uuid[])`, []string{recent})
	e.exec(`UPDATE path_points SET window_start = date_bin('2 hours', NOW(), TIMESTAMPTZ '2000-01-01') - INTERVAL '12 hours' WHERE user_id = ANY($1::uuid[])`, []string{older})
	// Give Me a point in each of those windows too.
	e.exec(`INSERT INTO path_points (user_id, cell_lat, cell_lng, window_start)
		SELECT $1::uuid, cell_lat, cell_lng, window_start FROM path_points WHERE user_id = ANY($2::uuid[]) ON CONFLICT DO NOTHING`, me, []string{recent, older})
	_, cards, raw := e.crossings(me)
	got := e.names(cards)
	if len(got) != 2 || got[0] != "Recent" || got[1] != "Older" {
		t.Fatalf("the most recent crossing first: %s", raw)
	}
	if cards[0].When != "hours" || cards[1].When != "day" {
		t.Errorf("and the older one says a longer time: %q then %q", cards[0].When, cards[1].When)
	}
}
