package users

import (
	"context"
	"time"
)

const (
	// VisitsKeepDays is how long a visit is kept; the retention subject
	// profile_visits deletes older ones, and the list never shows them sooner.
	VisitsKeepDays = 14
	maxVisitors    = 100
)

// visitedLabel says how recently a visit was, in three steps and never a time.
func visitedLabel(now, at time.Time) string {
	switch age := now.Sub(at); {
	case age < 24*time.Hour: // includes a clock a little ahead of ours
		return "today"
	case age < 7*24*time.Hour:
		return "week"
	}
	return "earlier"
}

// recordVisit notes that viewer opened the profile with this public reference.
// It is recorded only when both people chose to show visits and both are shown
// in full (Open mode, not Invisible), so nothing is kept about an anonymous
// member in either role and nothing about someone who never agreed. The
// decision and the write are one statement. A failure is ignored: a visit is a
// nicety and must never break opening a profile.
func (s *Service) recordVisit(ctx context.Context, viewerID, ref string) {
	_, _ = s.db.Exec(ctx, `
		INSERT INTO profile_visits (viewer_id, target_id, last_visit_at)
		SELECT v.user_id, t.user_id, NOW()
		  FROM profiles v, profiles t
		 WHERE v.user_id = $1::uuid AND v.show_visits AND v.mode = 'open' AND NOT v.invisible
		   AND t.public_ref = $2::uuid AND t.user_id <> v.user_id
		   AND t.show_visits AND t.mode = 'open' AND NOT t.invisible
		ON CONFLICT (viewer_id, target_id) DO UPDATE SET last_visit_at = NOW()`, viewerID, ref)
}

// VisitorCard is a profile card with how recently that person visited.
type VisitorCard struct {
	PublicProfile
	Visited string `json:"visited"`
}

// Visitors lists who opened the member's profile in the last 14 days, newest
// first. The member must have chosen to show visits themself (enabled is false
// otherwise, and the list empty), and only visitors who still show visits, are
// still shown in full, and are not blocked or banned are listed: a visitor who
// went Incognito since would be unmasked by appearing here.
func (s *Service) Visitors(ctx context.Context, userID string) (enabled bool, out []VisitorCard, err error) {
	if err := s.db.QueryRow(ctx, `SELECT show_visits FROM profiles WHERE user_id = $1`, userID).Scan(&enabled); err != nil {
		return false, nil, err
	}
	out = []VisitorCard{}
	if !enabled {
		return false, out, nil
	}
	rows, err := s.db.Query(ctx, `
		SELECT v.viewer_id::text, v.last_visit_at
		  FROM profile_visits v JOIN profiles p ON p.user_id = v.viewer_id
		 WHERE v.target_id = $1::uuid AND v.last_visit_at > NOW() - make_interval(days => $2)
		   AND p.show_visits AND p.mode = 'open' AND NOT p.invisible
		 ORDER BY v.last_visit_at DESC LIMIT $3`, userID, VisitsKeepDays, maxVisitors)
	if err != nil {
		return enabled, nil, err
	}
	var ids []string
	at := map[string]time.Time{}
	for rows.Next() {
		var id string
		var t time.Time
		if err := rows.Scan(&id, &t); err != nil {
			rows.Close()
			return enabled, nil, err
		}
		ids = append(ids, id)
		at[id] = t
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return enabled, nil, err
	}
	if len(ids) == 0 {
		return enabled, out, nil
	}
	cards, err := s.Cards(ctx, userID, ids, "")
	if err != nil {
		return enabled, nil, err
	}
	now := s.now()
	for _, id := range ids { // keep the newest-first order
		if c, ok := cards[id]; ok && !c.Anonymous { // blocked and banned people are not in cards
			out = append(out, VisitorCard{PublicProfile: c, Visited: visitedLabel(now, at[id])})
		}
	}
	return enabled, out, nil
}

// SetShowVisits is the member's choice to show visits: to be recorded when they
// open a profile, and to see who opened theirs. Turning it off deletes the
// visits recorded about them.
func (s *Service) SetShowVisits(ctx context.Context, userID string, show bool) (*OwnProfile, error) {
	if _, err := s.db.Exec(ctx, `UPDATE profiles SET show_visits = $1 WHERE user_id = $2`, show, userID); err != nil {
		return nil, err
	}
	if !show {
		if _, err := s.db.Exec(ctx, `DELETE FROM profile_visits WHERE viewer_id = $1`, userID); err != nil {
			return nil, err
		}
	}
	return s.GetMe(ctx, userID)
}
