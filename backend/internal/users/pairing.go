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

// PairingCard is how a Random pairing partner is shown while they are still
// anonymous. The reference is replaced by the pairing's alias, and the card
// keeps only the interest tags (something to talk about). Intro, status,
// distance, lifestyle answers, quiz percentage and badges are all dropped: any
// of them, set beside the same fields on a nearby card, would re-identify the
// stranger without needing the reference, and a ten-minute chat does not need
// them. Once both people have revealed there is nothing left to hide and the
// card is returned as it is.
func PairingCard(c PublicProfile, matchID string) PublicProfile {
	if !c.Anonymous {
		return c
	}
	return PublicProfile{
		Ref:       PairingAliasPrefix + matchID,
		Anonymous: true,
		Mode:      c.Mode,
		Tags:      c.Tags,
	}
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
