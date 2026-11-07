package users

import (
	"context"
	"errors"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// PairingAliasPrefix starts the stand-in reference a Random pairing partner is
// given. A profile's own reference is the same value in the nearby feed, in a
// match and in the hotel feed, so handing it out for a stranger from the random
// queue would let anyone compare it with the anonymous cards around them and
// learn which one the stranger is. The alias names the pairing, not the profile.
const PairingAliasPrefix = "pairing:"

// sharedTags returns the tags in both lists, in the order of theirs. It is
// never nil, so the card always carries a tags array.
func sharedTags(theirs, mine []string) []string {
	have := make(map[string]bool, len(mine))
	for _, t := range mine {
		have[strings.ToLower(strings.TrimSpace(t))] = true
	}
	out := []string{}
	for _, t := range theirs {
		if have[strings.ToLower(strings.TrimSpace(t))] {
			out = append(out, t)
		}
	}
	return out
}

// TagsOf returns a member's own interest tags.
func (s *Service) TagsOf(ctx context.Context, userID string) ([]string, error) {
	var tags []string
	err := s.db.QueryRow(ctx, `SELECT tags FROM profiles WHERE user_id=$1::uuid`, userID).Scan(&tags)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	return tags, err
}

// ResolvePairing maps a pairing alias to the other person in that pairing. ok
// is false when ref is not an alias at all, so callers can fall back to a
// profile reference. The caller must be one of the two people in a Random
// pairing; anyone else gets ErrNotFound, exactly as for an unknown alias.
func (s *Service) ResolvePairing(ctx context.Context, viewerID, ref string) (id string, ok bool, err error) {
	rest, isAlias := strings.CutPrefix(ref, PairingAliasPrefix)
	if !isAlias {
		return "", false, nil
	}
	if _, perr := uuid.Parse(rest); perr != nil {
		return "", true, ErrNotFound
	}
	err = s.db.QueryRow(ctx, `
		SELECT CASE WHEN user1_id=$2::uuid THEN user2_id ELSE user1_id END::text
		  FROM matches
		 WHERE id=$1::uuid AND origin='random' AND ($2::uuid IN (user1_id, user2_id))`, rest, viewerID).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", true, ErrNotFound
	}
	return id, true, err
}
