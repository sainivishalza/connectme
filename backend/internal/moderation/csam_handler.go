package moderation

import (
	"net/http"
	"strconv"

	"connectme/pkg/middleware"

	"github.com/go-chi/chi/v5"
)

func (h *Handler) csamHits(w http.ResponseWriter, r *http.Request) {
	limit, offset := 50, 0
	if v, err := strconv.Atoi(r.URL.Query().Get("limit")); err == nil && v >= 1 && v <= 200 {
		limit = v
	}
	if v, err := strconv.Atoi(r.URL.Query().Get("offset")); err == nil && v >= 0 && v <= 100000 {
		offset = v
	}
	res, err := h.svc.CSAMHits(r.Context(), actor(r), limit, offset)
	if err != nil {
		fail(w, err)
		return
	}
	middleware.WriteJSON(w, http.StatusOK, map[string]any{"hits": res})
}

func (h *Handler) releaseCSAMHold(w http.ResponseWriter, r *http.Request) {
	var req struct {
		CounselRef string `json:"counsel_ref"`
	}
	if !decode(w, r, &req) {
		return
	}
	if err := h.svc.ReleaseCSAMHold(r.Context(), actor(r), chi.URLParam(r, "id"), req.CounselRef); err != nil {
		fail(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
