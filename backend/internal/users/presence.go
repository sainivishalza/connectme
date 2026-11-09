package users

import (
	"context"
	"time"

	"github.com/redis/go-redis/v9"
)

// The two steps in which the app says how recently someone was active.
const (
	ActiveToday = "today"
	ActiveWeek  = "week"
)

// activeLabel turns a last-seen time into one of two coarse labels, or "" when
// it was a week or more ago or never. Never a time: an exact "last seen" lets
// one person follow another around.
func activeLabel(now, seen time.Time) string {
	if seen.IsZero() {
		return ""
	}
	switch age := now.Sub(seen); {
	case age < 24*time.Hour: // includes a clock a little ahead of ours
		return ActiveToday
	case age < 7*24*time.Hour:
		return ActiveWeek
	}
	return ""
}

// attachPresence sets Active on the non-anonymous profiles in ps whose owner
// shares it, but only for a viewer who shares theirs: hiding yours also hides
// everyone else's. Anonymous cards never get it. A failure leaves the cards
// without it; it must never break a list.
func (s *Service) attachPresence(ctx context.Context, viewerID string, ps []PublicProfile) {
	var refs []string
	idx := map[string][]int{}
	for i, p := range ps {
		if !p.Anonymous {
			refs = append(refs, p.Ref)
			idx[p.Ref] = append(idx[p.Ref], i)
		}
	}
	if len(refs) == 0 {
		return
	}
	var viewerShows bool
	if err := s.db.QueryRow(ctx, `SELECT show_last_seen FROM profiles WHERE user_id = $1`, viewerID).Scan(&viewerShows); err != nil || !viewerShows {
		return
	}
	rows, err := s.db.Query(ctx, `
		SELECT public_ref::text, last_seen_at FROM profiles
		 WHERE public_ref = ANY($1::uuid[]) AND user_id <> $2 AND show_last_seen AND last_seen_at IS NOT NULL`, refs, viewerID)
	if err != nil {
		return
	}
	defer rows.Close()
	now := s.now()
	for rows.Next() {
		var ref string
		var seen time.Time
		if rows.Scan(&ref, &seen) != nil {
			continue
		}
		for _, i := range idx[ref] {
			ps[i].Active = activeLabel(now, seen)
		}
	}
}

// SetShowLastSeen is the member's choice to show, and to see, when people were
// last active.
func (s *Service) SetShowLastSeen(ctx context.Context, userID string, show bool) (*OwnProfile, error) {
	if _, err := s.db.Exec(ctx, `UPDATE profiles SET show_last_seen = $1 WHERE user_id = $2`, show, userID); err != nil {
		return nil, err
	}
	return s.GetMe(ctx, userID)
}

// TouchSeen records that the member is using the app now.
func (s *Service) TouchSeen(ctx context.Context, userID string) error {
	_, err := s.db.Exec(ctx, `UPDATE profiles SET last_seen_at = NOW() WHERE user_id = $1`, userID)
	return err
}

// seenEvery is the most often a member's activity is written to the database.
const seenEvery = 5 * time.Minute

// SeenHook returns the function the auth middleware calls for every accepted
// request. One Redis lookup decides whether five minutes have passed; only then
// is the database written, so activity costs one cheap call per request. It
// never fails the request: if the write fails the lookup is cleared so the
// next request tries again.
func (s *Service) SeenHook(rdb redis.Cmdable) func(context.Context, string) {
	return func(ctx context.Context, userID string) {
		ctx, cancel := context.WithTimeout(ctx, time.Second)
		defer cancel()
		key := "seen:" + userID
		if first, err := rdb.SetNX(ctx, key, 1, seenEvery).Result(); err != nil || !first {
			return
		}
		if err := s.TouchSeen(ctx, userID); err != nil {
			rdb.Del(ctx, key)
		}
	}
}
