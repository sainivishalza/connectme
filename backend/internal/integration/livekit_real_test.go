package integration

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"
)

// checkDir is where the Node script that joins the room lives.
const checkDir = "../../../ops/dev/livekit-check"

// ensureCheckPackages installs the check script's packages once, from the lock
// file, if they are not there. A fresh checkout has none, and the script cannot
// start without them.
func ensureCheckPackages(t *testing.T) {
	t.Helper()
	if _, err := os.Stat(filepath.Join(checkDir, "node_modules", "@livekit", "rtc-node")); err == nil {
		return
	}
	npm := "npm"
	if runtime.GOOS == "windows" {
		npm = "npm.cmd"
	}
	ctx, cancel := context.WithTimeout(context.Background(), 4*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, npm, "ci", "--no-audit", "--no-fund")
	cmd.Dir = checkDir
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("installing the media check's packages failed: %v\n%s", err, out)
	}
}

// Opt-in: needs a real LiveKit server. The check script's Node packages are
// installed by the test itself when they are missing (a fresh checkout, CI).
//
//	docker run -d -p 7880:7880 -p 7881:7881 -p 50000-50100:50000-50100/udp -e LIVEKIT_KEYS="devkey: <32+ byte secret>" livekit/livekit-server --bind 0.0.0.0
//	TEST_LIVEKIT_URL=ws://127.0.0.1:7880 TEST_LIVEKIT_SECRET=<secret> go test ./internal/integration -run RealLiveKit -v
//
// It starts an audio room through the API, joins as the host and as a
// listener with the tokens the API issued, and proves audio really reaches the
// listener and that the listener cannot publish.
func TestRealLiveKitAudioRoomCarriesMedia(t *testing.T) {
	url := os.Getenv("TEST_LIVEKIT_URL")
	if url == "" || os.Getenv("TEST_LIVEKIT_SECRET") == "" {
		t.Skip("TEST_LIVEKIT_URL / TEST_LIVEKIT_SECRET not set")
	}
	e := setupLive(t) // the audio routes only exist once live and audio are switched on
	host, guest := e.user("Real Host"), e.user("Real Guest")
	room := e.openAudio(host, "Media check", false)
	c, g := e.audioJoin(guest, room.Room.ID)
	if c != 200 || g.CanPublish {
		t.Fatalf("listener join: %d %+v", c, g)
	}
	ensureCheckPackages(t)
	cmd := exec.Command("node", "check.mjs", url, room.Connect.Token, g.Token)
	cmd.Dir = checkDir
	done := make(chan struct{})
	var out []byte
	var err error
	go func() { out, err = cmd.CombinedOutput(); close(done) }()
	select {
	case <-done:
	case <-time.After(60 * time.Second):
		_ = cmd.Process.Kill()
		t.Fatal("media check hung")
	}
	if err != nil || !strings.Contains(string(out), "OK:") {
		t.Fatalf("media check failed: %v\n%s", err, out)
	}
	t.Log(strings.TrimSpace(string(out)))
}
