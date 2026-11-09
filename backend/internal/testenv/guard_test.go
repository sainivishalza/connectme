package testenv

import (
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// Opening the test databases is done here and nowhere else, so every package's
// tests skip the same way, migrate once per run, and pick search areas the same
// way. A package that opens its own pool and migrates it per test is what this
// replaces.
func TestOnlyTheSharedFixtureOpensTheTestDatabases(t *testing.T) {
	// harness_test.go in the integration package keeps its own pool because it
	// also owns Redis wrappers, Mongo and the stand-in scanner.
	allowed := map[string]bool{
		filepath.Join("internal", "integration", "harness_test.go"): true,
		filepath.Join("internal", "testenv", "testenv.go"):          true,
		filepath.Join("internal", "testenv", "guard_test.go"):       true,
	}
	root := filepath.Join("..", "..")
	banned := []string{"database.NewPostgres(", "func randomBase("}
	err := filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(p, ".go") {
			return err
		}
		rel, _ := filepath.Rel(root, p)
		if allowed[rel] || !strings.Contains(rel, "_test.go") {
			return nil
		}
		b, rerr := os.ReadFile(p)
		if rerr != nil {
			return rerr
		}
		for _, s := range banned {
			if strings.Contains(string(b), s) {
				t.Errorf("%s contains %q: use testenv.Stores and testenv.RandomBase", rel, s)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}
