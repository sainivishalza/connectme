package paths

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"time"

	"connectme/internal/users"
	"connectme/pkg/middleware"

	"github.com/go-chi/chi/v5"
	"github.com/redis/go-redis/v9"
)

// Cards builds the profile cards for the people a member crossed paths with. users.Service
// is the real one, so every visibility rule (blocks, bans, anonymous modes) applies.
type Cards interface {
	Cards(ctx context.Context, viewerID string, ownerIDs []string, hotelName string) (map[string]users.PublicProfile, error)
}

// store is what the API needs of the Service, so the API can be tested on its own.
type store interface {
	Enabled(ctx context.Context, userID string) (bool, error)
	SetEnabled(ctx context.Context, userID string, on bool) error
	Crossings(ctx context.Context, viewerID string) ([]Crossing, error)
}

// API is the HTTP face of Crossed paths.
type API struct {
	svc   store
	cards Cards
}

// Card is one person the member crossed paths with: their card as the member may see it,
// and how long ago in three steps ("hours", "day", "days"). Nothing else: no place, no
// time, no count.
type Card struct {
	users.PublicProfile
	When string `json:"when"`
}

// View is the response of GET /paths.
type View struct {
	Enabled bool   `json:"enabled"`
	Results []Card `json:"results"`
}

// Routes mounts /paths.
func Routes(svc *Service, c Cards, rdb *redis.Client, secret []byte) http.Handler {
	a := &API{svc: svc, cards: c}
	r := chi.NewRouter()
	r.Use(middleware.Auth(secret), middleware.MaxBody(2<<10))
	lim := func(name string, n int, w time.Duration) func(http.Handler) http.Handler {
		return middleware.RateLimit(rdb, "paths:"+name, n, w, middleware.ByUser)
	}
	r.With(lim("read", 60, 15*time.Minute)).Get("/", a.list)
	r.With(lim("read", 60, 15*time.Minute)).Get("/me", a.getMe)
	r.With(lim("write", 30, 15*time.Minute)).Put("/me", a.putMe)
	return r
}

func uid(r *http.Request) string { return middleware.UserID(r.Context()) }

func (a *API) getMe(w http.ResponseWriter, r *http.Request) {
	on, err := a.svc.Enabled(r.Context(), uid(r))
	if err != nil {
		fail(w, err)
		return
	}
	middleware.WriteJSON(w, http.StatusOK, map[string]bool{"enabled": on})
}

func (a *API) putMe(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Enabled *bool `json:"enabled"`
	}
	if err := middleware.DecodeStrict(r, &req); err != nil || req.Enabled == nil {
		middleware.WriteError(w, http.StatusUnprocessableEntity, "enabled is required")
		return
	}
	if err := a.svc.SetEnabled(r.Context(), uid(r), *req.Enabled); err != nil {
		fail(w, err)
		return
	}
	middleware.WriteJSON(w, http.StatusOK, map[string]bool{"enabled": *req.Enabled})
}

func (a *API) list(w http.ResponseWriter, r *http.Request) {
	ctx, viewer := r.Context(), uid(r)
	on, err := a.svc.Enabled(ctx, viewer)
	if err != nil {
		fail(w, err)
		return
	}
	view := View{Enabled: on, Results: []Card{}}
	if !on {
		middleware.WriteJSON(w, http.StatusOK, view)
		return
	}
	crossings, err := a.svc.Crossings(ctx, viewer)
	if err != nil {
		fail(w, err)
		return
	}
	if len(crossings) > 0 {
		ids := make([]string, len(crossings))
		for i, c := range crossings {
			ids[i] = c.UserID
		}
		cards, err := a.cards.Cards(ctx, viewer, ids, "")
		if err != nil {
			fail(w, err)
			return
		}
		for _, c := range crossings { // keep the newest-first order
			// An anonymous card is never listed, whatever the match says about it.
			if card, ok := cards[c.UserID]; ok && !card.Anonymous {
				view.Results = append(view.Results, Card{PublicProfile: card, When: c.When})
			}
		}
	}
	middleware.WriteJSON(w, http.StatusOK, view)
}

func fail(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, ErrNotFound), errors.Is(err, users.ErrNotFound):
		middleware.WriteError(w, http.StatusNotFound, "not found")
	default:
		slog.Error("paths: internal error", "err", err)
		middleware.WriteError(w, http.StatusInternalServerError, "internal error")
	}
}
