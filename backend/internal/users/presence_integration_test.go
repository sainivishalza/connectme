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

// seenAgo sets when a member was last active.
func (e *env) seenAgo(uid, interval string) {
	e.t.Helper()
	if _, err := e.db.Exec(context.Background(), `UPDATE profiles SET last_seen_at = NOW() - $2::interval WHERE user_id = $1`, uid, interval); err != nil {
		e.t.Fatal(err)
	}
}

// activeOf is what the viewer's nearby list says about how recently the named
// member was active ("" when it says nothing), and whether the member is listed.
func (e *env) activeOf(viewer, name string) (active string, listed bool, raw string) {
	e.t.Helper()
	code, body, _ := e.do("GET", "/users/nearby?radius_km=25", nil, viewer)
	if code != 200 {
		e.t.Fatalf("nearby: %d %s", code, body)
	}
	var res struct {
		Results []PublicProfile `json:"results"`
	}
	if err := json.Unmarshal(body, &res); err != nil {
		e.t.Fatal(err)
	}
	for _, p := range res.Results {
		if p.DisplayName == name || (p.Anonymous && name == "") {
			return p.Active, true, string(body)
		}
	}
	return "", false, string(body)
}

func presenceWorld(t *testing.T) (e *env, viewer, owner string) {
	e = setup(t, allowAll{})
	viewer = e.user(true, "Viewer", "b")
	owner = e.user(true, "Owner", "b")
	lat, lng := testenv.RandomBase()
	e.locate(viewer, lat, lng)
	e.locate(owner, lat+0.004, lng+0.004)
	return e, viewer, owner
}

func TestACardSaysHowRecentlyThePersonWasActiveInTwoSteps(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	for _, c := range []struct{ ago, want string }{{"2 hours", "today"}, {"3 days", "week"}, {"10 days", ""}} {
		e.seenAgo(owner, c.ago)
		got, listed, raw := e.activeOf(viewer, "Owner")
		if !listed || got != c.want {
			t.Errorf("seen %s ago: want %q, got %q (listed=%v) %s", c.ago, c.want, got, listed, raw)
		}
	}
	if _, err := e.db.Exec(context.Background(), `UPDATE profiles SET last_seen_at = NULL WHERE user_id=$1`, owner); err != nil {
		t.Fatal(err)
	}
	if got, listed, _ := e.activeOf(viewer, "Owner"); !listed || got != "" {
		t.Errorf("never seen must say nothing: %q", got)
	}
}

func TestAMemberWhoHidesItIsNotShownAsActive(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.seenAgo(owner, "1 hour")
	if code, b, _ := e.do("PUT", "/users/me/presence", map[string]bool{"show": false}, owner); code != 200 {
		t.Fatalf("hide: %d %s", code, b)
	}
	if got, listed, _ := e.activeOf(viewer, "Owner"); !listed || got != "" {
		t.Fatalf("a member who hid it must not be shown as active: %q", got)
	}
	if code, _, _ := e.do("PUT", "/users/me/presence", map[string]bool{"show": true}, owner); code != 200 {
		t.Fatal("show again")
	}
	if got, _, _ := e.activeOf(viewer, "Owner"); got != "today" {
		t.Fatalf("shown again: %q", got)
	}
}

func TestAViewerWhoHidesTheirOwnSeesNobodyElses(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.seenAgo(owner, "1 hour")
	if got, _, _ := e.activeOf(viewer, "Owner"); got != "today" {
		t.Fatalf("control: the viewer shares, so sees it: %q", got)
	}
	if code, _, _ := e.do("PUT", "/users/me/presence", map[string]bool{"show": false}, viewer); code != 200 {
		t.Fatal("hide")
	}
	if got, listed, _ := e.activeOf(viewer, "Owner"); !listed || got != "" {
		t.Fatalf("hiding your own hides everyone else's too: %q", got)
	}
}

func TestAnAnonymousCardNeverCarriesIt(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.seenAgo(owner, "1 hour")
	if _, err := e.db.Exec(context.Background(), `UPDATE profiles SET mode='incognito' WHERE user_id=$1`, owner); err != nil {
		t.Fatal(err)
	}
	got, listed, raw := e.activeOf(viewer, "")
	if !listed {
		t.Fatalf("the incognito member should be listed as an anonymous card: %s", raw)
	}
	if got != "" || strings.Contains(raw, `"active"`) {
		t.Fatalf("an anonymous card must say nothing about when the person was active: %s", raw)
	}
}

func TestPresenceSettingIsExplicitAndAuthenticated(t *testing.T) {
	e := setup(t, allowAll{})
	u := e.user(true, "Solo", "b")
	var me struct {
		ShowLastSeen bool `json:"show_last_seen"`
	}
	_, body, _ := e.do("GET", "/users/me", nil, u)
	_ = json.Unmarshal(body, &me)
	if !me.ShowLastSeen {
		t.Fatalf("the default is to show: %s", body)
	}
	for name, b := range map[string]string{
		"missing show":  `{}`,
		"unknown field": `{"show":false,"role":"admin"}`,
		"not a boolean": `{"show":"no"}`,
	} {
		if code, _, _ := e.do("PUT", "/users/me/presence", []byte(b), u); code != 400 && code != 422 {
			t.Errorf("%s: want 400 or 422, got %d", name, code)
		}
	}
	_, body, _ = e.do("GET", "/users/me", nil, u)
	_ = json.Unmarshal(body, &me)
	if !me.ShowLastSeen {
		t.Fatal("refused requests must change nothing")
	}
	req := httptest.NewRequest("PUT", "/users/me/presence", strings.NewReader(`{"show":false}`))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	e.root.ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("no token: want 401, got %d", rec.Code)
	}
}

func (e *env) refOf(uid string) string {
	e.t.Helper()
	var ref string
	if err := e.db.QueryRow(context.Background(), `SELECT public_ref::text FROM profiles WHERE user_id=$1`, uid).Scan(&ref); err != nil {
		e.t.Fatal(err)
	}
	return ref
}

// A profile opened on its own, and the cards in a match list, say the same
// thing as the nearby list; a member's own profile never says it about them.
func TestOtherWaysOfOpeningAProfileAgreeAndNobodyIsActiveToThemselves(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.seenAgo(owner, "1 hour")
	e.seenAgo(viewer, "1 hour")

	code, body, _ := e.do("GET", "/users/"+e.refOf(owner), nil, viewer)
	var p PublicProfile
	if code != 200 || json.Unmarshal(body, &p) != nil || p.Active != "today" {
		t.Errorf("an opened profile: %d active=%q %s", code, p.Active, body)
	}

	cards, err := e.svc.Cards(context.Background(), viewer, []string{owner, viewer}, "")
	if err != nil {
		t.Fatal(err)
	}
	if got := cards[owner].Active; got != "today" {
		t.Errorf("a card in a list: %q", got)
	}
	if got := cards[viewer].Active; got != "" {
		t.Errorf("your own card must not say you were active today: %q", got)
	}

	var own PublicProfile
	if code, body, _ := e.do("GET", "/users/"+e.refOf(viewer), nil, viewer); code == 200 {
		_ = json.Unmarshal(body, &own)
		if own.Active != "" {
			t.Errorf("your own profile opened by reference must not say it either: %q", own.Active)
		}
	}
}
