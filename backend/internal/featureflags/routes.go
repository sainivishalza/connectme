package featureflags

import (
	"errors"
	"net/http"
	"time"

	"connectme/internal/auth"
	"connectme/pkg/middleware"

	"github.com/go-chi/chi/v5"
	"github.com/redis/go-redis/v9"
)

// Gate answers 404 while the feature is off, so the routes behind it look as
// if they do not exist.
func (s *Service) Gate(key string) func(http.Handler) http.Handler {
	if _, ok := s.byKey[key]; !ok {
		panic("featureflags: gate for unknown feature " + key)
	}
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if !s.Enabled(r.Context(), key) {
				middleware.WriteError(w, http.StatusNotFound, "not found")
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}

// Routes serves what is on to the signed-in app (GET /) and lets an admin read
// and flip the switches (GET /admin, PUT /admin/{key}).
func Routes(s *Service, rdb *redis.Client, secret []byte) http.Handler {
	r := chi.NewRouter()
	r.Use(middleware.Auth(secret), middleware.MaxBody(1<<10))
	r.With(middleware.RateLimit(rdb, "features:read", 120, time.Minute, middleware.ByUser)).Get("/", func(w http.ResponseWriter, r *http.Request) {
		middleware.WriteJSON(w, http.StatusOK, s.Effective(r.Context()))
	})
	r.Route("/admin", func(r chi.Router) {
		r.Use(auth.RequireRole(auth.RoleAdmin))
		r.With(middleware.RateLimit(rdb, "features:admin:read", 60, time.Minute, middleware.ByUser)).Get("/", func(w http.ResponseWriter, r *http.Request) {
			middleware.WriteJSON(w, http.StatusOK, map[string]any{"features": s.List(r.Context())})
		})
		r.With(middleware.RateLimit(rdb, "features:admin:write", 30, time.Minute, middleware.ByUser)).Put("/{key}", func(w http.ResponseWriter, r *http.Request) {
			var in struct {
				Enabled *bool `json:"enabled"`
				Confirm bool  `json:"confirm"`
			}
			if err := middleware.DecodeStrict(r, &in); err != nil || in.Enabled == nil {
				middleware.WriteError(w, http.StatusBadRequest, "enabled is required")
				return
			}
			err := s.Set(r.Context(), middleware.UserID(r.Context()), middleware.Role(r.Context()), chi.URLParam(r, "key"), *in.Enabled, in.Confirm)
			switch {
			case err == nil:
				w.WriteHeader(http.StatusNoContent)
			case errors.Is(err, ErrUnknown):
				middleware.WriteError(w, http.StatusNotFound, "unknown feature")
			case errors.Is(err, ErrUnavailable):
				middleware.WriteError(w, http.StatusConflict, "unavailable: this server cannot run that feature")
			case errors.Is(err, ErrNeedsConfirm):
				middleware.WriteError(w, http.StatusConflict, "confirm_required")
			default:
				middleware.WriteError(w, http.StatusInternalServerError, "could not save")
			}
		})
	})
	return r
}
