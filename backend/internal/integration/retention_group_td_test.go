package integration

import (
	"context"
	"testing"

	"github.com/google/uuid"
)

// A Truth or Dare game in a matched group chat is working state with member ids
// in it. It used to be deleted only when someone pressed stop, so an abandoned
// game, or one whose group match had ended, stayed for good. The group_td subject
// deletes a game a week after its last move, and as soon as its group match has
// ended or its room is gone.
func TestGroupTruthOrDareGamesDoNotOutliveTheirGroupMatchOrAWeekOfSilence(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	player := e.user("Player")

	group := func() string {
		var id string
		if err := e.db.QueryRow(ctx, `INSERT INTO groups (type, name) VALUES ('group', 'Retention test') RETURNING id::text`).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	match := func(status string) string {
		a, b := group(), group()
		var id string
		if err := e.db.QueryRow(ctx, `INSERT INTO group_matches (group_a, group_b, status) VALUES (LEAST($1::uuid,$2::uuid), GREATEST($1::uuid,$2::uuid), $3) RETURNING id::text`, a, b, status).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	game := func(room, idle string) {
		e.exec(`INSERT INTO group_td (room_id, play_order, turn_user, updated_at) VALUES ($1::uuid, ARRAY[$2::uuid], $2::uuid, NOW() - $3::interval)`, room, player, idle)
	}
	var maskedRoom string
	if err := e.db.QueryRow(ctx, `INSERT INTO masked_rooms (ends_at) VALUES (NOW() + INTERVAL '1 hour') RETURNING id::text`).Scan(&maskedRoom); err != nil {
		t.Fatal(err)
	}

	live, idle, ended, orphan := match("matched"), match("matched"), match("ended"), uuid.NewString()
	game(live, "1 hour")
	game(idle, "8 days")
	game(ended, "1 hour")
	game(orphan, "1 hour")
	game(maskedRoom, "1 hour")

	res := runSubject(t, e, "group_td")

	present := func(room string) int { return e.count(`SELECT COUNT(*) FROM group_td WHERE room_id=$1::uuid`, room) }
	if present(live) != 1 {
		t.Error("a game in a live group match, played an hour ago, must stay")
	}
	if present(maskedRoom) != 1 {
		t.Error("a game in a masked room that is still open must stay")
	}
	if present(idle) != 0 {
		t.Error("a game nobody has moved in for 8 days must be deleted")
	}
	if present(ended) != 0 {
		t.Error("a game whose group match has ended must be deleted")
	}
	if present(orphan) != 0 {
		t.Error("a game whose room no longer exists must be deleted")
	}
	if res.Deleted < 3 {
		t.Errorf("the result must count the three deleted games: %+v", res)
	}
}
