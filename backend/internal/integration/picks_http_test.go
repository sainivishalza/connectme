package integration

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

type pickCard map[string]any

type pickRow struct {
	ID    string   `json:"id"`
	State string   `json:"state"`
	Card  pickCard `json:"card"`
}

type pickBody struct {
	Day    string    `json:"day"`
	NextAt string    `json:"next_at"`
	Hint   string    `json:"hint"`
	Picks  []pickRow `json:"picks"`
}

func (w *pickWorld) get(uid string) (pickBody, string) {
	w.t.Helper()
	c, b := w.e.call("GET", "/picks/today", nil, uid)
	if c != 200 {
		w.t.Fatalf("GET /picks/today: %d %s", c, b)
	}
	var out pickBody
	decodeInto(w.t, b, &out)
	return out, string(b)
}

func (w *pickWorld) rowFor(target string) (pickRow, bool) {
	w.t.Helper()
	d, _ := w.get(w.viewer)
	ref := w.e.refOf(target)
	for _, p := range d.Picks {
		if p.Card["ref"] == ref || p.Card["ref"] == "pick:"+p.ID {
			var owner string
			_ = w.e.db.QueryRow(context.Background(), `SELECT target_id::text FROM daily_picks WHERE id=$1`, p.ID).Scan(&owner)
			if owner == target {
				return p, true
			}
		}
	}
	return pickRow{}, false
}

func (w *pickWorld) swipeVia(uid, pickID, action string) (int, []byte) {
	w.t.Helper()
	return w.e.call("POST", "/picks/"+pickID+"/swipe", map[string]any{"action": action}, uid)
}

func TestPicksNeedALoginAndTheSwitch(t *testing.T) {
	w := newPickWorld(t)
	for _, c := range []struct{ method, path string }{{"GET", "/picks/today"}, {"POST", "/picks/00000000-0000-0000-0000-000000000000/swipe"}} {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(c.method, c.path, strings.NewReader(`{"action":"like"}`))
		w.e.h.ServeHTTP(rec, req)
		if rec.Code != http.StatusUnauthorized {
			t.Errorf("%s %s without a login: %d, want 401", c.method, c.path, rec.Code)
		}
	}
	w.e.exec(`UPDATE feature_flags SET enabled=false WHERE key='daily_picks'`)
	t.Cleanup(func() { w.e.exec(`UPDATE feature_flags SET enabled=true WHERE key='daily_picks'`) })
	if c, _ := w.e.call("GET", "/picks/today", nil, w.viewer); c != http.StatusNotFound {
		t.Errorf("with the switch off GET /picks/today: %d, want 404", c)
	}
	if c, _ := w.swipeVia(w.viewer, "00000000-0000-0000-0000-000000000000", "like"); c != http.StatusNotFound {
		t.Errorf("with the switch off the swipe route: %d, want 404", c)
	}
}

// The acceptance test for the anonymity rule: an anonymous pick is named only by
// its own id, and nothing in the response can be matched to the member's card
// elsewhere in the app.
func TestAnonymousPicksCarryNoRealReferenceOrDetail(t *testing.T) {
	w := newPickWorld(t)
	open, incog, hotel := w.cand("Open"), w.cand("Incog"), w.cand("Hotel")
	own := map[string]string{}
	for id, name := range map[string]string{open: "Olive Open", incog: "Ines Incognito", hotel: "Hana Hotel"} {
		w.e.exec(`UPDATE profiles SET display_name=$2, bio=$3, intro=$4, mood='moody' WHERE user_id=$1`, id, name, "bio of "+name, "intro of "+name)
		own[id] = name
	}
	w.e.exec(`UPDATE profiles SET mode='incognito' WHERE user_id=$1`, incog)
	h := w.hotel()
	w.e.exec(`UPDATE profiles SET mode='hotel' WHERE user_id=$1`, hotel)
	w.checkIn(hotel, h)
	w.checkIn(w.viewer, h)
	w.place(w.viewer, 10, 20)
	w.place(incog, 10.1, 20)

	d, raw := w.get(w.viewer)
	if len(d.Picks) != 3 {
		t.Fatalf("expected 3 picks, got %d: %s", len(d.Picks), raw)
	}
	if d.Day == "" || d.NextAt == "" {
		t.Errorf("a day and the time of the next picks are required: %+v", d)
	}
	for _, p := range d.Picks {
		var target string
		if err := w.e.db.QueryRow(context.Background(), `SELECT target_id::text FROM daily_picks WHERE id=$1`, p.ID).Scan(&target); err != nil {
			t.Fatal(err)
		}
		switch target {
		case open:
			if p.Card["ref"] != w.e.refOf(open) || p.Card["display_name"] != own[open] || p.Card["anonymous"] == true {
				t.Errorf("an Open member is shown in full: %+v", p.Card)
			}
		default:
			if p.Card["ref"] != "pick:"+p.ID || p.Card["anonymous"] != true {
				t.Errorf("an anonymous pick must be named by its own id: %+v", p.Card)
			}
			for _, field := range []string{"display_name", "bio", "intro", "mood", "photos", "age", "distance", "hotel_name", "quiz_match", "vip", "id_verified", "details", "prompts"} {
				if v, ok := p.Card[field]; ok {
					t.Errorf("an anonymous pick carries %q: %v", field, v)
				}
			}
			tags, _ := p.Card["tags"].([]any)
			if len(tags) != 2 {
				t.Errorf("an anonymous pick shows only the two shared interests, got %v", tags)
			}
			for _, leak := range []string{target, w.e.refOf(target), own[target]} {
				if strings.Contains(raw, leak) {
					t.Errorf("the response contains %q, which identifies an anonymous member", leak)
				}
			}
		}
	}
	// None of the members' own (unshared) interests is in the response.
	var ownTags []string
	for _, id := range []string{incog, hotel} {
		var tags []string
		if err := w.e.db.QueryRow(context.Background(), `SELECT tags FROM profiles WHERE user_id=$1`, id).Scan(&tags); err != nil {
			t.Fatal(err)
		}
		ownTags = append(ownTags, tags[2])
	}
	for _, tg := range ownTags {
		if strings.Contains(raw, tg) {
			t.Errorf("the response contains an interest the viewer does not share: %q", tg)
		}
	}
}

