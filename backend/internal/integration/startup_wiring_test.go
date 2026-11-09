package integration

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"connectme/internal/idcheck"
	"connectme/internal/server"
	"connectme/pkg/middleware"
)

// Process-wide wiring. Several things are set once at startup and read from
// everywhere (a revoker, a recorder, a reporter, a cache lifetime). Each of them
// has a quiet default, so a copy built without the wiring does not fail: it
// just does nothing. These tests make the wiring something that is checked
// rather than remembered. The first of them, for the users service, is in
// users_revoker_test.go.

// serverSources returns the text of every non-test Go file in a package under
// internal, keyed by file path.
func serverSources(t *testing.T, pkg string) map[string]string {
	t.Helper()
	files, err := filepath.Glob("../" + pkg + "/*.go")
	if err != nil || len(files) == 0 {
		t.Fatalf("cannot read package %s: %v", pkg, err)
	}
	out := map[string]string{}
	for _, f := range files {
		if strings.HasSuffix(f, "_test.go") {
			continue
		}
		b, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		out[f] = string(b)
	}
	return out
}

// allSources is every non-test Go file under internal and pkg.
func allSources(t *testing.T) map[string]string {
	t.Helper()
	out := map[string]string{}
	for _, root := range []string{"..", "../../pkg", "../../cmd"} {
		err := filepath.Walk(root, func(p string, info os.FileInfo, err error) error {
			if err != nil || info.IsDir() || !strings.HasSuffix(p, ".go") || strings.HasSuffix(p, "_test.go") {
				return err
			}
			b, rerr := os.ReadFile(p)
			if rerr != nil {
				return rerr
			}
			out[filepath.ToSlash(p)] = string(b)
			return nil
		})
		if err != nil {
			t.Fatal(err)
		}
	}
	return out
}

// filesContaining lists the files (relative to internal/ or pkg/ or cmd/) whose
// text contains needle, ignoring comment-only lines.
func filesContaining(srcs map[string]string, needle string) []string {
	var out []string
	for f, text := range srcs {
		for _, line := range strings.Split(text, "\n") {
			l := strings.TrimSpace(line)
			if strings.HasPrefix(l, "//") {
				continue
			}
			if strings.Contains(l, needle) {
				out = append(out, f)
				break
			}
		}
	}
	return out
}

// An ID photo that matches known abuse must end the member's sessions, like a
// profile photo does. The router's ID-check service has the revoker; the
// background job built a second service with none. Today the job only sweeps, so
// nothing reaches the scanner through it, but a copy without the wiring is one
// refactor from a hit that leaves sessions alive. Every copy has it.
func TestEveryIDCheckServiceInTheProcessHasTheSessionRevoker(t *testing.T) {
	e := setup(t)
	var built []*idcheck.Service
	server.IDCheckBuilt = func(s *idcheck.Service) { built = append(built, s) }
	t.Cleanup(func() { server.IDCheckBuilt = nil })

	server.New(e.deps)
	ctx, cancel := context.WithCancel(context.Background())
	server.StartJobs(ctx, e.deps)
	cancel()

	if len(built) < 2 {
		t.Fatalf("expected the router and the background job to each build an ID-check service, saw %d", len(built))
	}
	for i, s := range built {
		if !s.HasSessionRevoker() {
			t.Errorf("ID-check service #%d built by the server has no session revoker: a scanner match through it would record the hit and leave the member's sessions alive", i+1)
		}
	}
}

// The test above sees the services New and StartJobs build; this keeps it that
// way by making a second place that builds one fail.
func TestIDCheckServiceIsBuiltInOnePlaceOnly(t *testing.T) {
	found := filesContaining(serverSources(t, "server"), "idcheck.NewService(")
	if len(found) != 1 {
		t.Errorf("idcheck.NewService is called in %v; it must be built only in newIDCheck so every copy gets the session revoker", found)
	}
}

// A member who reaches for a staff-only route is refused and the refusal goes
// to the security audit trail (auth.SetDenialRecorder, wired in server.New). The
// recorder has a quiet default: with none set, refusals are simply not recorded.
// So this does not trust the list of staff routes or the one wiring call: it
// reaches for every route in the router as a plain member, takes each 403
// "forbidden" to be a staff-only route, and requires that it left a mark and is
// on the audited list, and that everything on the list does refuse a member.
func TestEveryStaffRouteRecordsAMemberRefusedAtTheDoor(t *testing.T) {
	e := setup(t)
	refused := map[string]bool{}
	for _, r := range routesOf(t, e.h) {
		key := r.Method + " " + strings.TrimSuffix(r.Path, "/")
		if r.Path == "/" {
			key = r.Method + " /"
		}
		if publicRoutes[key] {
			continue
		}
		member := e.user("Refused")
		tok, _ := middleware.SignAccessToken([]byte(secret), member, "user", time.Minute)
		rec := e.fire(r.Method, concrete(r.Path), []byte("{}"), tok, nil)
		if rec.Code != 403 {
			continue
		}
		var body struct{ Error string }
		_ = json.Unmarshal(rec.Body.Bytes(), &body)
		if body.Error != "forbidden" {
			continue // a 403 for another reason (unverified, not allowed to see this one)
		}
		refused[key] = true
		if n := e.count(`SELECT COUNT(*) FROM auth_audit_log WHERE user_id=$1::uuid AND event='permission_denied' AND reason='staff_route'`, member); n != 1 {
			t.Errorf("%s refused a plain member and left %d marks in the audit trail, want 1: the refusal was not recorded", key, n)
		}
		if !staffRoutes[key] {
			t.Errorf("%s refuses plain members but is not in staffRoutes (audit_routes_test.go): add it, so its role and rate limit are reviewed", key)
		}
	}
	if len(refused) < 20 {
		t.Errorf("only %d staff routes found refusing a member; the walk is not reaching them", len(refused))
	}
	for key := range staffRoutes {
		if !refused[key] {
			t.Errorf("%s is listed in staffRoutes but did not refuse a plain member with 403 forbidden", key)
		}
	}
}

// The recorder is set in one place. A second call would replace it with
// whatever that code does, and in tests that build a second server it quietly
// points the audit trail at the wrong database.
func TestTheDenialRecorderIsSetInOnePlaceOnly(t *testing.T) {
	found := filesContaining(allSources(t), "auth.SetDenialRecorder(")
	if len(found) != 1 || !strings.HasSuffix(found[0], "server/server.go") {
		t.Errorf("auth.SetDenialRecorder is called in %v; it must be called once, in server.New", found)
	}
}
