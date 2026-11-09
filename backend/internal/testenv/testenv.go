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

// Two parts of the planet, so the integration suite and every other package's
// tests can never pick search areas near each other in the shared test database.
// Latitudes -55 to -15 belong to package tests and 0 to 45 to the integration
// suite, which leaves 15 degrees (about 1,600 km) between them for the offsets
// a test adds to its base.
const (
	packageLatMin, packageLatSpan         = -55.0, 40.0
	integrationLatMin, integrationLatSpan = 0.0, 45.0
)

func unit() float64 {
	var b [4]byte
	if _, err := rand.Read(b[:]); err != nil {
		panic(err) // the system source of randomness failed; nothing sensible to do in a test
	}
	return float64(binary.LittleEndian.Uint32(b[:])) / (1 << 32) // [0, 1)
}

// RandomBase gives a package's test its own patch of the planet, so rows left
// by earlier tests can never fall inside a later test's search radius.
func RandomBase() (lat, lng float64) {
	return packageLatMin + unit()*packageLatSpan, -170 + unit()*340
}

// IntegrationBase is RandomBase for the integration suite, in its own part of the planet.
func IntegrationBase() (lat, lng float64) {
	return integrationLatMin + unit()*integrationLatSpan, -170 + unit()*340
}
