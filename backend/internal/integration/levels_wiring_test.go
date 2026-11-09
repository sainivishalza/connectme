package integration

import (
	"context"
	"strings"
	"testing"
	"time"

	"connectme/internal/levels"
	"connectme/internal/server"
)

// levels.CacheTTL is a variable the tests set to zero so they see changes at
// once (harness_test.go does it for every test). That means almost no test runs
// with the lifetime the server runs with, and the cache is shared by every
// viewer. These two tests cover what that hides.

// The ranking is computed once and shared, and each viewer's view of it (who
// they have blocked, which entry is theirs) is applied afterwards. Whatever the
// order the viewers read in, nobody gets another viewer's view.
func TestTheLeaderboardCacheGivesEveryViewerTheirOwnView(t *testing.T) {
	e := setupLive(t)
	e.exec(`DELETE FROM live_gifts`)
	hostA, hostB, fan := e.user("Cache Host A"), e.user("Cache Host B"), e.user("Cache Fan")
	e.grant(fan, 5000)
	roomA, roomB := e.goLive(hostA, "Show A"), e.goLive(hostB, "Show B")
	e.giftLive(fan, roomA.Room.ID, "rose")
	e.giftLive(fan, roomA.Room.ID, "rose")
	e.giftLive(fan, roomB.Room.ID, "rose") // A has two gifts and B one, so A ranks first

	levels.CacheTTL = levels.DefaultCacheTTL // what the server runs with
	t.Cleanup(func() { levels.CacheTTL = 0 })
	svc := levels.NewService(e.db)
	ctx := context.Background()

	blocker, bystander := e.user("Cache Blocker"), e.user("Cache Bystander")
	e.exec(`INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1::uuid, $2::uuid)`, blocker, hostA)
	refA, refB := e.refOf(hostA), e.refOf(hostB)

	check := func(who, viewer string) {
		t.Helper()
		b, err := svc.Leaderboard(ctx, viewer, "hosts", "all", 20)
		if err != nil {
			t.Fatalf("%s: %v", who, err)
		}
		var refs []string
		for _, en := range b.Entries {
			refs = append(refs, en.Ref)
			if en.Me != (en.Ref == e.refOf(viewer)) {
				t.Errorf("%s: entry %s has Me=%v, but only the viewer's own entry may be marked", who, en.Ref, en.Me)
			}
		}
		switch who {
		case "the blocker":
			if len(refs) != 1 || refs[0] != refB {
				t.Errorf("the blocker must see only host B, saw %v", refs)
			}
		case "a bystander":
			if len(refs) != 2 || refs[0] != refA || refs[1] != refB {
				t.Errorf("a bystander must see host A then host B, saw %v", refs)
			}
		case "host A":
			if b.MyRank != 1 {
				t.Errorf("host A's own rank must be 1, got %d", b.MyRank)
			}
		case "host B":
			if b.MyRank != 2 {
				t.Errorf("host B's own rank must be 2, got %d", b.MyRank)
			}
		}
	}
	readers := []struct{ who, id string }{{"the blocker", blocker}, {"a bystander", bystander}, {"host A", hostA}, {"host B", hostB}}
	// Each round starts with an empty cache and a different viewer reading first,
	// so each viewer's view is in turn the one that filled it.
	for first := range readers {
		svc = levels.NewService(e.db)
		for i := range readers {
			r := readers[(first+i)%len(readers)]
			check(r.who, r.id)
		}
	}
}

// Nothing the server does changes the cache lifetime, and the only assignment
// to it outside tests is its default. Otherwise a test-only setting (zero, "no
// caching", or an hour) could reach production, or the cost the cache exists to
// avoid (the ranking sums every gift ever sent) could come back unseen.
func TestNothingInTheServerChangesTheLeaderboardCacheLifetime(t *testing.T) {
	e := setup(t)
	levels.CacheTTL = 42 * time.Second
	t.Cleanup(func() { levels.CacheTTL = 0 })

	server.New(e.deps)
	server.NewGeo(e.deps)
	ctx, cancel := context.WithCancel(context.Background())
	server.StartJobs(ctx, e.deps)
	cancel()
	if levels.CacheTTL != 42*time.Second {
		t.Errorf("building the server changed levels.CacheTTL to %v", levels.CacheTTL)
	}

	srcs := allSources(t)
	if set := filesContaining(srcs, "CacheTTL ="); len(set) != 1 || !strings.HasSuffix(set[0], "levels/boards.go") {
		t.Errorf("levels.CacheTTL is assigned in %v outside tests; only its declaration in levels/boards.go may do it", set)
	}
	if !strings.Contains(srcs["../levels/boards.go"], "var CacheTTL = DefaultCacheTTL") {
		t.Error("levels.CacheTTL must start as DefaultCacheTTL")
	}
	if levels.DefaultCacheTTL <= 0 || levels.DefaultCacheTTL > 5*time.Minute {
		t.Errorf("the default lifetime %v must be short but not zero", levels.DefaultCacheTTL)
	}
}
