package picks

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"time"

	"connectme/internal/matching"
	"connectme/internal/users"
	"connectme/pkg/middleware"

	"github.com/go-chi/chi/v5"
	"github.com/redis/go-redis/v9"
)

// Swiper records a swipe. matching.Service is the real one: a swipe through a
// pick goes through exactly the rules, limits, coins and match logic of any
// other swipe.
type Swiper interface {
	Swipe(ctx context.Context, userID, targetRef string, action matching.Action, comment string) (*matching.SwipeResult, error)
}

// API is the HTTP face of the daily picks.
type API struct {
	svc   *Service
	users *users.Service
	swipe Swiper
}

// PickView is one pick as the app sees it. The card is built by
// users.Introduce, so an anonymous member is named only by this pick's own id.
type PickView struct {
	ID    string              `json:"id"`
	State string              `json:"state"`
	Card  users.PublicProfile `json:"card"`
}

// TodayView is the response of GET /picks/today.
type TodayView struct {
	Day    string     `json:"day"`
	NextAt time.Time  `json:"next_at"`
	Hint   string     `json:"hint,omitempty"`
	Picks  []PickView `json:"picks"`
}

// Routes mounts /picks. Swipes share the matching budget (50 per 15 minutes and
// 100 per hour), so picks cannot be used to swipe faster than anywhere else.
func Routes(svc *Service, u *users.Service, sw Swiper, rdb *redis.Client, secret []byte) http.Handler {
	a := &API{svc: svc, users: u, swipe: sw}
	r := chi.NewRouter()
	r.Use(middleware.Auth(secret), middleware.MaxBody(2<<10))
	lim := func(prefix, name string, n int, w time.Duration) func(http.Handler) http.Handler {
		return middleware.RateLimit(rdb, prefix+":"+name, n, w, middleware.ByUser)
	}
	r.With(lim("picks", "read", 60, time.Minute)).Get("/today", a.today)
	r.With(lim("matching", "swipe15", 50, 15*time.Minute), lim("matching", "swipe60", 100, time.Hour)).Post("/{id}/swipe", a.doSwipe)
	return r
}

func uid(r *http.Request) string { return middleware.UserID(r.Context()) }

func (a *API) today(w http.ResponseWriter, r *http.Request) {
	view, err := a.view(r.Context(), uid(r))
	if err != nil {
		fail(w, err)
		return
	}
	middleware.WriteJSON(w, http.StatusOK, view)
}

func (a *API) view(ctx context.Context, viewerID string) (TodayView, error) {
	day, err := a.svc.Today(ctx, viewerID)
	out := TodayView{Day: day.Day, Hint: day.Hint, Picks: []PickView{}, NextAt: NextDayStart(a.svc.now())}
	if err != nil || len(day.Picks) == 0 {
		return out, err
	}
	ids := make([]string, len(day.Picks))
	for i, p := range day.Picks {
		ids[i] = p.TargetID
	}
	cards, err := a.users.Cards(ctx, viewerID, ids, "")
	if err != nil {
		return out, err
	}
	mine, err := a.svc.Tags(ctx, viewerID)
	if err != nil {
		return out, err
	}
	for _, p := range day.Picks {
		card, ok := cards[p.TargetID]
		if !ok {
			continue // not shown to this viewer any more (blocked, banned or unverified)
		}
		out.Picks = append(out.Picks, PickView{
			ID:    p.ID,
			State: p.State,
			Card:  users.Introduce(card, users.Introduction{Kind: users.IntroDailyPicks, Scope: p.ID, ViewerTags: mine}),
		})
	}
	return out, nil
}

func (a *API) doSwipe(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Action  matching.Action `json:"action"`
		Comment string          `json:"comment"`
	}
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	if err := dec.Decode(&req); err != nil {
		middleware.WriteError(w, http.StatusBadRequest, "invalid request body")
		return
	}
	if req.Action != matching.ActionLike && req.Action != matching.ActionPass {
		middleware.WriteError(w, http.StatusUnprocessableEntity, "action must be like or pass")
		return
	}
	ref, err := a.svc.SwipeRef(r.Context(), uid(r), chi.URLParam(r, "id"))
	if err != nil {
		fail(w, err)
		return
	}
	res, err := a.swipe.Swipe(r.Context(), uid(r), ref, req.Action, req.Comment)
	if err != nil {
		fail(w, err)
		return
	}
	middleware.WriteJSON(w, http.StatusOK, res)
}

func fail(w http.ResponseWriter, err error) {
	var ve users.ValidationError
	switch {
	case errors.Is(err, users.ErrModerationUnavailable):
		middleware.WriteModerationUnavailable(w)
	case errors.As(err, &ve):
		middleware.WriteError(w, http.StatusUnprocessableEntity, ve.Msg)
	case errors.Is(err, ErrNotFound), errors.Is(err, matching.ErrNotFound), errors.Is(err, users.ErrNotFound):
		middleware.WriteError(w, http.StatusNotFound, "not found")
	case errors.Is(err, matching.ErrSelf):
		middleware.WriteError(w, http.StatusUnprocessableEntity, err.Error())
	case errors.Is(err, matching.ErrNeedsVerified), errors.Is(err, users.ErrNeedsLocation), errors.Is(err, users.ErrNeedsVerification):
		middleware.WriteError(w, http.StatusForbidden, err.Error())
	case errors.Is(err, matching.ErrAlreadySwiped):
		middleware.WriteError(w, http.StatusConflict, err.Error())
	case errors.Is(err, matching.ErrInsufficient), errors.Is(err, matching.ErrDailyLimit), errors.Is(err, matching.ErrNeedsGold):
		middleware.WriteError(w, http.StatusPaymentRequired, err.Error())
	default:
		slog.Error("picks: internal error", "err", err)
		middleware.WriteError(w, http.StatusInternalServerError, "internal error")
	}
}
