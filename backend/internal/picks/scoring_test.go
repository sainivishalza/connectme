package picks

import (
	"fmt"
	"reflect"
	"testing"
	"time"
)

func TestPickDayStartsAtSixUTC(t *testing.T) {
	cases := []struct {
		at   string
		want string
	}{
		{"2026-11-07T05:59:59Z", "2026-11-06"},
		{"2026-11-07T06:00:00Z", "2026-11-07"},
		{"2026-11-07T23:59:59Z", "2026-11-07"},
		{"2026-11-08T00:00:00Z", "2026-11-07"},
		{"2026-11-08T05:59:59Z", "2026-11-07"},
		{"2026-01-01T03:00:00Z", "2025-12-31"}, // across a year end
		// The same instant written in another zone is the same pick day.
		{"2026-11-07T11:30:00+05:30", "2026-11-07"}, // 06:00 UTC exactly
		{"2026-11-07T11:29:59+05:30", "2026-11-06"}, // 05:59:59 UTC
	}
	for _, c := range cases {
		at, err := time.Parse(time.RFC3339, c.at)
		if err != nil {
			t.Fatal(err)
		}
		if got := PickDay(at); got != c.want {
			t.Errorf("PickDay(%s) = %q, want %q", c.at, got, c.want)
		}
	}
}

func TestScore(t *testing.T) {
	tags := func(s ...string) []string { return s }
	cases := []struct {
		name         string
		viewer, them Person
		shared       int
		ok           bool
	}{
		{"same goal, two shared tags", Person{"long_term", tags("hiking", "jazz", "chess")}, Person{"long_term", tags("jazz", "chess", "golf")}, 2, true},
		{"same goal, three shared tags", Person{"casual", tags("a", "b", "c")}, Person{"casual", tags("c", "b", "a")}, 3, true},
		{"one shared tag is not enough", Person{"long_term", tags("hiking", "jazz")}, Person{"long_term", tags("jazz", "golf")}, 1, false},
		{"different goal, many tags", Person{"long_term", tags("a", "b", "c")}, Person{"casual", tags("a", "b", "c")}, 3, false},
		{"no goal on the viewer", Person{"", tags("a", "b")}, Person{"", tags("a", "b")}, 2, false},
		{"no goal on the other", Person{"friends", tags("a", "b")}, Person{"", tags("a", "b")}, 2, false},
		{"case and spaces do not matter", Person{"friends", tags("Hiking ", " JAZZ")}, Person{"friends", tags("hiking", "jazz")}, 2, true},
		{"a repeated tag counts once", Person{"friends", tags("jazz", "jazz", "Jazz")}, Person{"friends", tags("jazz", "jazz")}, 1, false},
		{"blank tags never match", Person{"friends", tags("", " ", "a")}, Person{"friends", tags("", " ", "a")}, 1, false},
		{"no tags", Person{"friends", nil}, Person{"friends", nil}, 0, false},
	}
	for _, c := range cases {
		shared, ok := Score(c.viewer, c.them)
		if shared != c.shared || ok != c.ok {
			t.Errorf("%s: Score = (%d, %v), want (%d, %v)", c.name, shared, ok, c.shared, c.ok)
		}
		// Scoring is the same from either side.
		shared2, ok2 := Score(c.them, c.viewer)
		if shared2 != shared || ok2 != ok {
			t.Errorf("%s: Score is not symmetric: (%d, %v) one way, (%d, %v) the other", c.name, shared, ok, shared2, ok2)
		}
	}
}

func TestChooseOrdersByOverlapThenActivityAndStopsAtN(t *testing.T) {
	now := time.Date(2026, 11, 7, 8, 0, 0, 0, time.UTC)
	viewer := Person{"long_term", []string{"a", "b", "c", "d"}}
	mk := func(id string, ago time.Duration, goal string, tags ...string) Candidate {
		return Candidate{ID: id, LastActive: now.Add(-ago), Person: Person{goal, tags}}
	}
	cands := []Candidate{
		mk("two-recent", time.Hour, "long_term", "a", "b"),
		mk("four", 48*time.Hour, "long_term", "a", "b", "c", "d"),
		mk("two-old", 72*time.Hour, "long_term", "c", "d"),
		mk("three", 24*time.Hour, "long_term", "a", "b", "c"),
		mk("wrong-goal", time.Minute, "casual", "a", "b", "c", "d"),
		mk("one-tag", time.Minute, "long_term", "a"),
	}
	got := ids(Choose("viewer-1", "2026-11-07", viewer, cands, 3))
	want := []string{"four", "three", "two-recent"}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("Choose = %v, want %v", got, want)
	}
	if all := ids(Choose("viewer-1", "2026-11-07", viewer, cands, 10)); !reflect.DeepEqual(all, []string{"four", "three", "two-recent", "two-old"}) {
		t.Errorf("with room to spare Choose = %v; ineligible candidates must never fill the quota", all)
	}
	if none := Choose("viewer-1", "2026-11-07", viewer, nil, 3); len(none) != 0 {
		t.Errorf("no candidates must give no picks, got %v", none)
	}
}

