package integration

import (
	"context"
	"errors"
	"strings"
	"testing"

	"connectme/internal/csam"
	"connectme/internal/server"
)

// csamHit records a scanner match for a member the way an upload would.
func (e *env) csamHit(uid string) string {
	e.t.Helper()
	ctx := context.Background()
	if err := csam.RecordHit(ctx, e.db, nil, []byte("not-an-image-"+uid), csam.Verdict{Match: true, Reference: "test-" + uid[:8]}, csam.ScanMeta{UserID: uid, Source: "profile_photo"}); err != nil {
		e.t.Fatalf("record hit: %v", err)
	}
	var id string
	if err := e.db.QueryRow(ctx, `SELECT id::text FROM csam_hits WHERE user_id=$1::uuid`, uid).Scan(&id); err != nil {
		e.t.Fatal(err)
	}
	return id
}

type fakeReporter struct {
	ref   string
	err   error
	calls []csam.Filing
}

func (f *fakeReporter) File(_ context.Context, fl csam.Filing) (string, error) {
	f.calls = append(f.calls, fl)
	return f.ref, f.err
}

// The trail is a legal surface. Only an admin may read it, every read is
// audited, and it is invisible in the ordinary moderation views.
func TestCSAMTrailIsAdminOnlyAuditedAndInvisibleElsewhere(t *testing.T) {
	e := setup(t)
	member := e.user("Flagged")
	hit := e.csamHit(member)
	mod := e.newUser("moderator", true, "Mod")
	admin := e.newUser("admin", true, "Admin")

	for who, uid := range map[string]string{"a member": member} {
		if c, _ := e.call("GET", "/moderation/csam-hits", nil, uid); c != 403 {
			t.Errorf("%s reading the trail: want 403, got %d", who, c)
		}
	}
	if c, _ := e.callAs("GET", "/moderation/csam-hits", nil, mod, "moderator"); c != 403 {
		t.Errorf("a moderator reading the trail: want 403, got %d", c)
	}
	if c, _ := e.callAs("POST", "/moderation/csam-hits/"+hit+"/release-hold", map[string]string{"counsel_ref": "COUNSEL-2026-001"}, mod, "moderator"); c != 403 {
		t.Errorf("a moderator releasing a hold: want 403, got %d", c)
	}

	// The report that alerts staff never shows in the ordinary views.
	_, queue := e.callAs("GET", "/moderation/reports", nil, mod, "moderator")
	if strings.Contains(string(queue), "csam_hit") {
		t.Errorf("a moderator's report queue shows the CSAM report: %s", queue)
	}
	_, profile := e.callAs("GET", "/moderation/users/"+e.refOf(member), nil, mod, "moderator")
	if strings.Contains(string(profile), "csam_hit") || !strings.Contains(string(profile), `"open_reports":0`) {
		t.Errorf("a moderator's view of the member shows the CSAM report: %s", profile)
	}
	var reportID string
	if err := e.db.QueryRow(context.Background(), `SELECT id::text FROM reports WHERE reason='csam_hit' AND reported_id=$1::uuid`, member).Scan(&reportID); err != nil {
		t.Fatalf("the alerting report must exist: %v", err)
	}
	if c, _ := e.callAs("POST", "/moderation/reports/"+reportID+"/resolve", map[string]string{"action": "dismiss"}, mod, "moderator"); c != 404 {
		t.Errorf("a moderator resolving the CSAM report: want 404, got %d", c)
	}

	// An admin reads it, and each read is recorded before it is shown.
	before := e.count(`SELECT COUNT(*) FROM staff_audit_log WHERE actor_id=$1 AND action='view_csam_hits'`, admin)
	c, body := e.callAs("GET", "/moderation/csam-hits", nil, admin, "admin")
	if c != 200 || !strings.Contains(string(body), hit) || !strings.Contains(string(body), member) || !strings.Contains(string(body), `"filed":false`) {
		t.Fatalf("admin read: %d %s", c, body)
	}
	e.callAs("GET", "/moderation/csam-hits", nil, admin, "admin")
	if got := e.count(`SELECT COUNT(*) FROM staff_audit_log WHERE actor_id=$1 AND action='view_csam_hits'`, admin); got != before+2 {
		t.Errorf("each read of the trail must be audited: %d -> %d", before, got)
	}
}

// The table cannot be edited or emptied, whoever has the connection.
func TestCSAMHitsAreAppendOnly(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	member := e.user("Flagged")
	hit := e.csamHit(member)

	for name, q := range map[string]string{
		"delete":          `DELETE FROM csam_hits WHERE id=$1::uuid`,
		"change the hash": `UPDATE csam_hits SET content_sha256 = repeat('0',64) WHERE id=$1::uuid`,
		"change the date": `UPDATE csam_hits SET created_at = NOW() - INTERVAL '2 years' WHERE id=$1::uuid`,
		"cut the person":  `UPDATE csam_hits SET user_id = NULL WHERE id=$1::uuid`,
	} {
		_, err := e.db.Exec(ctx, q, hit)
		if err == nil || !strings.Contains(err.Error(), "append-only") {
			t.Errorf("%s must be refused as append-only, got %v", name, err)
		}
	}
	// Filing is recorded once, from empty.
	if _, err := e.db.Exec(ctx, `UPDATE csam_hits SET filed_at = NOW(), filing_ref = 'REF-1' WHERE id=$1::uuid`, hit); err != nil {
		t.Fatalf("recording the filing the first time: %v", err)
	}
	if _, err := e.db.Exec(ctx, `UPDATE csam_hits SET filing_ref = 'REF-2' WHERE id=$1::uuid`, hit); err == nil {
		t.Error("a filing reference must not be overwritten")
	}
}

