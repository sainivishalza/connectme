package integration

import (
	"context"
	"fmt"
	"os"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/redis/go-redis/v9"
)

// A full run of this package used to open a new Postgres pool (with five
// connections held open), a new Redis client and a new Mongo client for every
// test. That used up about 14,600 local ports in TIME_WAIT on one run and made
// unrelated tests fail together. setup(t) must reuse one set of connections for
// the whole run, so building more environments costs the server nothing.
//
// This test counts connections as the servers see them, not how the harness is
// built, so it keeps passing however the sharing is done.
func TestSetupDoesNotOpenNewConnectionsPerTest(t *testing.T) {
	const environments = 20
	setup(t) // the first environment may open the shared connections

	probe := redisProbe(t)
	redisBefore := redisConnectionsReceived(t, probe)
	pgBefore := pgSessions(t)

	for i := 0; i < environments; i++ {
		t.Run(fmt.Sprintf("env%d", i), func(t *testing.T) { setup(t) })
	}

	redisOpened := redisConnectionsReceived(t, probe) - redisBefore
	pgOpened := pgSessions(t) - pgBefore
	// The probe's own connection is already counted in redisBefore. A small
	// allowance covers a pool replacing a connection it expired.
	const allowance = 3
	if redisOpened > allowance {
		t.Errorf("%d environments opened %d new Redis connections (allowed %d): setup must reuse one client",
			environments, redisOpened, allowance)
	}
	if pgOpened > allowance {
		t.Errorf("%d environments opened %d new Postgres sessions (allowed %d): setup must reuse one pool",
			environments, pgOpened, allowance)
	}
}

func redisProbe(t *testing.T) *redis.Client {
	t.Helper()
	opt, err := redis.ParseURL(os.Getenv("TEST_REDIS_URL"))
	if err != nil {
		t.Fatal(err)
	}
	opt.PoolSize = 1
	c := redis.NewClient(opt)
	t.Cleanup(func() { _ = c.Close() })
	return c
}

func redisConnectionsReceived(t *testing.T, c *redis.Client) int {
	t.Helper()
	info, err := c.Info(context.Background(), "stats").Result()
	if err != nil {
		t.Fatal(err)
	}
	for _, line := range strings.Split(info, "\n") {
		if v, ok := strings.CutPrefix(strings.TrimSpace(line), "total_connections_received:"); ok {
			n, err := strconv.Atoi(v)
			if err != nil {
				t.Fatal(err)
			}
			return n
		}
	}
	t.Fatal("redis INFO has no total_connections_received")
	return 0
}

// pgSessions is how many sessions this database has ever accepted. Postgres
// publishes the figure a moment after a session ends, so wait for it to settle.
func pgSessions(t *testing.T) int {
	t.Helper()
	e := setup(t)
	time.Sleep(2 * time.Second)
	return e.count(`SELECT sessions::int FROM pg_stat_database WHERE datname = current_database()`)
}
