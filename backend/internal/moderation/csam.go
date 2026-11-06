package moderation

import (
	"context"
	"errors"
	"strings"
	"time"
	"unicode/utf8"

	"connectme/internal/users"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// The CSAM trail is a legal surface. Its records are readable only through these
// routes, which need the csam:view permission (admins only), and every read is
// written to the staff audit log. The table itself is append-only (migration
// 078), and a hit puts a legal hold on the account.
const (
	ActViewCSAM        = "view_csam_hits"
	ActReleaseCSAMHold = "release_csam_hold"
)

// CSAMHit is one record of the trail as an authorised admin sees it. UserID is
// the raw member id on purpose: it is the chain of custody, and reading it is
// audited. There is never any image: none is stored.
type CSAMHit struct {
	ID             string     `json:"id"`
	UserID         string     `json:"user_id,omitempty"`
	Source         string     `json:"source"`
	ContentSHA256  string     `json:"content_sha256"`
	ProviderRef    string     `json:"provider_ref,omitempty"`
	CreatedAt      time.Time  `json:"created_at"`
	Filed          bool       `json:"filed"`
	FiledAt        *time.Time `json:"filed_at,omitempty"`
	FilingRef      string     `json:"filing_ref,omitempty"`
	HoldReleasedAt *time.Time `json:"hold_released_at,omitempty"`
	HoldReleaseRef string     `json:"hold_release_ref,omitempty"`
}

// CSAMHits lists the trail, newest first. The read is audited before anything is
// returned: if it cannot be recorded, nothing is shown.
func (s *Service) CSAMHits(ctx context.Context, a Actor, limit, offset int) ([]CSAMHit, error) {
	rows, err := s.db.Query(ctx, `
		SELECT id::text, COALESCE(user_id::text,''), source, content_sha256, provider_ref, created_at,
		       filed_at, filing_ref, hold_released_at, hold_release_ref
		  FROM csam_hits ORDER BY created_at DESC LIMIT $1 OFFSET $2`, limit, offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []CSAMHit{}
	for rows.Next() {
		var h CSAMHit
		if err := rows.Scan(&h.ID, &h.UserID, &h.Source, &h.ContentSHA256, &h.ProviderRef, &h.CreatedAt,
			&h.FiledAt, &h.FilingRef, &h.HoldReleasedAt, &h.HoldReleaseRef); err != nil {
			return nil, err
		}
		h.Filed = h.FiledAt != nil
		out = append(out, h)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	if err := s.audit(ctx, a, ActViewCSAM, "", "", map[string]any{"limit": limit, "offset": offset, "rows": len(out)}); err != nil {
		return nil, err
	}
	return out, nil
}

// ReleaseCSAMHold lifts the legal hold on one hit's account, once, on counsel's
// say-so. The counsel reference is required and recorded; the release is audited
// first, so a release can never happen unrecorded. Releasing does not delete
// anything: it only allows the account to be erased later.
func (s *Service) ReleaseCSAMHold(ctx context.Context, a Actor, hitID, counselRef string) error {
	if _, err := uuid.Parse(hitID); err != nil {
		return ErrNotFound
	}
	counselRef = strings.TrimSpace(counselRef)
	if n := utf8.RuneCountInString(counselRef); n < 8 || n > 200 {
		return users.ValidationError{Msg: "a counsel reference of 8 to 200 characters is required"}
	}
	var userID string
	err := s.db.QueryRow(ctx, `SELECT COALESCE(user_id::text,'') FROM csam_hits WHERE id=$1::uuid AND hold_released_at IS NULL`, hitID).Scan(&userID)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrNotFound
	}
	if err != nil {
		return err
	}
	if err := s.audit(ctx, a, ActReleaseCSAMHold, userID, "", map[string]any{"hit": hitID, "counsel_ref": counselRef}); err != nil {
		return err
	}
	tag, err := s.db.Exec(ctx, `
		UPDATE csam_hits SET hold_released_at = NOW(), hold_released_by = $2::uuid, hold_release_ref = $3
		 WHERE id=$1::uuid AND hold_released_at IS NULL`, hitID, a.ID, counselRef)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrNotFound
	}
	return nil
}
