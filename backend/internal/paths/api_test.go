package paths

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"connectme/internal/users"
	"connectme/pkg/middleware"
)

var secret = []byte("api-test-secret-api-test-secret-api-test")

type fakeStore struct {
	on        bool
	crossings []Crossing
	asked     int // how often the list was looked up
}

func (f *fakeStore) Enabled(context.Context, string) (bool, error)  { return f.on, nil }
func (f *fakeStore) SetEnabled(context.Context, string, bool) error { return nil }
func (f *fakeStore) Crossings(context.Context, string) ([]Crossing, error) {
	f.asked++
	return f.crossings, nil
}

type fakeCards map[string]users.PublicProfile

func (f fakeCards) Cards(_ context.Context, _ string, ids []string, _ string) (map[string]users.PublicProfile, error) {
	out := map[string]users.PublicProfile{}
	for _, id := range ids {
		if c, ok := f[id]; ok {
			out[id] = c
		}
	}
	return out, nil
}

func get(t *testing.T, a *API) View {
	t.Helper()
	tok, _ := middleware.SignAccessToken(secret, "11111111-1111-1111-1111-111111111111", "user", time.Minute)
	req := httptest.NewRequest("GET", "/", nil)
	req.Header.Set("Authorization", "Bearer "+tok)
	rec := httptest.NewRecorder()
	middleware.Auth(secret)(http.HandlerFunc(a.list)).ServeHTTP(rec, req)
	if rec.Code != 200 {
		t.Fatalf("list: %d %s", rec.Code, rec.Body)
	}
	var v View
	if err := json.Unmarshal(rec.Body.Bytes(), &v); err != nil {
		t.Fatal(err)
	}
	return v
}

func named(name string) users.PublicProfile {
	return users.PublicProfile{Ref: "ref-" + name, DisplayName: name}
}

func TestAnAnonymousCardIsNeverListedWhateverTheCardBuilderReturns(t *testing.T) {
	a := &API{
		svc:   &fakeStore{on: true, crossings: []Crossing{{"u1", "hours"}, {"u2", "day"}}},
		cards: fakeCards{"u1": {Ref: "r1", Anonymous: true}, "u2": named("Maya")},
	}
	v := get(t, a)
	if len(v.Results) != 1 || v.Results[0].DisplayName != "Maya" {
		t.Fatalf("only the named card is listed: %+v", v.Results)
	}
}

func TestAMemberWhoIsNotOptedInGetsAnEmptyListWithoutTheListBeingLookedUp(t *testing.T) {
	f := &fakeStore{on: false, crossings: []Crossing{{"u1", "hours"}}}
	v := get(t, &API{svc: f, cards: fakeCards{"u1": named("Maya")}})
	if v.Enabled || len(v.Results) != 0 {
		t.Fatalf("it works both ways: %+v", v)
	}
	if f.asked != 0 {
		t.Fatalf("nothing is looked up for someone who did not opt in: %d lookups", f.asked)
	}
}

func TestTheListKeepsTheOrderAndTheStepAndSkipsWhoHasNoCard(t *testing.T) {
	a := &API{
		svc:   &fakeStore{on: true, crossings: []Crossing{{"u1", "hours"}, {"gone", "day"}, {"u3", "days"}}},
		cards: fakeCards{"u1": named("First"), "u3": named("Third")}, // "gone" is blocked or banned: no card
	}
	v := get(t, a)
	if len(v.Results) != 2 || v.Results[0].DisplayName != "First" || v.Results[0].When != "hours" || v.Results[1].DisplayName != "Third" || v.Results[1].When != "days" {
		t.Fatalf("order and steps are kept: %+v", v.Results)
	}
}
