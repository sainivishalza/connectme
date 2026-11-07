package integration

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"connectme/internal/server"
	"connectme/internal/users"
)

// A known-abuse match on a photo upload must end the member's sessions. The
// users service that records the match needs the session revoker, and the API
// router, NewGeo and the background jobs each used to build their own copy with
// their own wiring; only the router's had it. Every users service in the
// process must have it.
func TestEveryUsersServiceInTheProcessHasTheSessionRevoker(t *testing.T) {
	e := setup(t)
	var built []*users.Service
	server.UsersBuilt = func(u *users.Service) { built = append(built, u) }
	t.Cleanup(func() { server.UsersBuilt = nil })

	server.New(e.deps)
	server.NewGeo(e.deps)

	if len(built) < 2 {
		t.Fatalf("expected the router and NewGeo to each build a users service, saw %d", len(built))
	}
	for i, u := range built {
		if !u.HasSessionRevoker() {
			t.Errorf("users service #%d built by the server has no session revoker: a scanner match through it would record the hit and leave the member's sessions alive", i+1)
		}
	}
}

// The test above sees the services New and NewGeo build. The background jobs
// build theirs the same way, which holds only while newUsers is the one place
// a users service is made, so make adding a second place fail here.
func TestUsersServiceIsBuiltInOnePlaceOnly(t *testing.T) {
	files, err := filepath.Glob("../server/*.go")
	if err != nil || len(files) == 0 {
		t.Fatalf("cannot read the server package: %v", err)
	}
	found := 0
	for _, f := range files {
		if strings.HasSuffix(f, "_test.go") {
			continue
		}
		b, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		found += strings.Count(string(b), "users.NewService(")
	}
	if found != 1 {
		t.Errorf("the server package calls users.NewService in %d places; it must be built only in newUsers so every copy gets the session revoker", found)
	}
}
