// Package testenv is the one way a package's tests get a real Postgres and
// Redis. It is imported only by _test.go files.
package testenv

import (
	"context"
	"crypto/rand"
	"encoding/binary"
	"os"
	"sync"
	"testing"

	"connectme/migrations"
	"connectme/pkg/database"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

var shared struct {
	once sync.Once
	err  error
	db   *pgxpool.Pool
	rdb  *redis.Client
}

// Stores returns the test Postgres (migrated once per test run) and Redis, or
// skips the test when TEST_POSTGRES_URL / TEST_REDIS_URL are not set. The
// connections are shared by every test in the package's run and closed when the
// test process exits, so tests must not close them.
func Stores(t testing.TB) (*pgxpool.Pool, *redis.Client) {
	t.Helper()
	pgURL, redisURL := os.Getenv("TEST_POSTGRES_URL"), os.Getenv("TEST_REDIS_URL")
	if pgURL == "" || redisURL == "" {
		t.Skip("TEST_POSTGRES_URL / TEST_REDIS_URL not set")
	}
	shared.once.Do(func() {
		ctx := context.Background()
		if shared.db, shared.err = database.NewPostgres(ctx, pgURL); shared.err != nil {
			return
		}
		if shared.err = database.Migrate(ctx, shared.db, migrations.FS); shared.err != nil {
			return
		}
		var opt *redis.Options
		if opt, shared.err = redis.ParseURL(redisURL); shared.err != nil {
			return
		}
		shared.rdb = redis.NewClient(opt)
	})
	if shared.err != nil {
		t.Fatal(shared.err)
	}
	return shared.db, shared.rdb
}

// RandomBase gives a test its own patch of the planet, so rows left by earlier
// runs can never fall inside a later run's search radius.
func RandomBase() (lat, lng float64) {
	var b [8]byte
	if _, err := rand.Read(b[:]); err != nil {
		panic(err) // the system source of randomness failed; nothing sensible to do in a test
	}
	unit := func(u uint32) float64 { return float64(u) / (1 << 32) } // [0, 1)
	return -55 + unit(binary.LittleEndian.Uint32(b[:4]))*100, -170 + unit(binary.LittleEndian.Uint32(b[4:]))*340
}
