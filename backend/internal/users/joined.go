package users

import (
	"context"
	"time"
)

// joinedLabel is when someone joined, to the month ("2026-11"), or "" if unknown.
// Never the day or the time: the exact moment an account was made is a way to
// link it to other things.
func joinedLabel(created time.Time) string {
	if created.IsZero() {
		return ""
	}
	return created.UTC().Format("2006-01")
}

// attachJoined sets Joined on the non-anonymous profiles in ps whose owner
// shows it. Anonymous cards never get it. A failure leaves the cards without
// it; it must never break a list.
func (s *Service) attachJoined(ctx context.Context, ps []PublicProfile) {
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
	rows, err := s.db.Query(ctx, `
		SELECT p.public_ref::text, u.created_at FROM profiles p JOIN users u ON u.id = p.user_id
		 WHERE p.public_ref = ANY($1::uuid[]) AND p.show_joined`, refs)
	if err != nil {
		return
	}
	defer rows.Close()
	for rows.Next() {
		var ref string
		var created time.Time
		if rows.Scan(&ref, &created) != nil {
			continue
		}
		for _, i := range idx[ref] {
			ps[i].Joined = joinedLabel(created)
		}
	}
}

// SetShowJoined is the member's choice to show the month they joined.
func (s *Service) SetShowJoined(ctx context.Context, userID string, show bool) (*OwnProfile, error) {
	if _, err := s.db.Exec(ctx, `UPDATE profiles SET show_joined = $1 WHERE user_id = $2`, show, userID); err != nil {
		return nil, err
	}
	return s.GetMe(ctx, userID)
}
