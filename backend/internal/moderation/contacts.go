package moderation

import (
	"context"
	"errors"
	"net/http"
	"time"

	"connectme/internal/contacts"
	"connectme/pkg/middleware"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// maxContacts bounds one member's list.
const maxContacts = 500

// BlockedContact is one entry: what was named is kept only as a masked hint.
type BlockedContact struct {
	ID        string    `json:"id"`
	Hint      string    `json:"hint"`
	CreatedAt time.Time `json:"created_at"`
}

var errContactListFull = errors.New("your list is full")

// AddContact records the entry and blocks whoever has it now. It reports
// nothing about whether anyone does.
func (s *Service) AddContact(ctx context.Context, userID, raw string) error {
	h, hint, err := contacts.Parse(raw)
	if err != nil {
		return err
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx) //nolint:errcheck
	var n int
	if err := tx.QueryRow(ctx, `SELECT COUNT(*) FROM blocked_contacts WHERE user_id=$1::uuid`, userID).Scan(&n); err != nil {
		return err
	}
	if n >= maxContacts {
		return errContactListFull
	}
	if _, err := tx.Exec(ctx, `INSERT INTO blocked_contacts (user_id, contact_hash, hint) VALUES ($1::uuid,$2,$3)
		ON CONFLICT (user_id, contact_hash) DO NOTHING`, userID, h, hint); err != nil {
		return err
	}
	found, err := contacts.Matching(ctx, tx, userID, h)
	if err != nil {
		return err
	}
	for _, target := range found {
		if err := blockIn(ctx, tx, userID, target, true); err != nil {
			return err
		}
	}
	return tx.Commit(ctx)
}

// Contacts lists the member's own entries, newest first.
func (s *Service) Contacts(ctx context.Context, userID string) ([]BlockedContact, error) {
	rows, err := s.db.Query(ctx, `SELECT id::text, hint, created_at FROM blocked_contacts
		WHERE user_id=$1::uuid ORDER BY created_at DESC, id`, userID)
	if err != nil {
		return nil, err
	}
	out := []BlockedContact{}
	var c BlockedContact
	_, err = pgx.ForEachRow(rows, []any{&c.ID, &c.Hint, &c.CreatedAt}, func() error {
		out = append(out, c)
		return nil
	})
	return out, err
}

// RemoveContact deletes an entry and lifts the block it made, unless another
// entry still names the same person.
func (s *Service) RemoveContact(ctx context.Context, userID, id string) error {
	if _, err := uuid.Parse(id); err != nil {
		return ErrNotFound
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx) //nolint:errcheck
	var h string
	err = tx.QueryRow(ctx, `DELETE FROM blocked_contacts WHERE id=$1::uuid AND user_id=$2::uuid RETURNING contact_hash`, id, userID).Scan(&h)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrNotFound
	}
	if err != nil {
		return err
	}
	found, err := contacts.Matching(ctx, tx, userID, h)
	if err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `DELETE FROM blocks WHERE blocker_id=$1::uuid AND from_contact AND blocked_id = ANY($2::uuid[])`, userID, found); err != nil {
		return err
	}
	// Someone named twice (email and phone) stays blocked while one entry is left.
	rest, err := tx.Query(ctx, `SELECT contact_hash FROM blocked_contacts WHERE user_id=$1::uuid`, userID)
	if err != nil {
		return err
	}
	hashes, err := pgx.CollectRows(rest, pgx.RowTo[string])
	if err != nil {
		return err
	}
	for _, other := range hashes {
		still, err := contacts.Matching(ctx, tx, userID, other)
		if err != nil {
			return err
		}
		for _, target := range still {
			if err := blockIn(ctx, tx, userID, target, true); err != nil {
				return err
			}
		}
	}
	return tx.Commit(ctx)
}

func (h *Handler) addContact(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Contact string `json:"contact"`
	}
	if !decode(w, r, &req) {
		return
	}
	err := h.svc.AddContact(r.Context(), middleware.UserID(r.Context()), req.Contact)
	switch {
	case errors.Is(err, contacts.ErrInvalid), errors.Is(err, errContactListFull):
		middleware.WriteError(w, http.StatusUnprocessableEntity, err.Error())
	case err != nil:
		fail(w, err)
	default:
		w.WriteHeader(http.StatusNoContent)
	}
}

func (h *Handler) listContacts(w http.ResponseWriter, r *http.Request) {
	list, err := h.svc.Contacts(r.Context(), middleware.UserID(r.Context()))
	if err != nil {
		fail(w, err)
		return
	}
	middleware.WriteJSON(w, http.StatusOK, map[string]any{"contacts": list})
}

func (h *Handler) removeContact(w http.ResponseWriter, r *http.Request) {
	if err := h.svc.RemoveContact(r.Context(), middleware.UserID(r.Context()), chi.URLParam(r, "id")); err != nil {
		fail(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
