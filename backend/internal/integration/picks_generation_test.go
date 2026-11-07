package integration

import (
	"context"
	"sync"
	"testing"

	"connectme/internal/picks"
)

// Each row makes one member ineligible in one way. A second, untouched member is
// in every world, so a row cannot pass just because nobody was ever picked.
func TestDailyPicksLeaveOutWhoMustNotBeShown(t *testing.T) {
	rows := []struct {
		name string
		do   func(w *pickWorld, id string)
	}{
		{"not verified", func(w *pickWorld, id string) { w.e.exec(`UPDATE users SET is_verified=false WHERE id=$1`, id) }},
		{"banned", func(w *pickWorld, id string) { w.e.exec(`UPDATE users SET is_banned=true WHERE id=$1`, id) }},
		{"Invisible", func(w *pickWorld, id string) { w.e.exec(`UPDATE profiles SET invisible=true WHERE user_id=$1`, id) }},
		{"blocked by the viewer", func(w *pickWorld, id string) {
			w.e.exec(`INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1,$2)`, w.viewer, id)
		}},
		{"has blocked the viewer", func(w *pickWorld, id string) {
			w.e.exec(`INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1,$2)`, id, w.viewer)
		}},
		{"the viewer liked them", func(w *pickWorld, id string) { w.swipe(w.viewer, id, "like") }},
		{"the viewer passed on them", func(w *pickWorld, id string) { w.swipe(w.viewer, id, "pass") }},
		{"the viewer super-liked them", func(w *pickWorld, id string) { w.swipe(w.viewer, id, "superlike") }},
		{"they passed on the viewer", func(w *pickWorld, id string) { w.swipe(id, w.viewer, "pass") }},
		{"already matched", func(w *pickWorld, id string) { w.match(w.viewer, id, "swipe", "matched") }},
		{"matched in Random", func(w *pickWorld, id string) { w.match(w.viewer, id, "random", "matched") }},
		{"a rejected match", func(w *pickWorld, id string) { w.match(w.viewer, id, "swipe", "rejected") }},
		{"a different goal", func(w *pickWorld, id string) { w.setGoal(id, "casual") }},
		{"no goal set", func(w *pickWorld, id string) { w.e.exec(`DELETE FROM profile_details WHERE user_id=$1`, id) }},
		{"only one interest in common", func(w *pickWorld, id string) {
			w.e.exec(`UPDATE profiles SET tags=$2 WHERE user_id=$1`, id, []string{w.tags[0], "unrelated"})
		}},
		{"Hotel mode and the viewer is not at their hotel", func(w *pickWorld, id string) {
			w.e.exec(`UPDATE profiles SET mode='hotel' WHERE user_id=$1`, id)
			w.checkIn(id, w.hotel())
		}},
		{"Hotel mode and the viewer is at another hotel", func(w *pickWorld, id string) {
			w.e.exec(`UPDATE profiles SET mode='hotel' WHERE user_id=$1`, id)
			w.checkIn(id, w.hotel())
			w.checkIn(w.viewer, w.hotel())
		}},
		{"Hotel mode with no stay at all", func(w *pickWorld, id string) {
			w.e.exec(`UPDATE profiles SET mode='hotel' WHERE user_id=$1`, id)
		}},
		{"150 km away", func(w *pickWorld, id string) { w.place(w.viewer, 10, 20); w.place(id, 11.5, 20) }},
	}
	for _, r := range rows {
		t.Run(r.name, func(t *testing.T) {
			w := newPickWorld(t)
			ctl, id := w.cand("Control"), w.cand("Target")
			r.do(w, id)
			got := w.pickedSet()
			if !got[ctl] {
				t.Fatalf("the untouched member was not picked: %v", got)
			}
			if got[id] {
				t.Errorf("a member who is %s was picked", r.name)
			}
			if got[w.viewer] {
				t.Errorf("the viewer was picked for themselves")
			}
		})
	}
}

