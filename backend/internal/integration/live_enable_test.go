package integration

import (
	"strings"
	"testing"

	"connectme/internal/server"
)

// Live streams and audio rooms are removed from launch (decision 268): the
// server mounts them only when ENABLE_LIVE_STREAMS is set, and production
// refuses that. The suites that exercise their code start from setupLive; every
// other test runs against the default server, which has no /live or /audio.
func (e *env) withLive() *env {
	e.t.Helper()
	cfg := e.deps.Cfg
	cfg.EnableLiveStreams = true
	e.deps.Cfg = cfg
	e.h = server.New(e.deps).Handler
	return e
}

func setupLive(t *testing.T) *env {
	t.Helper()
	return setup(t).withLive()
}

// config.Load refuses ENABLE_LIVE_STREAMS in production, and server.New refuses
// it again, so a Config built any other way cannot mount live or audio on a
// production server either.
func TestServerNewRefusesLiveStreamsInProduction(t *testing.T) {
	e := setup(t)
	cfg := e.deps.Cfg
	cfg.Env, cfg.EnableLiveStreams = "production", true
	d := e.deps
	d.Cfg = cfg
	defer func() {
		r := recover()
		if s, _ := r.(string); !strings.Contains(s, "ENABLE_LIVE_STREAMS must not be set in production (decision 268)") {
			t.Fatalf("server.New with live streams in production should panic with the live-streams guard message, got %v", r)
		}
	}()
	server.New(d)
	t.Fatal("server.New mounted live streams on a production server")
}
