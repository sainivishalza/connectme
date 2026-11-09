package users

import (
	"testing"
	"time"
)

// Visits are said in three steps, never a time.
func TestVisitedLabelIsCoarse(t *testing.T) {
	now := time.Date(2026, 11, 9, 12, 0, 0, 0, time.UTC)
	cases := []struct {
		name string
		at   time.Time
		want string
	}{
		{"an hour ago", now.Add(-time.Hour), "today"},
		{"just under a day", now.Add(-24*time.Hour + time.Second), "today"},
		{"exactly a day", now.Add(-24 * time.Hour), "week"},
		{"six days", now.Add(-6 * 24 * time.Hour), "week"},
		{"exactly a week", now.Add(-7 * 24 * time.Hour), "earlier"},
		{"thirteen days", now.Add(-13 * 24 * time.Hour), "earlier"},
		{"a clock a little ahead of ours", now.Add(time.Minute), "today"},
	}
	for _, c := range cases {
		if got := visitedLabel(now, c.at); got != c.want {
			t.Errorf("%s: got %q, want %q", c.name, got, c.want)
		}
	}
}
