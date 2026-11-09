package users

import (
	"testing"
	"time"
)

// The app says when someone joined to the month, never the day or the time.
func TestJoinedLabelIsTheMonthOnly(t *testing.T) {
	cases := []struct {
		at   time.Time
		want string
	}{
		{time.Date(2026, 11, 9, 23, 59, 59, 0, time.UTC), "2026-11"},
		{time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC), "2026-01"},
		{time.Date(2025, 12, 31, 12, 0, 0, 0, time.UTC), "2025-12"},
		{time.Time{}, ""},
	}
	for _, c := range cases {
		if got := joinedLabel(c.at); got != c.want {
			t.Errorf("%v: got %q, want %q", c.at, got, c.want)
		}
	}
}
