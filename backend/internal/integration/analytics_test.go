package integration

import (
	"context"
	"testing"
)

func (e *env) analyticsCount(uid string) int {
	e.t.Helper()
	return e.count(`SELECT COUNT(*) FROM analytics_events WHERE user_id=$1::uuid`, uid)
}

func TestAnalyticsIsOffUntilTheSwitchIsTurnedOn(t *testing.T) {
	e := setup(t)
	e.restoreSwitches()
	t.Cleanup(e.restoreSwitches)
	if _, err := e.db.Exec(context.Background(), `DELETE FROM feature_flags WHERE key='analytics'`); err != nil {
		t.Fatal(err)
	}
	u := e.user("Shopper")
	if c, _ := e.call("POST", "/analytics/events", map[string]string{"name": "paywall_viewed", "source": "plan_screen"}, u); c != 404 {
		t.Fatalf("with the switch off nothing is collected: want 404, got %d", c)
	}
	if e.analyticsCount(u) != 0 {
		t.Fatal("an event was stored while analytics was off")
	}
}

func TestAnalyticsKeepsOnlyAllowedValues(t *testing.T) {
	e := setup(t)
	e.restoreSwitches()
	t.Cleanup(e.restoreSwitches)
	admin := e.newUser("admin", true, "Admin")
	if c := e.switchAs(admin, "admin", "analytics", map[string]any{"enabled": true}); c != 204 {
		t.Fatalf("turning analytics on: %d", c)
	}
	u := e.user("Buyer")

	// A real step is stored, against the member.
	if c, _ := e.call("POST", "/analytics/events", map[string]string{"name": "plan_selected", "source": "plan_screen", "item": "gold"}, u); c != 204 {
		t.Fatalf("a valid event: %d", c)
	}
	if e.count(`SELECT COUNT(*) FROM analytics_events WHERE user_id=$1::uuid AND name='plan_selected' AND source='plan_screen' AND item='gold'`, u) != 1 {
		t.Fatal("the event was not stored")
	}

	// Anything outside the lists is refused and stores nothing.
	before := e.analyticsCount(u)
	for name, body := range map[string]any{
		"unknown event":  map[string]string{"name": "message_sent"},
		"unknown source": map[string]string{"name": "paywall_viewed", "source": "chat"},
		"free text":      map[string]string{"name": "plan_selected", "item": "I am lonely tonight"},
		"an email":       map[string]string{"name": "plan_selected", "item": "a@b.com"},
		"an extra field": map[string]any{"name": "paywall_viewed", "message": "hello"},
		"a location":     map[string]any{"name": "paywall_viewed", "lat": 1.5, "lng": 2.5},
		"not an object":  []string{"paywall_viewed"},
	} {
		if c, _ := e.call("POST", "/analytics/events", body, u); c != 422 && c != 400 {
			t.Errorf("%s: want a refusal, got %d", name, c)
		}
	}
	if e.analyticsCount(u) != before {
		t.Fatalf("a refused event was stored: %d -> %d", before, e.analyticsCount(u))
	}

	// Signed-out callers cannot report.
	if c, _ := e.call("POST", "/analytics/events", map[string]string{"name": "paywall_viewed"}, ""); c != 401 {
		t.Fatalf("signed out: want 401, got %d", c)
	}

	// Erasing the account keeps the count but drops the link to the person.
	if _, err := e.db.Exec(context.Background(), `DELETE FROM users WHERE id=$1::uuid`, u); err != nil {
		t.Fatal(err)
	}
	if e.analyticsCount(u) != 0 {
		t.Fatal("events are still linked to an erased member")
	}
	if e.count(`SELECT COUNT(*) FROM analytics_events WHERE user_id IS NULL AND name='plan_selected' AND item='gold'`) < 1 {
		t.Fatal("the anonymous event should remain")
	}
}
