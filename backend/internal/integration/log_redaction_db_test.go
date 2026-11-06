package integration

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"strings"
	"testing"

	"connectme/pkg/logredact"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
)

// The unit tests build their errors by hand. This one uses what the real
// database driver returns: an actual foreign-key violation from Postgres, whose
// detail echoes the row's ids, logged every way a careless line could log it.
func TestRealDatabaseErrorsAreMaskedInLogs(t *testing.T) {
	e := setup(t)
	checkin, from, to := uuid.NewString(), uuid.NewString(), uuid.NewString()
	_, err := e.db.Exec(context.Background(),
		`INSERT INTO hotel_drinks (checkin_id, from_id, to_id) VALUES ($1::uuid,$2::uuid,$3::uuid)`, checkin, from, to)
	var pgErr *pgconn.PgError
	if !errors.As(err, &pgErr) {
		t.Fatalf("expected a real Postgres error, got %v", err)
	}
	if !strings.Contains(pgErr.Detail, checkin) && !strings.Contains(pgErr.Detail, from) {
		t.Fatalf("the sample should echo the row's ids, so the test means something: %q", pgErr.Detail)
	}

	var text, js bytes.Buffer
	for name, l := range map[string]*slog.Logger{
		"text": slog.New(logredact.Wrap(slog.NewTextHandler(&text, &slog.HandlerOptions{Level: slog.LevelDebug}))),
		"json": slog.New(logredact.Wrap(slog.NewJSONHandler(&js, &slog.HandlerOptions{Level: slog.LevelDebug}))),
	} {
		l.Error("insert drink failed: "+pgErr.Detail, "err", err, "detail", pgErr.Detail, "pg", pgErr)
		l.Debug("drink", "cause", errors.Join(err, errors.New(pgErr.Detail)), "where", pgErr.Where)
		l.Error("wrapped", "error", errors.New("save: "+pgErr.Message+" / "+pgErr.Detail))
		_ = name
	}
	out := strings.ToLower(text.String() + js.String())
	for what, id := range map[string]string{"checkin id": checkin, "sender id": from, "recipient id": to} {
		if strings.Contains(out, id) {
			t.Errorf("a real database error leaks the %s into the log: %s", what, out)
		}
	}
	if !strings.Contains(out, "violates foreign key constraint") {
		t.Errorf("the log should still say what went wrong: %s", out)
	}
}
