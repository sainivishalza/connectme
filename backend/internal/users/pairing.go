package users

import (
	"context"
	"errors"
	"strconv"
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

// PairingCard is how a Random pairing partner is shown to one viewer while
// the partner is still anonymous. The reference is replaced by the pairing's
// alias, and the card keeps only the interests the two people share (something
// to talk about, and nothing about the stranger that the viewer did not already
// have in common). Intro, status, distance, lifestyle answers, quiz percentage
// and badges are all dropped: any of them, set beside the same fields on a
// nearby card, would re-identify the stranger without needing the reference,
// and a ten-minute chat does not need them. The card is per viewer: the same
// stranger shows two different people two different tag lists. Once both have
// revealed there is nothing left to hide and the card is returned as it is.
func PairingCard(c PublicProfile, matchID string, viewerTags []string) PublicProfile {
	if !c.Anonymous {
		return c
	}
	return PublicProfile{
		Ref:       PairingAliasPrefix + matchID,
		Anonymous: true,
		Mode:      c.Mode,
		Tags:      sharedTags(c.Tags, viewerTags),
	}
}

// OtherGroupMemberCard is how an anonymous member of a group the viewer is not
// in (the other side of a group match, or a group met while browsing) is shown:
// as an anonymous member, by an alias scoped to that group, with nothing that
// could find their nearby card. The group card only needs their name or
// "Anonymous". Members of the viewer's own group keep their cards.
func OtherGroupMemberCard(c PublicProfile, groupID string, n int) PublicProfile {
	if !c.Anonymous {
		return c
	}
	return PublicProfile{
		Ref:       "member:" + groupID + ":" + strconv.Itoa(n),
		Anonymous: true,
		Mode:      c.Mode,
		Tags:      []string{},
	}
}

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
