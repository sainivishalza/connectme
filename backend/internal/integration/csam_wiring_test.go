package integration

import (
	"sort"
	"strings"
	"testing"
	"time"

	"connectme/internal/csam"
	"connectme/internal/server"
)

// The CSAM reporter is process-wide (csam.SetReporter), and with none set a hit
// is quietly handed to a stub that files nothing. So the question is not only
// whether the reporter works, which csam_trail_test.go proves by calling
// RecordHit, but whether every real way a match can happen reaches it, and does
// everything else a match must do.

type hitEntry struct {
	name   string
	source string
	hit    func(e *env, uid string) int
}

// hitEntries are the ways a scanner match can reach csam.RecordHit today. Adding
// another means adding it here (TestOnlyTheKnownPathsRecordAScannerMatch fails
// until you do).
var hitEntries = []hitEntry{
	{"a profile photo", "profile_photo", func(e *env, uid string) int { return uploadPhoto(e, uid, jpegBytesFor(e.t)) }},
	{"an ID check", "id_check", func(e *env, uid string) int {
		if c, b := e.call("POST", "/idcheck/start", nil, uid); c != 200 {
			e.t.Fatalf("start an ID check: %d %s", c, b)
		}
		c, _ := e.idSubmit(uid, jpegBytesFor(e.t), jpegBytesFor(e.t))
		return c
	}},
}

// A match through any entry point is refused, recorded, filed with the process
// reporter (with the right source), the member suspended, and a token issued
// before the hit stops working at once.
func TestAHitThroughEachEntryPointIsRecordedFiledAndEndsTheSession(t *testing.T) {
	for _, en := range hitEntries {
		t.Run(en.name, func(t *testing.T) {
			e := setup(t)
			rep := &fakeReporter{ref: "FILING-" + en.source}
			csam.SetReporter(rep)
			t.Cleanup(func() { csam.SetReporter(csam.StubReporter{}) })
			e.deps.CSAM = hitScanner{}
			e.h = server.New(e.deps).Handler

			u := e.user("Flagged")
			old := e.tokenFor(u, "user")
			time.Sleep(1100 * time.Millisecond) // session cutoffs have one-second resolution

			if c := en.hit(e, u); c != 422 {
				t.Fatalf("a matching upload through %s: want 422, got %d", en.name, c)
			}
			if n := e.count(`SELECT COUNT(*) FROM csam_hits WHERE user_id=$1::uuid AND source=$2 AND filed_at IS NOT NULL AND filing_ref=$3`, u, en.source, "FILING-"+en.source); n != 1 {
				t.Errorf("through %s: the hit must be recorded as filed with the process reporter's reference, found %d such rows", en.name, n)
			}
			if len(rep.calls) != 1 || rep.calls[0].Source != en.source || rep.calls[0].UserID != u {
				t.Errorf("through %s: the process reporter should be handed this one hit, got %+v", en.name, rep.calls)
			}
			if e.count(`SELECT COUNT(*) FROM users WHERE id=$1::uuid AND is_banned`, u) != 1 {
				t.Errorf("through %s: the member must be suspended", en.name)
			}
			if rr := e.fire("GET", "/users/me", nil, old, nil); rr.Code != 401 {
				t.Errorf("through %s: a token issued before the hit still works (%d): the sessions were not ended", en.name, rr.Code)
			}
		})
	}
}

// Only these files may call csam.RecordHit. A new caller has to come with an
// entry in hitEntries, which makes it prove the points above.
func TestOnlyTheKnownPathsRecordAScannerMatch(t *testing.T) {
	found := filesContaining(allSources(t), "csam.RecordHit(")
	sort.Strings(found)
	want := []string{"../idcheck/service.go", "../users/photos.go"}
	if strings.Join(found, ",") != strings.Join(want, ",") {
		t.Errorf("csam.RecordHit is called from %v, want %v: a new caller must be added to hitEntries in csam_wiring_test.go, with a test that its hits are filed and end the member's sessions", found, want)
	}
}

// The reporter is chosen in one place, from the configuration, and no
// production code reaches for the stub that files nothing.
func TestTheReporterIsChosenInOnePlaceAndNothingElseUsesTheStub(t *testing.T) {
	srcs := allSources(t)
	if set := filesContaining(srcs, "csam.SetReporter("); len(set) != 1 || !strings.HasSuffix(set[0], "server/server.go") {
		t.Errorf("csam.SetReporter is called from %v; it must be called once, in the server's csamScanner", set)
	}
	if stub := filesContaining(srcs, "csam.StubReporter"); len(stub) != 0 {
		t.Errorf("csam.StubReporter is used outside tests in %v: production code must never pick the reporter that files nothing", stub)
	}
}
