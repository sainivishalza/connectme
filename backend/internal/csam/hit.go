package csam

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"log/slog"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// RecordHit handles a positive match. It never receives or stores the image
// bytes beyond hashing them: it writes a csam_hits record (who, what hash,
// when, the provider's reference), suspends the account, ends its sessions,
// opens a report so the admins who may read the trail are alerted, and hands the
// hit to the configured Reporter to be filed. Nothing is deleted. A hit with no
// filing reference stays visibly unfiled (csam_hits.filed_at is null). Legal
// counsel decides reporting and retention (docs/CSAM_RUNBOOK.md).
// SessionRevoker ends every session of a user (satisfied by *auth.TokenStore).
type SessionRevoker interface {
	RevokeAllForUser(ctx context.Context, userID string) error
}

func RecordHit(ctx context.Context, db *pgxpool.Pool, revoker SessionRevoker, image []byte, v Verdict, meta ScanMeta) error {
	sum := sha256.Sum256(image)
	hash := hex.EncodeToString(sum[:])
	tx, err := db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx) //nolint:errcheck
	var hitID string
	if err := tx.QueryRow(ctx, `
		INSERT INTO csam_hits (user_id, content_sha256, source, provider_ref)
		VALUES ($1::uuid, $2, $3, $4) RETURNING id::text`, meta.UserID, hash, meta.Source, v.Reference).Scan(&hitID); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `UPDATE users SET is_banned = TRUE, updated_at = NOW() WHERE id = $1::uuid`, meta.UserID); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO reports (reporter_id, reported_id, reason, details)
		VALUES (NULL, $1::uuid, 'csam_hit', $2)`, meta.UserID, meta.Source+": scanner match, account suspended"); err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return err
	}
	// The log names the record, not the person. The member's id lives in the
	// csam_hits row and the staff report, which are the controlled copies; a log
	// line is free text that travels and is kept by whatever collects logs.
	slog.Error("csam: match recorded, account suspended", "hit", hitID, "source", meta.Source)
	// The ban is committed; now end the sessions so tokens issued earlier stop
	// working at once instead of when they expire.
	var failed error
	if revoker != nil {
		if err := revoker.RevokeAllForUser(ctx, meta.UserID); err != nil {
			slog.Error("csam: could not revoke sessions after a match", "hit", hitID, "err", err)
			failed = err
		}
	}
	if err := file(ctx, db, hitID, hash, v, meta); err != nil {
		failed = errors.Join(failed, err)
	}
	return failed
}

// file hands a recorded hit to the Reporter. A reference back marks the hit
// filed; no reference leaves it unfiled and says so, loudly, by record id.
func file(ctx context.Context, db *pgxpool.Pool, hitID, hash string, v Verdict, meta ScanMeta) error {
	ref, err := reporter().File(ctx, Filing{HitID: hitID, UserID: meta.UserID, Source: meta.Source, ContentSHA256: hash, ProviderRef: v.Reference, At: time.Now().UTC()})
	if err != nil {
		slog.Error("csam: filing failed; the hit stays recorded and unfiled", "hit", hitID, "err", err)
		return err
	}
	if ref == "" {
		slog.Error("csam: hit recorded but NOT filed with any authority (no filing adapter)", "hit", hitID)
		return nil
	}
	if _, err := db.Exec(ctx, `UPDATE csam_hits SET filed_at = NOW(), filing_ref = $2 WHERE id = $1::uuid AND filed_at IS NULL`, hitID, ref); err != nil {
		slog.Error("csam: filed, but could not record the filing reference", "hit", hitID, "err", err)
		return err
	}
	return nil
}
