package users

import (
	"testing"
	"time"
)

// The app says how recently someone was active in two coarse steps, never a time:
// an exact "last seen 14:32" is a way to follow a person around.
func TestActiveLabelIsCoarse(t *testing.T) {
	now := time.Date(2026, 11, 9, 12, 0, 0, 0, time.UTC)
	cases := []struct {
		name string
		seen time.Time
		want string
	}{
		{"a minute ago", now.Add(-time.Minute), "today"},
		{"just under a day", now.Add(-24*time.Hour + time.Second), "today"},
		{"exactly a day", now.Add(-24 * time.Hour), "week"},
		{"six days", now.Add(-6 * 24 * time.Hour), "week"},
		{"exactly seven days", now.Add(-7 * 24 * time.Hour), ""},
		{"a month", now.Add(-30 * 24 * time.Hour), ""},
		{"a clock a little ahead of ours", now.Add(2 * time.Minute), "today"},
		{"never seen", time.Time{}, ""},
	}
	for _, c := range cases {
		if got := activeLabel(now, c.seen); got != c.want {
			t.Errorf("%s: got %q, want %q", c.name, got, c.want)
		}
	}
}