// An account with a hit cannot be erased, by the endpoint or by any other
// route, until counsel releases the hold with a reference. Releasing is audited.
func TestAccountWithACSAMHitIsUnderLegalHold(t *testing.T) {
	e := needChat(t)
	ctx := context.Background()
	member, _ := e.userWithPassword("Held")
	hit := e.csamHit(member)
	admin := e.newUser("admin", true, "Admin")

	if c := e.erase(member, erasePW, "DELETE"); c != 409 {
		t.Fatalf("erasing an account under legal hold: want 409, got %d", c)
	}
	if e.count(`SELECT COUNT(*) FROM users WHERE id=$1`, member) != 1 || e.count(`SELECT COUNT(*) FROM profiles WHERE user_id=$1`, member) != 1 {
		t.Fatal("a refused erasure must not touch anything")
	}
	if _, err := e.db.Exec(ctx, `DELETE FROM users WHERE id=$1::uuid`, member); err == nil || !strings.Contains(err.Error(), "legal hold") {
		t.Errorf("a direct delete of an account under legal hold must be refused by the database, got %v", err)
	}
	if e.count(`SELECT COUNT(*) FROM reports WHERE reason='csam_hit' AND reported_id=$1`, member) != 1 {
		t.Error("the staff report must survive")
	}

	rel := "/moderation/csam-hits/" + hit + "/release-hold"
	for name, ref := range map[string]string{"no reference": "", "too short": "abc"} {
		if c, _ := e.callAs("POST", rel, map[string]string{"counsel_ref": ref}, admin, "admin"); c != 422 {
			t.Errorf("release with %s: want 422, got %d", name, c)
		}
	}
	if c, b := e.callAs("POST", rel, map[string]string{"counsel_ref": "COUNSEL-2026-001"}, admin, "admin"); c != 204 {
		t.Fatalf("release: %d %s", c, b)
	}
	if e.count(`SELECT COUNT(*) FROM staff_audit_log WHERE actor_id=$1 AND action='release_csam_hold' AND target_user_id=$2`, admin, member) != 1 {
		t.Error("releasing a hold must be audited against the member")
	}
	if c, _ := e.callAs("POST", rel, map[string]string{"counsel_ref": "COUNSEL-2026-002"}, admin, "admin"); c != 404 {
		t.Errorf("a hold is released once: want 404, got %d", c)
	}

	// Only now can the account go, and the record survives it.
	if c := e.erase(member, erasePW, "DELETE"); c != 204 {
		t.Fatalf("erasing after the hold is released: want 204, got %d", c)
	}
	if e.count(`SELECT COUNT(*) FROM csam_hits WHERE id=$1::uuid AND user_id IS NULL AND hold_release_ref='COUNSEL-2026-001'`, hit) != 1 {
		t.Error("the hit record must survive the erasure, with the release reference")
	}
}

// A hit is filed only when a reporter returns a reference; otherwise it stays
// visibly unfiled, and a failing reporter does not lose the record or the ban.
func TestAHitIsFiledOnlyWhenAReporterReturnsAReference(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	t.Cleanup(func() { csam.SetReporter(csam.StubReporter{}) })

	// The stub files nothing: recorded, banned, unfiled.
	csam.SetReporter(csam.StubReporter{})
	a := e.user("Stub")
	hitA := e.csamHit(a)
	if e.count(`SELECT COUNT(*) FROM csam_hits WHERE id=$1::uuid AND filed_at IS NULL AND filing_ref=''`, hitA) != 1 {
		t.Error("a hit the stub reporter saw must stay unfiled")
	}

	// A real reporter's reference marks it filed.
	rep := &fakeReporter{ref: "NCMEC-TEST-42"}
	csam.SetReporter(rep)
	b := e.user("Filed")
	hitB := e.csamHit(b)
	if e.count(`SELECT COUNT(*) FROM csam_hits WHERE id=$1::uuid AND filed_at IS NOT NULL AND filing_ref='NCMEC-TEST-42'`, hitB) != 1 {
		t.Error("a hit filed with a reference must record it")
	}
	if len(rep.calls) != 1 || rep.calls[0].HitID != hitB || len(rep.calls[0].ContentSHA256) != 64 || rep.calls[0].UserID != b {
		t.Errorf("the reporter should get the hit's id, member and hash: %+v", rep.calls)
	}

	// A reporter that fails: the record and the suspension stand, and the error is surfaced.
	csam.SetReporter(&fakeReporter{err: errors.New("authority unreachable")})
	c := e.user("Failing")
	err := csam.RecordHit(ctx, e.db, nil, []byte("x-"+c), csam.Verdict{Match: true}, csam.ScanMeta{UserID: c, Source: "id_check"})
	if err == nil {
		t.Error("a filing failure must be returned to the caller")
	}
	if e.count(`SELECT COUNT(*) FROM csam_hits WHERE user_id=$1 AND filed_at IS NULL`, c) != 1 || e.count(`SELECT COUNT(*) FROM users WHERE id=$1 AND is_banned`, c) != 1 {
		t.Error("a failed filing must not lose the record or the suspension")
	}
}

// "No filing adapter" is an invariant of the process, not only of the config
// check: a server asked to scan with nothing to file a hit with must not be
// built at all.
func TestServerRefusesToScanWithoutAFilingAdapter(t *testing.T) {
	e := setup(t)
	cfg := e.deps.Cfg
	cfg.CSAMProvider = "photodna"
	cfg.CSAMReporter = ""
	e.deps.Cfg = cfg
	defer func() {
		r := recover()
		if r == nil {
			t.Fatal("a server with scanning on and no filing adapter must refuse to be built")
		}
		if msg, _ := r.(string); !strings.Contains(msg, "no filing adapter") {
			t.Fatalf("it should say why: %v", r)
		}
	}()
	server.New(e.deps)
}
