package moderation

import (
	"context"
	"errors"
	"time"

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
		SELECT d.id::text, d.from_id::text, p.public_ref::text, c.hotel_id::text, d.created_at
		  FROM hotel_drinks d
		  JOIN hotel_checkins c ON c.id = d.checkin_id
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
