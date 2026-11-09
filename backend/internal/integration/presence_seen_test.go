package integration

import (
	"context"
	"encoding/json"
	"testing"
	"time"
)

func (e *env) lastSeenAgo(uid string) (time.Duration, bool) {
	e.t.Helper()
	var at *time.Time
	if err := e.db.QueryRow(context.Background(), `SELECT last_seen_at FROM profiles WHERE user_id=$1`, uid).Scan(&at); err != nil {
		e.t.Fatal(err)
	}
	if at == nil {
		return 0, false
	}
	return time.Since(*at), true
}

// Using the app is what makes a member "active today". It is written at most
// once every five minutes, so it costs one cheap lookup per request and the
// database is not written on every tap.
func TestUsingTheAppRecordsActivityAtMostOnceEveryFiveMinutes(t *testing.T) {
	e := setup(t)
	u := e.user("Walker")
	if _, ok := e.lastSeenAgo(u); ok {
		t.Fatal("a new member has not been seen yet")
	}
	if c, b := e.call("GET", "/users/me", nil, u); c != 200 {
		t.Fatalf("me: %d %s", c, b)
	}
	if ago, ok := e.lastSeenAgo(u); !ok || ago > time.Minute {
		t.Fatalf("a request by a signed-in member records activity: %v %v", ago, ok)
	}

	e.exec(`UPDATE profiles SET last_seen_at = NOW() - INTERVAL '1 hour' WHERE user_id=$1`, u)
	e.call("GET", "/users/me", nil, u)
	if ago, _ := e.lastSeenAgo(u); ago < 59*time.Minute {
		t.Fatalf("a second request inside five minutes must not write again: %v", ago)
	}

	if err := e.rdb.Client.Del(context.Background(), "seen:"+u).Err(); err != nil {
		t.Fatal(err)
	}
	e.call("GET", "/users/me", nil, u)
	if ago, _ := e.lastSeenAgo(u); ago > time.Minute {
		t.Fatalf("after the five minutes it records again: %v", ago)
	}
}

func TestARequestWithoutASignInRecordsNothing(t *testing.T) {
	e := setup(t)
	u := e.user("Ghost")
	if c, _ := e.raw("GET", "/users/me", nil, ""); c != 401 {
		t.Fatalf("no token: want 401, got %d", c)
	}
	if _, ok := e.lastSeenAgo(u); ok {
		t.Fatal("nothing may be recorded for someone who did not sign in")
	}
}

// The data export lists what the app holds about the member, and when they were
// last active is one of those things.
func TestTheDataExportIncludesWhenAndWhetherActivityIsShown(t *testing.T) {
	e := setup(t)
	u := e.user("Exporter")
	e.call("GET", "/users/me", nil, u) // records activity
	e.call("PUT", "/users/me/presence", map[string]bool{"show": false}, u)
	c, body := e.call("GET", "/privacy/export", nil, u)
	if c != 200 {
		t.Fatalf("export: %d %s", c, body)
	}
	var ex struct {
		Profile map[string]any `json:"profile"`
	}
	if err := json.Unmarshal(body, &ex); err != nil {
		t.Fatal(err)
	}
	if shown, ok := ex.Profile["show_last_seen"].(bool); !ok || shown {
		t.Errorf("the export must say the member chose not to show it: %v", ex.Profile["show_last_seen"])
	}
	if s, _ := ex.Profile["last_seen_at"].(string); s == "" {
		t.Errorf("the export must hold when the member was last active: %v", ex.Profile["last_seen_at"])
	}
}

// A token that was signed out everywhere is refused, and must not make the
// member look active: activity is only recorded for requests that were accepted.
func TestARevokedSessionDoesNotCountAsActivity(t *testing.T) {
	e := setup(t)
	uid, email := e.userWithPassword("Revoked2")
	_, old := e.loginPair(t, email, erasePW)
	time.Sleep(1100 * time.Millisecond) // tokens are dated to the second
	if c, _ := e.call("POST", "/auth/logout-all", nil, uid); c != 204 {
		t.Fatal("logout-all")
	}
	e.exec(`UPDATE profiles SET last_seen_at = NULL WHERE user_id=$1`, uid)
	if err := e.rdb.Client.Del(context.Background(), "seen:"+uid).Err(); err != nil {
		t.Fatal(err)
	}
	if c := e.getMe(old.AccessToken); c != 401 {
		t.Fatalf("the old token must be refused: %d", c)
	}
	if _, ok := e.lastSeenAgo(uid); ok {
		t.Fatal("a refused request must not record activity")
	}
}

func TestTheDataExportIncludesTheJoinDateChoice(t *testing.T) {
	e := setup(t)
	u := e.user("Exporter2")
	if c, b := e.call("PUT", "/users/me/joined", map[string]bool{"show": false}, u); c != 200 {
		t.Fatalf("hide: %d %s", c, b)
	}
	c, body := e.call("GET", "/privacy/export", nil, u)
	if c != 200 {
		t.Fatalf("export: %d %s", c, body)
	}
	var ex struct {
		Profile map[string]any `json:"profile"`
	}
	if err := json.Unmarshal(body, &ex); err != nil {
		t.Fatal(err)
	}
	if shown, ok := ex.Profile["show_joined"].(bool); !ok || shown {
		t.Errorf("the export must say the member chose not to show their join date: %v", ex.Profile["show_joined"])
	}
}

func TestTheDataExportListsTheVisitsYouMadeAndYourChoice(t *testing.T) {
	e := setup(t)
	viewer, owner := e.user("Looker"), e.user("Looked")
	for _, u := range []string{viewer, owner} {
		if c, b := e.call("PUT", "/users/me/visits", map[string]bool{"show": true}, u); c != 200 {
			t.Fatalf("opt in: %d %s", c, b)
		}
	}
	if c, b := e.call("GET", "/users/"+e.refOf(owner), nil, viewer); c != 200 {
		t.Fatalf("open: %d %s", c, b)
	}
	c, body := e.call("GET", "/privacy/export", nil, viewer)
	if c != 200 {
		t.Fatalf("export: %d %s", c, body)
	}
	var ex struct {
		Profile map[string]any   `json:"profile"`
		Visits  []map[string]any `json:"profile_visits_made"`
	}
	if err := json.Unmarshal(body, &ex); err != nil {
		t.Fatal(err)
	}
	if shown, ok := ex.Profile["show_visits"].(bool); !ok || !shown {
		t.Errorf("the export must say the member chose to show visits: %v", ex.Profile["show_visits"])
	}
	if len(ex.Visits) != 1 || ex.Visits[0]["ref"] != e.refOf(owner) || ex.Visits[0]["at"] == nil {
		t.Errorf("the export must list the visit the member made: %v", ex.Visits)
	}
}
