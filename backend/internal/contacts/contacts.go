// Package contacts turns "never show me this person", given as an email address
// or a phone number, into ordinary blocks, so every surface that already honours
// a block honours this too.
package contacts

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"strings"
	"unicode"

	"connectme/pkg/utils"

	"github.com/jackc/pgx/v5"
)

// ErrInvalid means the text is neither an email address nor a phone number.
var ErrInvalid = errors.New("enter an email address or a phone number with its country code")

// The SQL below hashes an account's own email (lowercased) and phone digits, as
// Parse does for what a member types. It is written out twice, not joined, so
// no statement is ever built from strings.

func hash(s string) string {
	h := sha256.Sum256([]byte(s))
	return hex.EncodeToString(h[:])
}

// Parse normalises what a member typed into the stored hash and a masked hint.
func Parse(raw string) (contactHash, hint string, err error) {
	v := strings.ToLower(strings.TrimSpace(raw))
	if len(v) > 254 {
		return "", "", ErrInvalid
	}
	if at := strings.LastIndexByte(v, '@'); at >= 0 {
		if at == 0 || !strings.Contains(v[at+1:], ".") || strings.ContainsFunc(v, unicode.IsSpace) {
			return "", "", ErrInvalid
		}
		return hash(v), utils.MaskEmail(v), nil
	}
	var digits strings.Builder
	for _, r := range v {
		switch {
		case r >= '0' && r <= '9':
			digits.WriteRune(r)
		case !strings.ContainsRune("+-() .", r):
			return "", "", ErrInvalid
		}
	}
	d := digits.String()
	if len(d) < 7 || len(d) > 15 {
		return "", "", ErrInvalid
	}
	return hash(d), utils.MaskPhone(d), nil
}

// ApplyToNewAccount blocks a fresh account for everyone who had named it.
func ApplyToNewAccount(ctx context.Context, tx pgx.Tx, userID string) error {
	_, err := tx.Exec(ctx, `
		INSERT INTO blocks (blocker_id, blocked_id, from_contact)
		SELECT c.user_id, u.id, TRUE
		  FROM users u JOIN blocked_contacts c ON c.contact_hash IN (
		       encode(sha256(convert_to(lower(u.email), 'UTF8')), 'hex'),
		       encode(sha256(convert_to(regexp_replace(COALESCE(u.phone, ''), '\D', '', 'g'), 'UTF8')), 'hex'))
		 WHERE u.id = $1::uuid AND c.user_id <> u.id
		ON CONFLICT DO NOTHING`, userID)
	return err
}

// Matching returns the existing accounts that carry the contact, except self.
func Matching(ctx context.Context, tx pgx.Tx, self, contactHash string) ([]string, error) {
	rows, err := tx.Query(ctx, `
		SELECT u.id::text FROM users u
		 WHERE u.id <> $1::uuid AND $2 IN (
		       encode(sha256(convert_to(lower(u.email), 'UTF8')), 'hex'),
		       encode(sha256(convert_to(regexp_replace(COALESCE(u.phone, ''), '\D', '', 'g'), 'UTF8')), 'hex'))`, self, contactHash)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[string])
}
