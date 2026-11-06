package moderation

import (
	"context"
	"errors"
	"time"

	"connectme/internal/users"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// ActResolveDrink is a moderator learning who sent an anonymous drink.
const ActResolveDrink = "resolve_drink_sender"

// DrinkSender is what staff learn about a drink: who sent it (as a profile
// reference they can open with ViewUser), when, and at which hotel.
type DrinkSender struct {
	DrinkID   string    `json:"drink_id"`
	SenderRef string    `json:"sender_ref"`
	HotelID   string    `json:"hotel_id"`
	CreatedAt time.Time `json:"created_at"`
}

// ResolveDrinkSender turns the opaque id a recipient reports into the sender.
// Recipients are never given a sender identifier, so a report about a drink
// carries only this id. Resolving is recorded in the staff audit log against
// the sender, and if it cannot be recorded nothing is returned.
func (s *Service) ResolveDrinkSender(ctx context.Context, a Actor, drinkID string) (*DrinkSender, error) {
	if _, err := uuid.Parse(drinkID); err != nil {
		return nil, ErrNotFound
	}
	var d DrinkSender
	var senderID string
	err := s.db.QueryRow(ctx, `
		SELECT d.id::text, d.from_id::text, p.public_ref::text, COALESCE(d.hotel_id::text, ''), d.created_at
		  FROM hotel_drinks d
		  JOIN profiles p ON p.user_id = d.from_id
		 WHERE d.id = $1::uuid`, drinkID).Scan(&d.DrinkID, &senderID, &d.SenderRef, &d.HotelID, &d.CreatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	if err := s.audit(ctx, a, ActResolveDrink, senderID, "", map[string]any{"drink_id": d.DrinkID}); err != nil {
		return nil, err
	}
	return &d, nil
}

// ReportDrink is how the person a drink was sent to reports it. They never
// learn who sent it: the server finds the sender, files an ordinary report
// against them (kind "drink", with the drink's id), and the report is what
// survives when the drink's own record is eventually deleted. A drink can be
// reported while its sender's stay lasts, and for DrinkRecordRetention after
// it ends. Reporting twice is a no-op. Anyone but the recipient gets
// ErrNotFound, whether the drink exists or not.
func (s *Service) ReportDrink(ctx context.Context, userID, drinkID, reason string) error {
	if !reasons[reason] {
		return users.ValidationError{Msg: "unknown reason"}
	}
	if _, err := uuid.Parse(drinkID); err != nil {
		return ErrNotFound
	}
	var sender string
	err := s.db.QueryRow(ctx, `
		SELECT from_id::text FROM hotel_drinks
		 WHERE id = $1::uuid AND to_id = $2::uuid AND (checkin_id IS NOT NULL OR kept_until > NOW())`, drinkID, userID).Scan(&sender)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrNotFound
	}
	if err != nil {
		return err
	}
	_, err = s.db.Exec(ctx, `
		INSERT INTO reports (reporter_id, reported_id, reason, details, evidence, ref_kind, ref_id)
		SELECT $1::uuid, $2::uuid, $3, '', '[]'::jsonb, 'drink', $4::uuid
		 WHERE NOT EXISTS (SELECT 1 FROM reports WHERE reporter_id = $1::uuid AND ref_kind = 'drink' AND ref_id = $4::uuid)`,
		userID, sender, reason, drinkID)
	return err
}
