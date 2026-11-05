// Package analytics records the paywall and purchase steps members take in the
// app (a paywall was shown, a plan was picked), first-party, with no free text.
//
// What can be written is fixed here: an event name from a short list, the
// screen it happened on from a short list, and a plan or pack id. Anything else
// is refused, so a message, a profile detail or a location cannot be smuggled in.
// Collection sits behind the "analytics" admin switch, which ships off.
package analytics

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"regexp"
	"time"

	"connectme/pkg/middleware"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

// events are the steps the app may report.
var events = map[string]bool{
	"paywall_viewed":   true, // an offer was shown
	"plan_selected":    true, // the member chose a plan (item = plan id)
	"pack_selected":    true, // the member chose a coin pack (item = pack id)
	"upsell_dismissed": true, // the member closed an offer without buying
}

// sources are the places an offer can appear.
var sources = map[string]bool{
	"like_limit": true, "likes_you": true, "plan_screen": true, "coin_shop": true,
	"gift_shop": true, "boost": true, "profile": true,
}

var itemRe = regexp.MustCompile(`^[a-z0-9_]{1,32}$`)

// ValidationError is a rejected event.
type ValidationError struct{ Msg string }

func (e ValidationError) Error() string { return e.Msg }

// Event is what the app reports.
type Event struct {
	Name   string `json:"name"`
	Source string `json:"source"`
	Item   string `json:"item"`
}

// Check reports whether an event only uses the allowed values.
func Check(e Event) error {
	if !events[e.Name] {
		return ValidationError{"unknown event"}
	}
	if e.Source != "" && !sources[e.Source] {
		return ValidationError{"unknown source"}
	}
	if e.Item != "" && !itemRe.MatchString(e.Item) {
		return ValidationError{"invalid item"}
	}
	return nil
}

type Service struct{ db *pgxpool.Pool }

func NewService(db *pgxpool.Pool) *Service { return &Service{db: db} }

// Record stores one event for a member.
func (s *Service) Record(ctx context.Context, userID string, e Event) error {
	if err := Check(e); err != nil {
		return err
	}
	_, err := s.db.Exec(ctx,
		`INSERT INTO analytics_events (user_id, name, source, item) VALUES ($1::uuid,$2,$3,$4)`,
		userID, e.Name, e.Source, e.Item)
	return err
}

type Handler struct{ svc *Service }

// Routes mounts POST /analytics/events. Signed-in members only, a small body,
// and a per-member limit so one client cannot flood the table.
func Routes(svc *Service, rdb *redis.Client, secret []byte) http.Handler {
	h := &Handler{svc: svc}
	r := chi.NewRouter()
	r.Use(middleware.Auth(secret), middleware.MaxBody(1<<10))
	r.With(middleware.RateLimit(rdb, "analytics:events", 300, time.Hour, middleware.ByUser)).Post("/events", h.record)
	return r
}

func (h *Handler) record(w http.ResponseWriter, r *http.Request) {
	var e Event
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	if err := dec.Decode(&e); err != nil {
		middleware.WriteError(w, http.StatusBadRequest, "invalid request body")
		return
	}
	switch err := h.svc.Record(r.Context(), middleware.UserID(r.Context()), e); {
	case err == nil:
		w.WriteHeader(http.StatusNoContent)
	case errors.As(err, new(ValidationError)):
		middleware.WriteError(w, http.StatusUnprocessableEntity, err.Error())
	default:
		slog.Error("analytics: record", "err", err)
		middleware.WriteError(w, http.StatusInternalServerError, "internal error")
	}
}
