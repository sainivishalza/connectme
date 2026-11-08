// Package picks chooses the few members shown to each member every day.
package picks

import (
	"crypto/sha256"
	"encoding/binary"
	"sort"
	"strings"
	"time"
)

// dayStartsUTC is the hour a pick day begins, the same for everyone. There is
// no per-member timezone to use, and a fixed instant means two members never
// disagree about which day a pick belongs to.
const dayStartsUTC = 6 * time.Hour

// minShared is how many interests two members must have in common.
const minShared = 2

// PickDay names the day a pick belongs to. A day starts at 06:00 UTC for
// everyone, so the same instant is the same pick day wherever the member is.
func PickDay(t time.Time) string {
	return t.UTC().Add(-dayStartsUTC).Format("2006-01-02")
}

// Person is what scoring knows about one member: nothing else decides a pick.
type Person struct {
	Goal string
	Tags []string
}

// Candidate is a member who passed every safety filter and may be picked.
type Candidate struct {
	ID         string
	LastActive time.Time
	Person
}

// Score says whether two members share enough to be introduced and how many
// interests they have in common. They must have the same, non-empty goal and at
// least two interests in common. Interests are compared without regard to case
// or surrounding spaces, and a repeated interest counts once. The answer is the
// same from either side.
func Score(viewer, other Person) (shared int, ok bool) {
	goal := normalize(viewer.Goal)
	if goal == "" || goal != normalize(other.Goal) {
		return countShared(viewer.Tags, other.Tags), false
	}
	shared = countShared(viewer.Tags, other.Tags)
	return shared, shared >= minShared
}

func countShared(a, b []string) int {
	have := map[string]bool{}
	for _, t := range a {
		if t = normalize(t); t != "" {
			have[t] = true
		}
	}
	n := 0
	seen := map[string]bool{}
	for _, t := range b {
		t = normalize(t)
		if t != "" && have[t] && !seen[t] {
			seen[t] = true
			n++
		}
	}
	return n
}

func normalize(s string) string { return strings.ToLower(strings.TrimSpace(s)) }

// Choose returns up to n candidates for one viewer on one pick day, best first:
// the most interests in common, then the most recently active. Candidates who
// tie are put in an order that is the same all day and different from day to
// day and from viewer to viewer, so no member is always first. The input is not
// changed.
func Choose(viewerID, day string, viewer Person, cands []Candidate, n int) []Candidate {
	type scored struct {
		c      Candidate
		shared int
		tie    uint64
	}
	var ok []scored
	for _, c := range cands {
		if shared, good := Score(viewer, c.Person); good {
			ok = append(ok, scored{c, shared, tieBreak(viewerID, day, c.ID)})
		}
	}
	sort.SliceStable(ok, func(i, j int) bool {
		a, b := ok[i], ok[j]
		if a.shared != b.shared {
			return a.shared > b.shared
		}
		if !a.c.LastActive.Equal(b.c.LastActive) {
			return a.c.LastActive.After(b.c.LastActive)
		}
		return a.tie < b.tie
	})
	if len(ok) > n {
		ok = ok[:n]
	}
	out := make([]Candidate, len(ok))
	for i, s := range ok {
		out[i] = s.c
	}
	return out
}

func tieBreak(viewerID, day, candidateID string) uint64 {
	h := sha256.Sum256([]byte(viewerID + "|" + day + "|" + candidateID))
	return binary.BigEndian.Uint64(h[:8])
}

// NextDayStart is when the pick day after the one t is in begins.
func NextDayStart(t time.Time) time.Time {
	return t.UTC().Add(-dayStartsUTC).Truncate(24 * time.Hour).Add(24*time.Hour + dayStartsUTC)
}
