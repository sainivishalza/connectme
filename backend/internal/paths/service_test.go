package paths

import (
	"testing"
	"time"
)

// A crossing is told in three steps, never as a clock time.
func TestWhenLabelHasThreeSteps(t *testing.T) {
	now := time.Date(2026, 11, 14, 12, 0, 0, 0, time.UTC)
	cases := []struct {
		name string
		at   time.Time
		want string
	}{
		{"this window", now.Add(-time.Hour), "hours"},
		{"just under six hours", now.Add(-6*time.Hour + time.Second), "hours"},
		{"exactly six hours", now.Add(-6 * time.Hour), "day"},
		{"just under a day", now.Add(-24*time.Hour + time.Second), "day"},
		{"exactly a day", now.Add(-24 * time.Hour), "days"},
		{"the day before", now.Add(-40 * time.Hour), "days"},
	}
	for _, c := range cases {
		if got := whenLabel(now, c.at); got != c.want {
			t.Errorf("%s: got %q, want %q", c.name, got, c.want)
		}
	}
}

// Two coordinates in the same 0.01 degree cell share an index; the cell is never finer than that.
func TestCellIsTheOneKilometreGrid(t *testing.T) {
	if cell(13.7563) != cell(13.7599) || cell(13.7599) == cell(13.7601) {
		t.Errorf("cells are 0.01 degrees wide: %d %d %d", cell(13.7563), cell(13.7599), cell(13.7601))
	}
	if cell(-0.001) != -1 || cell(0.001) != 0 {
		t.Errorf("negative coordinates floor, they do not truncate: %d %d", cell(-0.001), cell(0.001))
	}
}