func TestAMemberWithNoGoalGetsAHintAndAnEmptyList(t *testing.T) {
	w := newPickWorld(t)
	w.cand("A")
	w.e.exec(`DELETE FROM profile_details WHERE user_id=$1`, w.viewer)
	c, b := w.e.call("GET", "/picks/today", nil, w.viewer)
	if c != 200 || !strings.Contains(string(b), `"hint":"no_goal"`) || !strings.Contains(string(b), `"picks":[]`) {
		t.Errorf("no goal: %d %s", c, b)
	}
}

func TestAPickBelongsToItsViewerAlone(t *testing.T) {
	w := newPickWorld(t)
	a := w.cand("A")
	w.cand("B")
	mine, ok := w.rowFor(a)
	if !ok {
		t.Fatal("setup: no pick for the first candidate")
	}
	stranger := w.e.user("Stranger")
	other := w.e.user("Other")
	for _, uid := range []string{stranger, other} {
		if c, b := w.swipeVia(uid, mine.ID, "like"); c != 404 {
			t.Errorf("someone else's pick id: %d %s, want 404", c, b)
		}
	}
	for _, id := range []string{"not-a-uuid", "00000000-0000-0000-0000-000000000000", "pick:" + mine.ID} {
		if c, _ := w.swipeVia(w.viewer, id, "like"); c != 404 {
			t.Errorf("pick id %q: %d, want 404", id, c)
		}
	}
	if n := w.e.count(`SELECT COUNT(*) FROM swipes WHERE actor_id = ANY($1::uuid[])`, []string{stranger, other, w.viewer}); n != 0 {
		t.Errorf("a refused swipe left %d rows", n)
	}
	d, raw := w.get(stranger)
	if len(d.Picks) != 0 || strings.Contains(raw, mine.ID) {
		t.Errorf("a stranger's own picks must not include the viewer's: %s", raw)
	}
}

func TestSwipingThroughAPick(t *testing.T) {
	w := newPickWorld(t)
	liked, passed := w.cand("Liked"), w.cand("Passed")
	likesBack := w.cand("LikesBack")
	w.swipe(likesBack, w.viewer, "like")
	for _, id := range []string{liked, passed, likesBack} {
		if _, ok := w.rowFor(id); !ok {
			t.Fatalf("setup: no pick for %s", id)
		}
	}
	rowOf := func(id string) pickRow { r, _ := w.rowFor(id); return r }

	if c, b := w.swipeVia(w.viewer, rowOf(liked).ID, "like"); c != 200 || strings.Contains(string(b), `"matched":true`) {
		t.Errorf("like: %d %s", c, b)
	}
	if n := w.e.count(`SELECT COUNT(*) FROM swipes WHERE actor_id=$1 AND target_id=$2 AND action='like'`, w.viewer, liked); n != 1 {
		t.Errorf("the like was not recorded through the existing swipe rules")
	}
	if c, b := w.swipeVia(w.viewer, rowOf(liked).ID, "like"); c != 200 {
		t.Errorf("repeating the same swipe: %d %s", c, b)
	}
	if c, _ := w.swipeVia(w.viewer, rowOf(liked).ID, "pass"); c != 409 {
		t.Errorf("a different swipe on the same person: %d, want 409", c)
	}
	if c, b := w.swipeVia(w.viewer, rowOf(passed).ID, "pass"); c != 200 {
		t.Errorf("pass: %d %s", c, b)
	}
	c, b := w.swipeVia(w.viewer, rowOf(likesBack).ID, "like")
	var res struct {
		Matched bool   `json:"matched"`
		MatchID string `json:"match_id"`
	}
	decodeInto(t, b, &res)
	if c != 200 || !res.Matched || res.MatchID == "" {
		t.Errorf("a like from someone who already liked back must match: %d %s", c, b)
	}
	if c, _ := w.swipeVia(w.viewer, rowOf(liked).ID, "superlike"); c != 422 {
		t.Errorf("super likes are not available from picks: %d, want 422", c)
	}
	if c, _ := w.e.call("POST", "/picks/"+rowOf(liked).ID+"/swipe", map[string]any{"action": "like", "target_ref": "x"}, w.viewer); c != 400 {
		t.Errorf("unknown fields must be refused: %d, want 400", c)
	}
	want := map[string]string{liked: "liked", passed: "passed", likesBack: "matched"}
	for id, state := range want {
		if got := rowOf(id).State; got != state {
			t.Errorf("state after swiping: %q, want %q", got, state)
		}
	}
}

