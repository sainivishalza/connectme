package integration

import (
	"context"
	"fmt"
	"math/rand"
	"testing"
	"time"

	"connectme/internal/picks"
)

// pickWorld is one viewer who wants "friends" and likes three interests that no
// other test uses, so the members this test creates are the only possible picks.
type pickWorld struct {
	t      *testing.T
	e      *env
	svc    *picks.Service
	now    time.Time
	viewer string
	tags   []string
	n      int
}

func newPickWorld(t *testing.T) *pickWorld {
	t.Helper()
	e := setup(t)
	w := &pickWorld{t: t, e: e, now: time.Date(2026, 11, 7, 8, 0, 0, 0, time.UTC)}
	w.svc = picks.NewServiceAt(e.db, func() time.Time { return w.now })
	k := rand.Int63()
	w.tags = []string{fmt.Sprintf("pa%d", k), fmt.Sprintf("pb%d", k), fmt.Sprintf("pc%d", k)}
	w.viewer = e.user("Viewer")
	e.exec(`UPDATE profiles SET tags=$2 WHERE user_id=$1`, w.viewer, w.tags)
	w.setGoal(w.viewer, "friends")
	return w
}

func (w *pickWorld) setGoal(id, goal string) {
	w.t.Helper()
	w.e.exec(`INSERT INTO profile_details (user_id, goal) VALUES ($1,$2)
		ON CONFLICT (user_id) DO UPDATE SET goal = EXCLUDED.goal`, id, goal)
}

// cand creates a member who would be picked: same goal, two interests in
// common, verified, in Open mode, with no history with the viewer.
func (w *pickWorld) cand(name string) string {
	w.t.Helper()
	w.n++
	id := w.e.user(fmt.Sprintf("%s%d", name, w.n))
	w.e.exec(`UPDATE profiles SET tags=$2 WHERE user_id=$1`, id, []string{w.tags[0], w.tags[1], fmt.Sprintf("own%d", rand.Int63())})
	w.setGoal(id, "friends")
	return id
}

func (w *pickWorld) today() picks.Day {
	w.t.Helper()
	d, err := w.svc.Today(context.Background(), w.viewer)
	if err != nil {
		w.t.Fatal(err)
	}
	return d
}

func (w *pickWorld) pickedSet() map[string]bool {
	w.t.Helper()
	out := map[string]bool{}
	for _, p := range w.today().Picks {
		out[p.TargetID] = true
	}
	return out
}

func (w *pickWorld) at(to string) { w.t.Helper(); w.now = mustTime(w.t, to) }

func mustTime(t *testing.T, s string) time.Time {
	t.Helper()
	v, err := time.Parse(time.RFC3339, s)
	if err != nil {
		t.Fatal(err)
	}
	return v
}

// place puts a member at a point, in degrees; 0.4 of latitude is about 44 km.
func (w *pickWorld) place(id string, lat, lng float64) {
	w.t.Helper()
	w.e.exec(`UPDATE profiles SET location = ST_SetSRID(ST_MakePoint($2,$3),4326)::geography WHERE user_id=$1`, id, lng, lat)
}

func (w *pickWorld) hotel() string {
	w.t.Helper()
	var id string
	if err := w.e.db.QueryRow(context.Background(), `
		INSERT INTO hotels (name, geofence) VALUES ('Pick Hotel',
		  ST_GeogFromText('POLYGON((10 10, 10 10.001, 10.001 10.001, 10.001 10, 10 10))')) RETURNING id::text`).Scan(&id); err != nil {
		w.t.Fatal(err)
	}
	return id
}

func (w *pickWorld) checkIn(user, hotel string) {
	w.t.Helper()
	w.e.exec(`INSERT INTO hotel_checkins (user_id, hotel_id, auto_delete_at) VALUES ($1,$2, NOW() + INTERVAL '1 day')`, user, hotel)
}

func (w *pickWorld) match(a, b, origin, status string) {
	w.t.Helper()
	w.e.exec(`INSERT INTO matches (user1_id, user2_id, status, origin) VALUES (LEAST($1::uuid,$2::uuid), GREATEST($1::uuid,$2::uuid), $3, $4)`, a, b, status, origin)
}

func (w *pickWorld) swipe(actor, target, action string) {
	w.t.Helper()
	w.e.exec(`INSERT INTO swipes (actor_id, target_id, action) VALUES ($1,$2,$3)`, actor, target, action)
}