// And these do not take a member out, so the rows above are not just "anything".
func TestDailyPicksStillIncludeWhoShouldBeShown(t *testing.T) {
	rows := []struct {
		name string
		do   func(w *pickWorld, id string)
	}{
		{"they liked the viewer", func(w *pickWorld, id string) { w.swipe(id, w.viewer, "like") }},
		{"Incognito", func(w *pickWorld, id string) { w.e.exec(`UPDATE profiles SET mode='incognito' WHERE user_id=$1`, id) }},
		{"44 km away", func(w *pickWorld, id string) { w.place(w.viewer, 10, 20); w.place(id, 10.4, 20) }},
		{"no location while the viewer has one", func(w *pickWorld, id string) { w.place(w.viewer, 10, 20) }},
		{"a location while the viewer has none", func(w *pickWorld, id string) { w.place(id, 10, 20) }},
		{"Hotel mode, both at the same hotel", func(w *pickWorld, id string) {
			h := w.hotel()
			w.e.exec(`UPDATE profiles SET mode='hotel' WHERE user_id=$1`, id)
			w.checkIn(id, h)
			w.checkIn(w.viewer, h)
		}},
		{"a block between two other people", func(w *pickWorld, id string) {
			o := w.e.user("Other")
			w.e.exec(`INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1,$2)`, o, id)
		}},
	}
	for _, r := range rows {
		t.Run(r.name, func(t *testing.T) {
			w := newPickWorld(t)
			id := w.cand("Target")
			r.do(w, id)
			if !w.pickedSet()[id] {
				t.Errorf("a member with this history was left out: %s", r.name)
			}
		})
	}
}

func TestDailyPicksAreAtMostThreeAndFewerWhenFewQualify(t *testing.T) {
	w0 := newPickWorld(t)
	if d := w0.today(); len(d.Picks) != 0 || d.Hint != "" {
		t.Fatalf("with nobody to pick, got %+v", d)
	}
	w2 := newPickWorld(t)
	a, b := w2.cand("A"), w2.cand("B")
	d := w2.today()
	if len(d.Picks) != 2 || !(w2.pickedSet()[a] && w2.pickedSet()[b]) {
		t.Errorf("two qualifying members must give exactly those two, got %+v", d.Picks)
	}
	w2.cand("C")
	w2.cand("D")
	w2.at("2026-11-08T08:00:00Z")
	d = w2.today()
	if len(d.Picks) != 3 {
		t.Fatalf("four qualifying members must give three picks, got %d", len(d.Picks))
	}
	seen := map[int]bool{}
	for _, p := range d.Picks {
		seen[p.Position] = true
		if p.ID == "" || p.TargetID == "" {
			t.Errorf("a pick without an id: %+v", p)
		}
	}
	if !(seen[1] && seen[2] && seen[3]) {
		t.Errorf("positions must be 1, 2 and 3, got %v", seen)
	}
}

func TestDailyPicksStayTheSameAllDayAndChangeAtSixUTC(t *testing.T) {
	w := newPickWorld(t)
	for i := 0; i < 3; i++ {
		w.cand("First")
	}
	w.at("2026-11-07T06:00:00Z")
	first := w.today()
	if len(first.Picks) != 3 || first.Day != "2026-11-07" {
		t.Fatalf("expected three picks for 2026-11-07, got %+v", first)
	}
	// A new, better-matching member arrives; nothing is reshuffled.
	better := w.cand("Better")
	w.e.exec(`UPDATE profiles SET tags=$2 WHERE user_id=$1`, better, w.tags)
	w.at("2026-11-08T05:59:59Z")
	same := w.today()
	if !samePicks(first, same) {
		t.Errorf("picks changed during the day: %+v then %+v", first.Picks, same.Picks)
	}
	if w.e.count(`SELECT COUNT(*) FROM daily_pick_runs WHERE viewer_id=$1`, w.viewer) != 1 {
		t.Errorf("one day must be one run")
	}
	w.at("2026-11-08T06:00:00Z")
	next := w.today()
	if next.Day != "2026-11-08" || !w.pickedSet()[better] {
		t.Errorf("at 06:00 UTC a new day starts and the better match is picked: %+v", next)
	}
	if w.e.count(`SELECT COUNT(*) FROM daily_pick_runs WHERE viewer_id=$1`, w.viewer) != 2 {
		t.Errorf("two days must be two runs")
	}
}

func TestADayWithNoPicksIsNotRecomputedLater(t *testing.T) {
	w := newPickWorld(t)
	if got := w.today(); len(got.Picks) != 0 {
		t.Fatalf("unexpected picks %+v", got)
	}
	w.cand("Late")
	w.cand("Later")
	if got := w.today(); len(got.Picks) != 0 {
		t.Errorf("an empty day was filled in later the same day: %+v", got.Picks)
	}
}

func TestNoGoalOrTooFewTagsGivesAHintAndNothingIsRemembered(t *testing.T) {
	w := newPickWorld(t)
	w.cand("A")
	w.cand("B")
	w.e.exec(`DELETE FROM profile_details WHERE user_id=$1`, w.viewer)
	if d := w.today(); d.Hint != picks.HintNoGoal || len(d.Picks) != 0 {
		t.Errorf("no goal: got %+v", d)
	}
	w.e.exec(`UPDATE profiles SET tags=$2 WHERE user_id=$1`, w.viewer, []string{w.tags[0]})
	w.setGoal(w.viewer, "friends")
	if d := w.today(); d.Hint != picks.HintFewTags || len(d.Picks) != 0 {
		t.Errorf("one tag: got %+v", d)
	}
	if w.e.count(`SELECT COUNT(*) FROM daily_pick_runs WHERE viewer_id=$1`, w.viewer) != 0 {
		t.Errorf("a day the member could not take part in must not be remembered as empty")
	}
	w.e.exec(`UPDATE profiles SET tags=$2 WHERE user_id=$1`, w.viewer, w.tags)
	if d := w.today(); d.Hint != "" || len(d.Picks) != 2 {
		t.Errorf("fixing the profile the same day must give picks: %+v", d)
	}
}

