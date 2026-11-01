package main

import (
	"bytes"
	"log"
	"log/slog"
	"strings"
	"testing"
	"time"
)

// The server once hung at its first log line because the process logger wrapped
// the default handler, which writes back into the logger. This runs the real
// setup and fails if logging blocks, loses a line, or leaks a secret field.
func TestProcessLoggerWritesAndRedacts(t *testing.T) {
	prevLogger := slog.Default()
	t.Cleanup(func() { slog.SetDefault(prevLogger); log.SetFlags(log.LstdFlags) })

	var buf bytes.Buffer
	setupLogging(&buf)

	done := make(chan struct{})
	go func() {
		slog.Info("listening", "addr", ":8080", "password", "hunter2-hunter2", "token", "abc")
		log.Print("a line from the standard log package")
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(3 * time.Second):
		t.Fatal("logging blocked: the logger is wrapping itself")
	}
	out := buf.String()
	for _, want := range []string{"listening", "addr=:8080", "a line from the standard log package"} {
		if !strings.Contains(out, want) {
			t.Errorf("log output lost %q: %s", want, out)
		}
	}
	for _, leak := range []string{"hunter2", "abc"} {
		if strings.Contains(out, leak) {
			t.Errorf("log output leaked %q: %s", leak, out)
		}
	}
}
