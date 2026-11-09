package users

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// joinedOf is what the viewer's nearby list says about when the named member
// joined ("" for nothing), and whether the member is listed.
func (e *env) joinedOf(viewer, name string) (joined string, listed bool, raw string) {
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
			return p.Joined, true, string(body)
		}
	}
	return "", false, string(body)
}

func (e *env) joinedAt(uid, ts string) {
	e.t.Helper()
	if _, err := e.db.Exec(context.Background(), `UPDATE users SET created_at = $2::timestamptz WHERE id = $1`, uid, ts); err != nil {
		e.t.Fatal(err)
	}
}

func TestACardSaysWhichMonthThePersonJoined(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.joinedAt(owner, "2025-03-17 15:04:05+00")
	got, listed, raw := e.joinedOf(viewer, "Owner")
	if !listed || got != "2025-03" {
		t.Fatalf("want the month only, got %q (listed=%v) %s", got, listed, raw)
	}
	if strings.Contains(raw, "17") && strings.Contains(raw, "2025-03-17") {
		t.Fatalf("the day must never be sent: %s", raw)
	}
}

func TestAMemberWhoHidesTheirJoinDateIsNotShownWithOne(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	if code, b, _ := e.do("PUT", "/users/me/joined", map[string]bool{"show": false}, owner); code != 200 {
		t.Fatalf("hide: %d %s", code, b)
	}
	if got, listed, _ := e.joinedOf(viewer, "Owner"); !listed || got != "" {
		t.Fatalf("a hidden join date must not be sent: %q", got)
	}
	if code, _, _ := e.do("PUT", "/users/me/joined", map[string]bool{"show": true}, owner); code != 200 {
		t.Fatal("show again")
	}
	if got, _, _ := e.joinedOf(viewer, "Owner"); got == "" {
		t.Fatal("shown again")
	}
}

func TestHidingYourOwnJoinDateDoesNotHideOthers(t *testing.T) {
	// Unlike "last active", this is only about what others see of you.
	e, viewer, owner := presenceWorld(t)
	_ = owner
	if code, _, _ := e.do("PUT", "/users/me/joined", map[string]bool{"show": false}, viewer); code != 200 {
		t.Fatal("hide")
	}
	if got, listed, _ := e.joinedOf(viewer, "Owner"); !listed || got == "" {
		t.Fatalf("your own choice must not change what you see of others: %q", got)
	}
}

func TestAnAnonymousCardNeverSaysWhenTheyJoined(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	if _, err := e.db.Exec(context.Background(), `UPDATE profiles SET mode='incognito' WHERE user_id=$1`, owner); err != nil {
		t.Fatal(err)
	}
	got, listed, raw := e.joinedOf(viewer, "")
	if !listed {
		t.Fatalf("the incognito member should be listed as an anonymous card: %s", raw)
	}
	if got != "" || strings.Contains(raw, `"joined"`) {
		t.Fatalf("an anonymous card must not say when the person joined: %s", raw)
	}
}

func TestOtherWaysOfOpeningAProfileSayWhenTheyJoinedToo(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.joinedAt(owner, "2024-08-02 10:00:00+00")
	code, body, _ := e.do("GET", "/users/"+e.refOf(owner), nil, viewer)
	var p PublicProfile
	if code != 200 || json.Unmarshal(body, &p) != nil || p.Joined != "2024-08" {
		t.Errorf("an opened profile: %d joined=%q %s", code, p.Joined, body)
	}
	cards, err := e.svc.Cards(context.Background(), viewer, []string{owner}, "")
	if err != nil || cards[owner].Joined != "2024-08" {
		t.Errorf("a card in a list: %v %q", err, cards[owner].Joined)
	}
}

func TestJoinDateSettingIsExplicitAndAuthenticated(t *testing.T) {
	e := setup(t, allowAll{})
	u := e.user(true, "Solo", "b")
	var me struct {
		ShowJoined bool `json:"show_joined"`
	}
	_, body, _ := e.do("GET", "/users/me", nil, u)
	_ = json.Unmarshal(body, &me)
	if !me.ShowJoined {
		t.Fatalf("the default is to show: %s", body)
	}
	for name, b := range map[string]string{
		"missing show":  `{}`,
		"unknown field": `{"show":false,"role":"admin"}`,
		"not a boolean": `{"show":"no"}`,
	} {
		if code, _, _ := e.do("PUT", "/users/me/joined", []byte(b), u); code != 400 && code != 422 {
			t.Errorf("%s: want 400 or 422, got %d", name, code)
		}
	}
	req := httptest.NewRequest("PUT", "/users/me/joined", strings.NewReader(`{"show":false}`))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	e.root.ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("no token: want 401, got %d", rec.Code)
	}
}
