package retention

import (
	"context"

	"github.com/jackc/pgx/v5/pgxpool"
)

type dbLedger struct{ db *pgxpool.Pool }

// NewDBLedger records each result in retention_runs.
func NewDBLedger(db *pgxpool.Pool) Ledger { return dbLedger{db} }

// maxErrorLen keeps a database error from becoming a data store of its own.
const maxErrorLen = 200

func (l dbLedger) Record(ctx context.Context, r Result) error {
	msg := ""
	if r.Err != nil {
		msg = r.Err.Error()
		if len(msg) > maxErrorLen {
			msg = msg[:maxErrorLen]
		}
	}
	_, err := l.db.Exec(ctx,
		`INSERT INTO retention_runs (subject, deleted, held, took_ms, error) VALUES ($1, $2, $3, $4, $5)`,
		r.Subject, r.Deleted, r.Held, int(r.Took.Milliseconds()), msg)
	return err
}