func TestChooseTiesAreStableWithinADayAndDifferAcrossDays(t *testing.T) {
	at := time.Date(2026, 11, 7, 8, 0, 0, 0, time.UTC)
	viewer := Person{"friends", []string{"a", "b"}}
	var cands []Candidate
	for i := 0; i < 6; i++ {
		cands = append(cands, Candidate{ID: fmt.Sprintf("c%d", i), LastActive: at, Person: Person{"friends", []string{"a", "b"}}})
	}
	firsts := map[string]bool{}
	for d := 1; d <= 30; d++ {
		day := fmt.Sprintf("2026-11-%02d", d)
		a := ids(Choose("viewer-1", day, viewer, cands, 3))
		b := ids(Choose("viewer-1", day, viewer, cands, 3))
		if len(a) == 0 || !reflect.DeepEqual(a, b) {
			t.Fatalf("%s: the same day gave %v then %v", day, a, b)
		}
		firsts[a[0]] = true
	}
	if len(firsts) < 2 {
		t.Errorf("30 days of identical candidates always led with %v; ties must not favour one member forever", firsts)
	}
	// Two viewers do not get the same order either.
	x := ids(Choose("viewer-1", "2026-11-07", viewer, cands, 6))
	same := len(x) > 0
	for _, v := range []string{"viewer-2", "viewer-3", "viewer-4", "viewer-5"} {
		same = same && reflect.DeepEqual(x, ids(Choose(v, "2026-11-07", viewer, cands, 6)))
	}
	if same {
		t.Errorf("five viewers all saw the order %v", x)
	}
}

func TestChooseDoesNotChangeTheCandidateList(t *testing.T) {
	viewer := Person{"friends", []string{"a", "b"}}
	cands := []Candidate{
		{ID: "x", Person: Person{"friends", []string{"a", "b"}}},
		{ID: "y", Person: Person{"friends", []string{"a", "b", "c"}}},
	}
	viewer.Tags = []string{"a", "b", "c"}
	before := ids(cands)
	if got := ids(Choose("v", "2026-11-07", viewer, cands, 3)); len(got) != 2 || got[0] != "y" {
		t.Fatalf("Choose = %v, want y first", got)
	}
	if !reflect.DeepEqual(before, ids(cands)) {
		t.Errorf("Choose reordered its input: %v became %v", before, ids(cands))
	}
}

func ids(cs []Candidate) []string {
	out := make([]string, 0, len(cs))
	for _, c := range cs {
		out = append(out, c.ID)
	}
	return out
}

func TestNextDayStartIsTheNextSixUTC(t *testing.T) {
	cases := []struct{ at, want string }{
		{"2026-11-07T05:59:59Z", "2026-11-07T06:00:00Z"},
		{"2026-11-07T06:00:00Z", "2026-11-08T06:00:00Z"},
		{"2026-11-07T23:00:00Z", "2026-11-08T06:00:00Z"},
		{"2026-12-31T20:00:00Z", "2027-01-01T06:00:00Z"},
		{"2026-11-07T11:30:00+05:30", "2026-11-08T06:00:00Z"},
	}
	for _, c := range cases {
		at, _ := time.Parse(time.RFC3339, c.at)
		want, _ := time.Parse(time.RFC3339, c.want)
		got := NextDayStart(at)
		if !got.Equal(want) {
			t.Errorf("NextDayStart(%s) = %s, want %s", c.at, got.Format(time.RFC3339), c.want)
		}
		if PickDay(got) == PickDay(at) {
			t.Errorf("NextDayStart(%s) is still in the same pick day", c.at)
		}
	}
}
