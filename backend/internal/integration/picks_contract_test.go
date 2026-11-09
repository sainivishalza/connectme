package integration

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"testing"
)

// The mobile app reads the picks responses with its own parser. This test pins
// the two together: it fetches the real responses (the real router, real
// middleware, a real database), and compares their shape with the files the
// app's contract test parses (mobile/test/fixtures/picks_*.json).
//
// If the server's response changes shape, this test fails and says what moved;
// regenerate the files with UPDATE_PICKS_FIXTURES=1 and let the app's test tell
// you whether its parser still copes. A value-free shape is compared, so the
// random ids, names and dates in a run do not matter.

const picksFixtureDir = "../../../mobile/test/fixtures"

var uuidRE = regexp.MustCompile(`[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}`)

// stable replaces every uuid by a numbered stand-in (the same one each time it
// repeats) and fixes the two values that depend on the clock, so a regenerated
// file only differs when the shape does.
func stable(raw []byte) []byte {
	seen := map[string]string{}
	out := uuidRE.ReplaceAllFunc(raw, func(m []byte) []byte {
		if _, ok := seen[string(m)]; !ok {
			seen[string(m)] = fmt.Sprintf("00000000-0000-0000-0000-%012d", len(seen)+1)
		}
		return []byte(seen[string(m)])
	})
	// The test world's own interests carry a random number (see newPickWorld).
	tags := map[string]string{}
	out = regexp.MustCompile(`(pa|pb|pc|own)[0-9]{6,}`).ReplaceAllFunc(out, func(m []byte) []byte {
		if _, ok := tags[string(m)]; !ok {
			tags[string(m)] = fmt.Sprintf("%s%d", regexp.MustCompile(`^[a-z]+`).Find(m), len(tags)+1)
		}
		return []byte(tags[string(m)])
	})
	out = regexp.MustCompile(`"day":"[0-9-]+"`).ReplaceAll(out, []byte(`"day":"2026-11-09"`))
	out = regexp.MustCompile(`"next_at":"[^"]+"`).ReplaceAll(out, []byte(`"next_at":"2026-11-10T06:00:00Z"`))
	var pretty bytes.Buffer
	if err := json.Indent(&pretty, out, "", "  "); err != nil {
		return out
	}
	return append(pretty.Bytes(), '\n')
}

// shapeOf lists every "path:type" in a JSON value; arrays are flattened.
func shapeOf(v any, path string, out map[string]bool) {
	switch x := v.(type) {
	case map[string]any:
		for k, c := range x {
			shapeOf(c, path+"."+k, out)
		}
	case []any:
		out[path+"[]:array"] = true
		for _, c := range x {
			shapeOf(c, path+"[]", out)
		}
	case string:
		out[path+":string"] = true
	case float64:
		out[path+":number"] = true
	case bool:
		out[path+":bool"] = true
	case nil:
		out[path+":null"] = true
	}
}

func shapeOfJSON(t *testing.T, raw []byte) map[string]bool {
	t.Helper()
	var v any
	if err := json.Unmarshal(raw, &v); err != nil {
		t.Fatalf("not JSON: %v\n%s", err, raw)
	}
	out := map[string]bool{}
	shapeOf(v, "$", out)
	return out
}

func diffShapes(have, want map[string]bool) (extra, missing []string) {
	for k := range have {
		if !want[k] {
			extra = append(extra, k)
		}
	}
	for k := range want {
		if !have[k] {
			missing = append(missing, k)
		}
	}
	sort.Strings(extra)
	sort.Strings(missing)
	return
}

func TestPicksResponsesMatchWhatTheAppParses(t *testing.T) {
	w := newPickWorld(t)
	e := w.e

	full := w.cand("Ana")
	veiled := w.cand("Hidden")
	e.exec(`UPDATE profiles SET mode='incognito' WHERE user_id=$1`, veiled)
	matching := w.cand("Match")
	e.swipe(matching, e.refOf(w.viewer), "like") // they liked first, so a like back is a match

	_, today := w.get(w.viewer)
	fullRow, ok1 := w.rowFor(full)
	matchRow, ok2 := w.rowFor(matching)
	if !ok1 || !ok2 {
		t.Fatalf("setup: expected both picks in today's list: %s", today)
	}
	code, like := w.swipeVia(w.viewer, fullRow.ID, "like")
	if code != 200 {
		t.Fatalf("like: %d %s", code, like)
	}
	code, match := w.swipeVia(w.viewer, matchRow.ID, "like")
	if code != 200 {
		t.Fatalf("match like: %d %s", code, match)
	}
	_, decided := w.get(w.viewer)
	noGoal := e.user("No goal")
	code, hint := e.call("GET", "/picks/today", nil, noGoal)
	if code != 200 {
		t.Fatalf("hint: %d %s", code, hint)
	}

	files := map[string][]byte{
		"picks_today.json":         []byte(today),
		"picks_today_decided.json": []byte(decided),
		"picks_hint.json":          hint,
		"picks_swipe_like.json":    like,
		"picks_swipe_match.json":   match,
	}
	if os.Getenv("UPDATE_PICKS_FIXTURES") == "1" {
		if err := os.MkdirAll(picksFixtureDir, 0o755); err != nil {
			t.Fatal(err)
		}
		for name, raw := range files {
			if err := os.WriteFile(filepath.Join(picksFixtureDir, name), stable(raw), 0o644); err != nil {
				t.Fatal(err)
			}
		}
		t.Logf("wrote %d files to %s", len(files), picksFixtureDir)
		return
	}
	for name, raw := range files {
		committed, err := os.ReadFile(filepath.Join(picksFixtureDir, name))
		if err != nil {
			t.Fatalf("%s is missing (%v): run UPDATE_PICKS_FIXTURES=1 go test ./internal/integration -run TestPicksResponsesMatchWhatTheAppParses", name, err)
		}
		extra, missing := diffShapes(shapeOfJSON(t, raw), shapeOfJSON(t, committed))
		if len(extra) > 0 || len(missing) > 0 {
			t.Errorf("%s: the server now sends %s that the app's file does not have, and no longer sends %s. Regenerate the file (UPDATE_PICKS_FIXTURES=1), then run the app's picks_contract_test.",
				name, strings.Join(extra, ", "), strings.Join(missing, ", "))
		}
	}
}
