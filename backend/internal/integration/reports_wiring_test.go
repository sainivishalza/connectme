package integration

import (
	"os"
	"path/filepath"
	"sort"
	"strings"
	"testing"
)

// nonTestSources returns the text of every non-test Go file under internal, pkg
// and cmd, keyed by slash path relative to this package ("../reports/reports.go").
func nonTestSources(t *testing.T) map[string]string {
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

// filesWith lists the files whose code (not comment lines) contains needle.
func filesWith(srcs map[string]string, needle string) []string {
	var out []string
	for f, text := range srcs {
		for _, line := range strings.Split(text, "\n") {
			l := strings.TrimSpace(line)
			if !strings.HasPrefix(l, "//") && strings.Contains(l, needle) {
				out = append(out, f)
				break
			}
		}
	}
	sort.Strings(out)
	return out
}

// Every report is made by reports.File, so it is validated the same way
// wherever it starts. A second INSERT INTO reports elsewhere is a report that
// skips that.
func TestReportsAreOnlyFiledThroughTheReportsPackage(t *testing.T) {
	found := filesWith(nonTestSources(t), "INSERT INTO reports")
	if len(found) != 1 || found[0] != "../reports/reports.go" {
		t.Errorf("INSERT INTO reports is in %v; it must be only in internal/reports (use reports.File)", found)
	}
}

// Which reports ordinary staff may see is decided in internal/reports
// (AdminOnly, AdminOnlyReasons). A query that spells the CSAM reason out is a
// query that decides it for itself, and the next one will forget.
func TestTheCSAMReasonIsNamedOnlyInTheReportsPackage(t *testing.T) {
	var found []string
	for _, needle := range []string{`"csam_hit"`, `'csam_hit'`} {
		found = append(found, filesWith(nonTestSources(t), needle)...)
	}
	for _, f := range found {
		if f != "../reports/reports.go" {
			t.Errorf("%s names the csam_hit reason itself: use reports.ReasonCSAMHit, reports.AdminOnly or reports.AdminOnlyReasons()", f)
		}
	}
}

// Every staff action is recorded by staffaudit.Record, so what is recorded and
// how it is checked is the same wherever it happens. A second INSERT INTO
// staff_audit_log is an action recorded some other way.
func TestStaffActionsAreOnlyRecordedThroughTheStaffAuditPackage(t *testing.T) {
	found := filesWith(nonTestSources(t), "INSERT INTO staff_audit_log")
	if len(found) != 1 || found[0] != "../staffaudit/staffaudit.go" {
		t.Errorf("INSERT INTO staff_audit_log is in %v; it must be only in internal/staffaudit (use staffaudit.Record)", found)
	}
}
