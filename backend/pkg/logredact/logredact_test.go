package logredact

import (
	"bytes"
	"errors"
	"log/slog"
	"strings"
	"testing"
)

func capture(t *testing.T, f func(l *slog.Logger)) string {
	t.Helper()
	var buf bytes.Buffer
	f(slog.New(Wrap(slog.NewTextHandler(&buf, &slog.HandlerOptions{Level: slog.LevelDebug}))))
	return buf.String()
}

func TestSecretFieldsAreNeverWritten(t *testing.T) {
	out := capture(t, func(l *slog.Logger) {
		l.Info("event",
			"password", "hunter2-hunter2", "refresh_token", "rt-abc", "Authorization", "Bearer eyJabc",
			"ciphertext", "c2VjcmV0", "api_key", "sk_live_x", "body", "hello there", "text", "your code is 123456",
			"email", "anna@example.com", "phone", "+1 555 010 0042", "to", "bob@example.com", "kind", "verify_email")
	})
	for _, leak := range []string{"hunter2", "rt-abc", "eyJabc", "c2VjcmV0", "sk_live_x", "hello there", "123456", "anna@example.com", "bob@example.com", "0042 "} {
		if strings.Contains(out, leak) {
			t.Errorf("the log still contains %q: %s", leak, out)
		}
	}
	for _, keep := range []string{"kind=verify_email", "a***@example.com", "b***@example.com", "***42"} {
		if !strings.Contains(out, keep) {
			t.Errorf("the log lost %q: %s", keep, out)
		}
	}
}

func TestGroupsAndPreAttachedFieldsAreRedactedToo(t *testing.T) {
	out := capture(t, func(l *slog.Logger) {
		l.With("session_token", "tok-123").Info("hi", slog.Group("req", "authorization", "Bearer zzz", "path", "/users/me"))
	})
	if strings.Contains(out, "tok-123") || strings.Contains(out, "Bearer zzz") {
		t.Errorf("leak: %s", out)
	}
	if !strings.Contains(out, "/users/me") {
		t.Errorf("harmless fields must survive: %s", out)
	}
}

func TestOrdinaryFieldsPassThrough(t *testing.T) {
	out := capture(t, func(l *slog.Logger) { l.Warn("slow", "route", "/chat", "ms", 120, "err", "timeout") })
	for _, want := range []string{"route=/chat", "ms=120", "err=timeout"} {
		if !strings.Contains(out, want) {
			t.Errorf("missing %q in %s", want, out)
		}
	}
}

// A database error can echo the row it refused, and a row is full of ids: a
// user id, a profile reference, the sender of an anonymous drink. An id is
// masked wherever a log line can carry one: the message, any level, an error,
// a stack trace, a structured value, a group. Only the keys that name an id on
// purpose keep it.
func TestIDsAreMaskedWhereverALogLineCanCarryOne(t *testing.T) {
	const id1 = "0b9d5b08-8f6e-4f4e-9d62-2f3c1d9a7e11"
	const id2 = "07feb3b5-c151-46ca-a58a-69ee3cf45cc8"
	const id3 = "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE"
	msg := "Key (from_id)=(" + id1 + ") is not present in table users"

	type structured struct{ Sender string }
	cases := map[string]func(l *slog.Logger){
		"an error":           func(l *slog.Logger) { l.Error("write failed", "err", errors.New(msg)) },
		"the word error":     func(l *slog.Logger) { l.Error("write failed", "error", errors.New(msg)) },
		"the message itself": func(l *slog.Logger) { l.Error("could not save drink from " + id1) },
		"debug level":        func(l *slog.Logger) { l.Debug("trace "+id1, "detail", msg) },
		"a stack trace": func(l *slog.Logger) {
			l.Error("panic", "stacktrace", "goroutine 1:\n  handler("+id1+")\n  db("+id2+")")
		},
		"any other key":        func(l *slog.Logger) { l.Warn("slow", "peer", id1, "route", "/x") },
		"a structured value":   func(l *slog.Logger) { l.Error("odd", "row", structured{Sender: id1}) },
		"a group":              func(l *slog.Logger) { l.Error("odd", slog.Group("req", "who", id1, slog.Group("inner", "match", id2))) },
		"a pre-attached field": func(l *slog.Logger) { l.With("owner", id3).Info("hi") },
	}
	for name, run := range cases {
		out := strings.ToLower(capture(t, run))
		for _, leak := range []string{id1, id2, id3} {
			if strings.Contains(out, strings.ToLower(leak)) || strings.Contains(out, strings.ToLower(leak[:8])) {
				t.Errorf("%s: an id is still in the log: %s", name, out)
			}
		}
	}

	// The error keeps its meaning, with the id marked.
	out := capture(t, func(l *slog.Logger) { l.Error("write failed", "err", errors.New(msg)) })
	if !strings.Contains(out, "[id]") || !strings.Contains(out, "is not present in table users") {
		t.Errorf("an error should keep its meaning and mark the id: %s", out)
	}
	// Ordinary lines are untouched.
	if out := capture(t, func(l *slog.Logger) { l.Info("up", "port", 8080, "route", "/healthz") }); !strings.Contains(out, "port=8080") || strings.Contains(out, "[id]") {
		t.Errorf("a line with no id must pass through: %s", out)
	}
	// The one key that names an id on purpose keeps it; a person's id does not.
	out = capture(t, func(l *slog.Logger) {
		l.Error("geo: purge failed", "checkin", id2)
		l.Error("x", "user", id1)
	})
	if !strings.Contains(out, id2) {
		t.Errorf("checkin names an id on purpose and must keep it: %s", out)
	}
	if strings.Contains(out, id1) {
		t.Errorf("a person's id under the key user must be masked: %s", out)
	}
}
