package users

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

type visitorsView struct {
	Enabled bool `json:"enabled"`
	Results []struct {
		PublicProfile
		Visited string `json:"visited"`
	} `json:"results"`
}

func (e *env) setVisits(uid string, show bool) {
	e.t.Helper()
	if code, b, _ := e.do("PUT", "/users/me/visits", map[string]bool{"show": show}, uid); code != 200 {
		e.t.Fatalf("setVisits(%v): %d %s", show, code, b)
	}
}

func (e *env) openProfile(viewer, owner string) {
	e.t.Helper()
	if code, b, _ := e.do("GET", "/users/"+e.refOf(owner), nil, viewer); code != 200 {
		e.t.Fatalf("open profile: %d %s", code, b)
	}
}

func (e *env) visitors(uid string) visitorsView {
	e.t.Helper()
	code, body, _ := e.do("GET", "/users/me/visitors", nil, uid)
	if code != 200 {
		e.t.Fatalf("visitors: %d %s", code, body)
	}
	var v visitorsView
	if err := json.Unmarshal(body, &v); err != nil {
		e.t.Fatal(err)
	}
	return v
}

func (e *env) names(v visitorsView) []string {
	var out []string
	for _, r := range v.Results {
		out = append(out, r.DisplayName)
	}
	return out
}

func (e *env) storedVisitsBy(viewer string) int {
	e.t.Helper()
	var n int
	if err := e.db.QueryRow(context.Background(), `SELECT COUNT(*) FROM profile_visits WHERE viewer_id=$1`, viewer).Scan(&n); err != nil {
		e.t.Fatal(err)
	}
	return n
}

func TestAVisitIsKeptOnlyWhenBothPeopleChoseToShowVisits(t *testing.T) {
	for _, c := range []struct {
		name                  string
		viewerShows, ownerShows bool
		want                  int
	}{
		{"both opted in", true, true, 1},
		{"the viewer did not", false, true, 0},
		{"the owner did not", true, false, 0},
		{"neither did", false, false, 0},
	} {
		t.Run(c.name, func(t *testing.T) {
			e, viewer, owner := presenceWorld(t)
			e.setVisits(viewer, c.viewerShows)
			e.setVisits(owner, c.ownerShows)
			e.openProfile(viewer, owner)
			if c.want == 0 && e.storedVisitsBy(viewer) != 0 {
				t.Fatal("a visit nobody would be allowed to see must not be stored at all")
			}
			// The owner opts in afterwards, to look at what was kept.
			e.setVisits(owner, true)
			if got := len(e.visitors(owner).Results); got != c.want {
				t.Fatalf("want %d visitor(s), got %d", c.want, got)
			}
		})
	}
}

func TestTheVisitorsListSaysWhoAndHowRecentlyInThreeSteps(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.setVisits(viewer, true)
	e.setVisits(owner, true)
	e.openProfile(viewer, owner)
	v := e.visitors(owner)
	if !v.Enabled || len(v.Results) != 1 || v.Results[0].DisplayName != "Viewer" || v.Results[0].Visited != "today" {
		t.Fatalf("want Viewer, today: %+v", v)
	}
	for _, c := range []struct{ ago, want string }{{"3 days", "week"}, {"10 days", "earlier"}} {
		if _, err := e.db.Exec(context.Background(), `UPDATE profile_visits SET last_visit_at = NOW() - $2::interval WHERE viewer_id=$1`, viewer, c.ago); err != nil {
			t.Fatal(err)
		}
		if got := e.visitors(owner).Results[0].Visited; got != c.want {
			t.Errorf("%s ago: %q, want %q", c.ago, got, c.want)
		}
	}
	if _, err := e.db.Exec(context.Background(), `UPDATE profile_visits SET last_visit_at = NOW() - INTERVAL '15 days' WHERE viewer_id=$1`, viewer); err != nil {
		t.Fatal(err)
	}
	if n := len(e.visitors(owner).Results); n != 0 {
		t.Fatalf("a visit older than the 14 days kept must not be listed even before the cleanup runs: %d", n)
	}
}

func TestOwnersWhoDidNotChooseToShowVisitsGetAnEmptyListAndAReason(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.setVisits(viewer, true)
	e.setVisits(owner, true)
	e.openProfile(viewer, owner)
	e.setVisits(owner, false)
	if v := e.visitors(owner); v.Enabled || len(v.Results) != 0 {
		t.Fatalf("hiding yours hides theirs: %+v", v)
	}
}

