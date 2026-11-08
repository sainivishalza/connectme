package integration

import (
	"context"
	"encoding/json"
	"testing"

	"connectme/internal/server"
)

func (e *env) featureFlags(uid string) map[string]bool {
	e.t.Helper()
	c, b := e.call("GET", "/features", nil, uid)
	if c != 200 {
		e.t.Fatalf("/features: %d %s", c, b)
	}
	var out map[string]bool
	if err := json.Unmarshal(b, &out); err != nil {
		e.t.Fatal(err)
	}
	return out
}

// switchAs flips a feature as the given role and returns the status code.
func (e *env) switchAs(uid, role, key string, body any) int {
	e.t.Helper()
	c, _ := e.callAs("PUT", "/features/admin/"+key, body, uid, role)
	return c
}

// restoreSwitches puts the switches back to the harness state when a test is
// done, because they are shared database state.
func (e *env) restoreSwitches() {
	e.t.Cleanup(func() {
		ctx := context.Background()
		_, _ = e.db.Exec(ctx, `DELETE FROM feature_flags WHERE key NOT IN ('video','investors','analytics','daily_picks')`)
		_, _ = e.db.Exec(ctx, `INSERT INTO feature_flags (key, enabled) VALUES ('video', true), ('investors', true), ('analytics', true), ('daily_picks', true)
			ON CONFLICT (key) DO UPDATE SET enabled = true`)
	})
}

// An admin flips a feature in the panel: the app sees it at once, the routes
// vanish, the change is audited, and flipping it back restores everything.
// Short videos are the risky example (they need a confirmation to switch on).
func TestAdminTogglesFeatures(t *testing.T) {
	e := setup(t)
	e.restoreSwitches()
	admin, member := e.newUser("admin", true, "Admin"), e.user("Member")

	f := e.featureFlags(member)
	if !f["video"] || !f["social"] {
		t.Fatalf("starting state: %v", f)
	}
	// Live streams and audio rooms are removed from launch (decision 268): they
	// have no switch, and no route on a default server.
	for _, k := range []string{"live", "audio"} {
		if _, has := f[k]; has {
			t.Errorf("%q must not be a switch any more: %v", k, f)
		}
	}
	for _, p := range []string{"/live/rooms", "/audio/rooms"} {
		if c, _ := e.call("GET", p, nil, member); c != 404 {
			t.Errorf("GET %s on a default server: want 404, got %d", p, c)
		}
	}
	if c, _ := e.call("GET", "/videos/feed", nil, member); c == 404 {
		t.Fatalf("videos while on: %d", c)
	}

	if c := e.switchAs(admin, "admin", "video", map[string]any{"enabled": false}); c != 204 {
		t.Fatalf("switch video off: %d", c)
	}
	if f := e.featureFlags(member); f["video"] || !f["social"] {
		t.Errorf("after switching video off: %v", f)
	}
	for _, p := range []struct{ m, path string }{
		{"GET", "/videos/feed"}, {"GET", "/videos/mine"},
	} {
		if c, _ := e.call(p.m, p.path, map[string]string{}, member); c != 404 {
			t.Errorf("%s %s while off: want 404, got %d", p.m, p.path, c)
		}
	}
	if c, _ := e.call("GET", "/calls/incoming", nil, member); c == 404 {
		t.Errorf("calls disappeared with videos switched off")
	}

	var n int
	if err := e.db.QueryRow(context.Background(), `SELECT COUNT(*) FROM staff_audit_log
		WHERE actor_id=$1 AND action='feature_toggle' AND detail->>'feature'='video' AND detail->>'enabled'='false'`, admin).Scan(&n); err != nil || n != 1 {
		t.Errorf("audit entries for the change: %d (%v)", n, err)
	}

	// Videos are risky: switching them on again needs an explicit confirmation.
	if c := e.switchAs(admin, "admin", "video", map[string]any{"enabled": true}); c != 409 {
		t.Errorf("switch on without confirm: want 409, got %d", c)
	}
	if f := e.featureFlags(member); f["video"] {
		t.Errorf("unconfirmed switch took effect: %v", f)
	}
	if c := e.switchAs(admin, "admin", "video", map[string]any{"enabled": true, "confirm": true}); c != 204 {
		t.Fatalf("switch video on: %d", c)
	}
	if c, _ := e.call("GET", "/videos/feed", nil, member); c == 404 {
		t.Errorf("videos after switching back on: %d", c)
	}

	// A safe feature switches both ways without a prompt.
	if c := e.switchAs(admin, "admin", "forums", map[string]any{"enabled": false}); c != 204 {
		t.Fatalf("switch forums off: %d", c)
	}
	if c, _ := e.call("GET", "/forums/boards", nil, member); c != 404 {
		t.Errorf("forums while off: %d", c)
	}
	if c := e.switchAs(admin, "admin", "forums", map[string]any{"enabled": true}); c != 204 {
		t.Fatalf("switch forums on: %d", c)
	}
	if c, _ := e.call("GET", "/forums/boards", nil, member); c == 404 {
		t.Errorf("forums after switching on: %d", c)
	}
}