func TestAPickStopsWorkingWhenItsMemberCannotBeShownAnymore(t *testing.T) {
	for name, do := range map[string]func(w *pickWorld, id string){
		"Invisible": func(w *pickWorld, id string) { w.e.exec(`UPDATE profiles SET invisible=true WHERE user_id=$1`, id) },
		"blocked the viewer": func(w *pickWorld, id string) {
			w.e.exec(`INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1,$2)`, id, w.viewer)
		},
		"banned": func(w *pickWorld, id string) { w.e.exec(`UPDATE users SET is_banned=true WHERE id=$1`, id) },
	} {
		t.Run(name, func(t *testing.T) {
			w := newPickWorld(t)
			a := w.cand("A")
			p, ok := w.rowFor(a)
			if !ok {
				t.Fatal("setup: no pick")
			}
			do(w, a)
			if c, b := w.swipeVia(w.viewer, p.ID, "like"); c != 404 {
				t.Errorf("a pick of a member who is %s: %d %s, want 404", name, c, b)
			}
			if n := w.e.count(`SELECT COUNT(*) FROM swipes WHERE actor_id=$1`, w.viewer); n != 0 {
				t.Errorf("a swipe was recorded")
			}
		})
	}
}

func TestYesterdaysPickCannotBeSwipedButCanStillBeReportedAndBlocked(t *testing.T) {
	w := newPickWorld(t)
	a := w.cand("A")
	w.e.exec(`INSERT INTO daily_pick_runs (viewer_id, pick_day) VALUES ($1, CURRENT_DATE - 3)`, w.viewer)
	var old string
	if err := w.e.db.QueryRow(context.Background(),
		`INSERT INTO daily_picks (viewer_id, pick_day, position, target_id) VALUES ($1, CURRENT_DATE - 3, 1, $2) RETURNING id::text`, w.viewer, a).Scan(&old); err != nil {
		t.Fatal(err)
	}
	if c, _ := w.swipeVia(w.viewer, old, "like"); c != 404 {
		t.Errorf("an old pick can be swiped: %d", c)
	}
	if c, b := w.e.call("POST", "/moderation/reports", map[string]any{"ref": "pick:" + old, "reason": "spam"}, w.viewer); c >= 300 {
		t.Errorf("reporting by pick alias: %d %s", c, b)
	}
	if n := w.e.count(`SELECT COUNT(*) FROM reports WHERE reporter_id=$1 AND reported_id=$2`, w.viewer, a); n != 1 {
		t.Errorf("the report was not filed against the right member")
	}
	if c, b := w.e.call("POST", "/moderation/blocks", map[string]any{"ref": "pick:" + old}, w.viewer); c >= 300 {
		t.Errorf("blocking by pick alias: %d %s", c, b)
	}
	if n := w.e.count(`SELECT COUNT(*) FROM blocks WHERE blocker_id=$1 AND blocked_id=$2`, w.viewer, a); n != 1 {
		t.Errorf("the block was not recorded against the right member")
	}
	stranger := w.e.user("Stranger")
	if c, _ := w.e.call("POST", "/moderation/reports", map[string]any{"ref": "pick:" + old, "reason": "spam"}, stranger); c != 404 {
		t.Errorf("someone else's pick alias in a report: %d, want 404", c)
	}
	if c, _ := w.e.call("POST", "/moderation/blocks", map[string]any{"ref": "pick:" + old}, stranger); c != 404 {
		t.Errorf("someone else's pick alias in a block: %d, want 404", c)
	}
	if n := w.e.count(`SELECT COUNT(*) FROM blocks WHERE blocker_id=$1`, stranger); n != 0 {
		t.Errorf("a stranger blocked someone through another member's alias")
	}
}