func TestNobodyIsRecordedWhoIsAnonymousNorWhenViewingSomeoneAnonymous(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.setVisits(viewer, true)
	e.setVisits(owner, true)
	set := func(uid, sql string) {
		if _, err := e.db.Exec(context.Background(), sql, uid); err != nil {
			t.Fatal(err)
		}
	}
	reset := func() {
		set(viewer, `UPDATE profiles SET mode='open', invisible=false WHERE user_id=$1`)
		set(owner, `UPDATE profiles SET mode='open', invisible=false WHERE user_id=$1`)
		set(viewer, `DELETE FROM profile_visits WHERE viewer_id=$1`)
	}
	for name, change := range map[string]func(){
		"a viewer in Incognito":  func() { set(viewer, `UPDATE profiles SET mode='incognito' WHERE user_id=$1`) },
		"a viewer in Hotel mode": func() { set(viewer, `UPDATE profiles SET mode='hotel' WHERE user_id=$1`) },
		"an Invisible viewer":    func() { set(viewer, `UPDATE profiles SET invisible=true WHERE user_id=$1`) },
		"an Incognito owner":     func() { set(owner, `UPDATE profiles SET mode='incognito' WHERE user_id=$1`) },
	} {
		reset()
		change()
		e.do("GET", "/users/"+e.refOf(owner), nil, viewer)
		if n := e.storedVisitsBy(viewer); n != 0 {
			t.Errorf("%s: nothing may be recorded, found %d", name, n)
		}
	}
	reset()
	e.openProfile(viewer, owner)
	if e.storedVisitsBy(viewer) != 1 {
		t.Fatal("control: two Open members, both opted in, is recorded")
	}
}

func TestOpeningYourOwnProfileIsNotAVisit(t *testing.T) {
	e, viewer, _ := presenceWorld(t)
	e.setVisits(viewer, true)
	e.do("GET", "/users/"+e.refOf(viewer), nil, viewer)
	if n := e.storedVisitsBy(viewer); n != 0 {
		t.Fatalf("a member cannot visit themself: %d", n)
	}
}

func TestTurningVisitsOffDeletesWhatWasRecordedAboutYou(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.setVisits(viewer, true)
	e.setVisits(owner, true)
	e.openProfile(viewer, owner)
	if len(e.visitors(owner).Results) != 1 {
		t.Fatal("control: the visit is listed")
	}
	e.setVisits(viewer, false)
	if n := e.storedVisitsBy(viewer); n != 0 {
		t.Fatalf("turning it off must delete the visits recorded about you: %d left", n)
	}
	if got := len(e.visitors(owner).Results); got != 0 {
		t.Fatalf("and they disappear from the list: %d", got)
	}
}

func TestAVisitorWhoLaterGoesAnonymousOrIsBlockedDropsOffTheList(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.setVisits(viewer, true)
	e.setVisits(owner, true)
	e.openProfile(viewer, owner)
	if _, err := e.db.Exec(context.Background(), `UPDATE profiles SET mode='incognito' WHERE user_id=$1`, viewer); err != nil {
		t.Fatal(err)
	}
	if got := e.visitors(owner); len(got.Results) != 0 {
		t.Fatalf("a visitor who went Incognito must not be listed, they would be unmasked: %v", e.names(got))
	}
	if _, err := e.db.Exec(context.Background(), `UPDATE profiles SET mode='open' WHERE user_id=$1`, viewer); err != nil {
		t.Fatal(err)
	}
	if len(e.visitors(owner).Results) != 1 {
		t.Fatal("control: back in Open mode they are listed again")
	}
	if _, err := e.db.Exec(context.Background(), `INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1,$2)`, owner, viewer); err != nil {
		t.Fatal(err)
	}
	if got := e.visitors(owner); len(got.Results) != 0 {
		t.Fatalf("a blocked visitor must not be listed: %v", e.names(got))
	}
}

func TestVisitsSettingAndListAreExplicitAndAuthenticated(t *testing.T) {
	e := setup(t, allowAll{})
	u := e.user(true, "Solo", "b")
	var me struct {
		ShowVisits bool `json:"show_visits"`
	}
	_, body, _ := e.do("GET", "/users/me", nil, u)
	_ = json.Unmarshal(body, &me)
	if me.ShowVisits {
		t.Fatalf("the default is not to show: %s", body)
	}
	for name, b := range map[string]string{
		"missing show":  `{}`,
		"unknown field": `{"show":true,"role":"admin"}`,
		"not a boolean": `{"show":"yes"}`,
	} {
		if code, _, _ := e.do("PUT", "/users/me/visits", []byte(b), u); code != 400 && code != 422 {
			t.Errorf("%s: want 400 or 422, got %d", name, code)
		}
	}
	for _, c := range []struct{ method, path, body string }{
		{"PUT", "/users/me/visits", `{"show":true}`},
		{"GET", "/users/me/visitors", ""},
	} {
		req := httptest.NewRequest(c.method, c.path, strings.NewReader(c.body))
		req.Header.Set("Content-Type", "application/json")
		rec := httptest.NewRecorder()
		e.root.ServeHTTP(rec, req)
		if rec.Code != http.StatusUnauthorized {
			t.Errorf("%s %s without a token: want 401, got %d", c.method, c.path, rec.Code)
		}
	}
}
