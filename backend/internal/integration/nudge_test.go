package integration

import (
	"context"
	"strings"
	"testing"
	"time"

	"connectme/internal/nudge"
	"connectme/internal/push"

	"go.mongodb.org/mongo-driver/v2/bson"
)

const (
	nudgeTokA = "nudge-device-token-aaaaaaaaaaaaaaaaa"
	nudgeTokB = "nudge-device-token-bbbbbbbbbbbbbbbbb"
)

// nudgeWorld is two matched members with a device each, a nudge service that sends
// through the real push pipeline, and a way to age the match.
type nudgeWorld struct {
	e       *env
	a, b, m string
	svc     *nudge.Service
	on      bool
}

func newNudgeWorld(t *testing.T, matchAge time.Duration) *nudgeWorld {
	t.Helper()
	e := needChat(t)
	a, b, m := e.matched()
	e.register(a, nudgeTokA, "android")
	e.register(b, nudgeTokB, "ios")
	w := &nudgeWorld{e: e, a: a, b: b, m: m, on: true}
	ps := push.NewService(e.db, e.rdb.Client, e.push)
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	ps.Start(ctx)
	w.svc = nudge.NewService(e.db, e.deps.Mongo.DB, ps, func(context.Context) bool { return w.on })
	e.exec(`UPDATE matches SET created_at = NOW() - make_interval(secs => $2) WHERE id=$1::uuid`, m, matchAge.Seconds())
	e.push.Taken() // forget the match notifications
	return w
}

func (w *nudgeWorld) run() int {
	w.e.t.Helper()
	n, err := w.svc.RunOnce(context.Background())
	if err != nil {
		w.e.t.Fatal(err)
	}
	return n
}

// sentOnly counts nudges for this world's match only: the database is shared with other tests.
func (w *nudgeWorld) nudged(want int) []push.Sent {
	w.e.t.Helper()
	var mine []push.Sent
	for _, s := range w.e.waitPush(want) {
		if s.Msg.Data["kind"] == "nudge" && s.Msg.Data["ref"] == w.m {
			mine = append(mine, s)
		}
	}
	return mine
}

func (w *nudgeWorld) said(at time.Duration) {
	w.e.t.Helper()
	_, err := w.e.deps.Mongo.DB.Collection("chat_messages").InsertOne(context.Background(), bson.M{
		"match_id": w.m, "sender_id": w.a, "type": "text", "ciphertext": "x", "burn_after_s": 0,
		"created_at": time.Now().Add(-at).UTC(),
	})
	if err != nil {
		w.e.t.Fatal(err)
	}
}

func TestASilentMatchGetsOneGenericReminderOnEachSideAndNeverAnother(t *testing.T) {
	w := newNudgeWorld(t, 30*time.Hour)
	if n := w.run(); n < 1 {
		t.Fatalf("a match with 30 hours of silence is nudged, reminders sent: %d", n)
	}
	got := w.nudged(2)
	if len(got) != 2 {
		t.Fatalf("both sides get one: %+v", got)
	}
	tokens := map[string]bool{got[0].Token: true, got[1].Token: true}
	if !tokens[nudgeTokA] || !tokens[nudgeTokB] {
		t.Errorf("each side's own device: %+v", got)
	}
	all := got[0].Msg.Title + got[0].Msg.Body
	for _, leak := range []string{"ChatA", "ChatB", w.e.refOf(w.a), w.e.refOf(w.b)} {
		if strings.Contains(all, leak) {
			t.Errorf("a reminder must not carry names: %q", all)
		}
	}
	if got[0].Msg.Body == "" || len(got[0].Msg.Body) > 40 {
		t.Errorf("a short generic line: %q", got[0].Msg.Body)
	}
	// One reminder per match, ever.
	w.run()
	w.e.clearPushDedupe()
	w.run()
	if extra := w.nudged(1); len(extra) != 0 {
		t.Errorf("a second reminder was sent: %+v", extra)
	}
}

func TestTheClockRunsFromTheLastMessageNotFromTheMatch(t *testing.T) {
	w := newNudgeWorld(t, 30*time.Hour)
	w.said(2 * time.Hour) // they talked two hours ago
	w.run()
	if got := w.nudged(1); len(got) != 0 {
		t.Fatalf("a conversation with a message two hours ago is not silent: %+v", got)
	}
	w2 := newNudgeWorld(t, 30*time.Hour)
	w2.said(26 * time.Hour) // the last message was a day ago
	w2.run()
	if got := w2.nudged(2); len(got) != 2 {
		t.Fatalf("a conversation silent for more than 24 hours is nudged: %+v", got)
	}
}

func TestNoReminderBeforeADayOrAfterAWeekOrForBlockedBannedOrWhenTheSwitchIsOff(t *testing.T) {
	cases := []struct {
		name  string
		age   time.Duration
		setup func(w *nudgeWorld)
	}{
		{"ten hours old", 10 * time.Hour, func(*nudgeWorld) {}},
		{"older than a week", 10 * 24 * time.Hour, func(*nudgeWorld) {}},
		{"one blocked the other", 30 * time.Hour, func(w *nudgeWorld) {
			w.e.exec(`INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1::uuid,$2::uuid)`, w.a, w.b)
		}},
		{"the other one blocked them", 30 * time.Hour, func(w *nudgeWorld) {
			w.e.exec(`INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1::uuid,$2::uuid)`, w.b, w.a)
		}},
		{"the first one is banned", 30 * time.Hour, func(w *nudgeWorld) { w.e.exec(`UPDATE users SET is_banned=true WHERE id=$1::uuid`, w.a) }},
		{"one is banned", 30 * time.Hour, func(w *nudgeWorld) { w.e.exec(`UPDATE users SET is_banned=true WHERE id=$1::uuid`, w.b) }},
		{"the switch is off", 30 * time.Hour, func(w *nudgeWorld) { w.on = false }},
	}
	for _, c := range cases {
		w := newNudgeWorld(t, c.age)
		c.setup(w)
		w.run()
		if got := w.nudged(1); len(got) != 0 {
			t.Errorf("%s: must not be nudged, got %+v", c.name, got)
		}
	}
}

func TestAReminderFollowsTheMatchesPushPreferenceAndQuietHours(t *testing.T) {
	w := newNudgeWorld(t, 30*time.Hour)
	// b turned match notifications off; a is not affected.
	w.e.call("PUT", "/push/prefs", map[string]bool{"messages": true, "matches": false, "calls": true, "bookings": true}, w.b)
	w.run()
	got := w.nudged(2)
	if len(got) != 1 || got[0].Token != nudgeTokA {
		t.Fatalf("only a, who kept match notifications on, is reminded: %+v", got)
	}
}
