package users

import (
	"context"
	"errors"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// ResolvePick maps a daily-pick alias ("pick:<id>") to the member it names, for
// the viewer it was made for. ok is false when ref is not a pick alias at all.
// Anyone but that viewer gets ErrNotFound, exactly as for an unknown alias.
// Old picks still resolve until the retention job deletes them, because a
// member must be able to report or block whoever they were shown.
func (s *Service) ResolvePick(ctx context.Context, viewerID, ref string) (id string, ok bool, err error) {
	rest, isAlias := strings.CutPrefix(ref, PickAliasPrefix)
	if !isAlias {
		return "", false, nil
	}
	if _, perr := uuid.Parse(rest); perr != nil {
		return "", true, ErrNotFound
	}
	err = s.db.QueryRow(ctx, `SELECT target_id::text FROM daily_picks WHERE id = $1::uuid AND viewer_id = $2::uuid`, rest, viewerID).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", true, ErrNotFound
	}
	return id, true, err
}