// Anyone who stopped being shown-able after the picks were made drops out, and
// is not replaced.
func TestDailyPicksDropWhoBecameIneligibleLater(t *testing.T) {
	later := []struct {
		name string
		do   func(w *pickWorld, id string)
	}{
		{"banned", func(w *pickWorld, id string) { w.e.exec(`UPDATE users SET is_banned=true WHERE id=$1`, id) }},
		{"Invisible", func(w *pickWorld, id string) { w.e.exec(`UPDATE profiles SET invisible=true WHERE user_id=$1`, id) }},
		{"blocked by the viewer", func(w *pickWorld, id string) {
			w.e.exec(`INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1,$2)`, w.viewer, id)
		}},
		{"blocked the viewer", func(w *pickWorld, id string) {
			w.e.exec(`INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1,$2)`, id, w.viewer)
		}},
		{"switched to Hotel mode elsewhere", func(w *pickWorld, id string) {
			w.e.exec(`UPDATE profiles SET mode='hotel' WHERE user_id=$1`, id)
			w.checkIn(id, w.hotel())
		}},
	}
	for _, r := range later {
		t.Run(r.name, func(t *testing.T) {
			w := newPickWorld(t)
			a, b, c := w.cand("A"), w.cand("B"), w.cand("C")
			w.cand("Spare")
			before := w.pickedSet()
			if len(before) != 3 {
				t.Fatalf("setup: expected 3 picks, got %v", before)
			}
			target := a
			if !before[a] {
				target = b
				if !before[b] {
					target = c
				}
			}
			r.do(w, target)
			after := w.pickedSet()
			if after[target] {
				t.Errorf("a member who is now %s is still shown", r.name)
			}
			if len(after) != 2 {
				t.Errorf("the gap must stay empty, not be refilled: %v", after)
			}
		})
	}
}

func TestFirstReadsAtTheSameTimeMakeOneSetOfPicks(t *testing.T) {
	w := newPickWorld(t)
	for i := 0; i < 5; i++ {
		w.cand("C")
	}
	var wg sync.WaitGroup
	results := make([]picks.Day, 8)
	for i := range results {
		wg.Add(1)
		go func() {
			defer wg.Done()
			d, err := w.svc.Today(context.Background(), w.viewer)
			if err != nil {
				t.Error(err)
			}
			results[i] = d
		}()
	}
	wg.Wait()
	for i := 1; i < len(results); i++ {
		if !samePicks(results[0], results[i]) {
			t.Fatalf("two readers saw different picks: %+v vs %+v", results[0].Picks, results[i].Picks)
		}
	}
	if len(results[0].Picks) != 3 {
		t.Errorf("expected three picks, got %d", len(results[0].Picks))
	}
	if n := w.e.count(`SELECT COUNT(*) FROM daily_picks WHERE viewer_id=$1`, w.viewer); n != 3 {
		t.Errorf("stored %d picks for one day", n)
	}
}

func TestDailyPicksGoWhenEitherMemberIsErased(t *testing.T) {
	w := newPickWorld(t)
	a := w.cand("A")
	w.cand("B")
	w.today()
	w.e.exec(`DELETE FROM users WHERE id=$1`, a)
	if n := w.e.count(`SELECT COUNT(*) FROM daily_picks WHERE target_id=$1`, a); n != 0 {
		t.Errorf("a pick of an erased member survived")
	}
	w.e.exec(`DELETE FROM users WHERE id=$1`, w.viewer)
	if n := w.e.count(`SELECT (SELECT COUNT(*) FROM daily_picks WHERE viewer_id=$1) + (SELECT COUNT(*) FROM daily_pick_runs WHERE viewer_id=$1)`, w.viewer); n != 0 {
		t.Errorf("an erased member's picks survived: %d rows", n)
	}
}

func samePicks(a, b picks.Day) bool {
	if a.Day != b.Day || len(a.Picks) != len(b.Picks) {
		return false
	}
	for i := range a.Picks {
		if a.Picks[i] != b.Picks[i] {
			return false
		}
	}
	return true
}
