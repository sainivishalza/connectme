package csam

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"sync/atomic"
	"time"
)

// Filing is what a hit gives the authority it is reported to. It never carries
// the image: the image is not stored.
type Filing struct {
	HitID         string
	UserID        string
	Source        string
	ContentSHA256 string
	ProviderRef   string
	At            time.Time
}

// Reporter files a hit with the body the law names (in the United States, NCMEC;
// elsewhere its equivalent). It returns the authority's own reference for the
// filing. An empty reference with no error means nothing was filed, and the hit
// stays visibly unfiled (csam_hits.filed_at is null).
type Reporter interface {
	File(ctx context.Context, f Filing) (ref string, err error)
}

// StubReporter files nothing. Development and tests only: NewReporter refuses
// it in production, and config refuses to start production with it.
type StubReporter struct{}

func (StubReporter) File(context.Context, Filing) (string, error) { return "", nil }

// ErrNoReporter means scanning is on and no filing adapter is configured.
var ErrNoReporter = errors.New("csam scanning is enabled but no filing adapter is configured (CSAM_REPORTER)")

// NewReporter builds the reporter named by CSAM_REPORTER. "stub" is only allowed
// when production is false. No real adapter exists yet (counsel decides the
// body, the format and the deadline first; see docs/CSAM_RUNBOOK.md), so every
// other name is refused.
func NewReporter(name string, production bool) (Reporter, error) {
	switch n := strings.ToLower(strings.TrimSpace(name)); n {
	case "":
		return nil, ErrNoReporter
	case "stub":
		if production {
			return nil, errors.New("CSAM_REPORTER=stub is not allowed in production (it files nothing)")
		}
		return StubReporter{}, nil
	default:
		return nil, fmt.Errorf("unknown CSAM_REPORTER %q", name)
	}
}

var current atomic.Pointer[Reporter]

// SetReporter sets the reporter RecordHit uses. The server sets it at startup;
// without one a hit is recorded and stays unfiled.
func SetReporter(r Reporter) { current.Store(&r) }

func reporter() Reporter {
	if p := current.Load(); p != nil {
		return *p
	}
	return StubReporter{}
}