// Only an admin can see or change the switches.
func TestOnlyAdminsChangeFeatures(t *testing.T) {
	e := setup(t)
	e.restoreSwitches()
	member, mod, admin := e.user("Member"), e.newUser("moderator", true, "Mod"), e.newUser("admin", true, "Admin")
	for _, who := range []struct{ id, role string }{{member, "user"}, {mod, "moderator"}} {
		if c := e.switchAs(who.id, who.role, "video", map[string]any{"enabled": false}); c != 403 {
			t.Errorf("%s switching a feature: want 403, got %d", who.role, c)
		}
		if c, _ := e.callAs("GET", "/features/admin", nil, who.id, who.role); c != 403 {
			t.Errorf("%s listing switches: want 403, got %d", who.role, c)
		}
	}
	if f := e.featureFlags(member); !f["video"] {
		t.Errorf("a refused request changed something: %v", f)
	}
	if rr := e.fire("PUT", "/features/admin/video", []byte(`{"enabled":false}`), "", nil); rr.Code != 401 {
		t.Errorf("no token: %d", rr.Code)
	}
	if rr := e.fire("GET", "/features", nil, "", nil); rr.Code != 401 {
		t.Errorf("/features without a token: %d", rr.Code)
	}

	// Strict request body, unknown features, nothing core to switch off.
	if c := e.switchAs(admin, "admin", "video", map[string]any{}); c != 400 {
		t.Errorf("missing enabled: %d", c)
	}
	if c := e.switchAs(admin, "admin", "video", map[string]any{"enabled": false, "role": "admin"}); c != 400 {
		t.Errorf("unknown field: %d", c)
	}
	// "live" and "audio" are not switches any more (decision 268).
	for _, k := range []string{"auth", "chat", "matching", "safety", "payments", "nope", "live", "audio"} {
		if c := e.switchAs(admin, "admin", k, map[string]any{"enabled": false}); c != 404 {
			t.Errorf("switching %q: want 404, got %d", k, c)
		}
	}
	c, b := e.callAs("GET", "/features/admin", nil, admin, "admin")
	if c != 200 {
		t.Fatalf("admin list: %d %s", c, b)
	}
	var out struct {
		Features []struct {
			Key   string `json:"key"`
			Title string `json:"title"`
		} `json:"features"`
	}
	if err := json.Unmarshal(b, &out); err != nil || len(out.Features) < 10 {
		t.Fatalf("admin list body: %v %s", err, b)
	}
	for _, f := range out.Features {
		if f.Title == "" {
			t.Errorf("feature %q has no title", f.Key)
		}
	}
}

// With no switches stored, the defaults apply: videos are off, the rest of the
// app is on. A feature this server cannot run stays off even if a switch says
// on, and cannot be switched on.
func TestFeatureDefaultsAndAvailability(t *testing.T) {
	e := setup(t)
	e.restoreSwitches()
	member, admin := e.user("Member"), e.newUser("admin", true, "Admin")
	ctx := context.Background()
	if _, err := e.db.Exec(ctx, `DELETE FROM feature_flags`); err != nil {
		t.Fatal(err)
	}
	f := e.featureFlags(member)
	if f["video"] {
		t.Errorf("videos must default to off: %v", f)
	}
	for _, k := range []string{"social", "forums", "games", "random", "groups", "calls", "levels", "quiz"} {
		if !f[k] {
			t.Errorf("%q must default to on: %v", k, f)
		}
	}

	// A server without LiveKit cannot run calls, and without video support it
	// cannot run videos.
	cfg := e.deps.Cfg
	cfg.LiveKitURL = ""
	cfg.EnableVideo = false
	e.deps.Cfg = cfg
	e.h = server.New(e.deps).Handler
	if c := e.switchAs(admin, "admin", "video", map[string]any{"enabled": true, "confirm": true}); c != 409 {
		t.Errorf("switching on what the server cannot run: want 409, got %d", c)
	}
	if _, err := e.db.Exec(ctx, `INSERT INTO feature_flags (key, enabled) VALUES ('video', true), ('calls', true)
		ON CONFLICT (key) DO UPDATE SET enabled = true`); err != nil {
		t.Fatal(err)
	}
	if f := e.featureFlags(member); f["video"] || f["calls"] {
		t.Errorf("an unavailable feature reported on: %v", f)
	}
}
