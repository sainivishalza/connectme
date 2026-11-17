package integration

import (
	"context"
	"fmt"
	"testing"

	"connectme/internal/paths"
)

// The list is made of two layers: the query that finds who crossed, and the card
// builder that decides what may be shown. Each refuses an anonymous, blocked or banned
// member by itself, so removing a check from one changes nothing the app can see. These
// call the query directly, so a check missing from it is noticed.
func TestTheQueryItselfLeavesOutWhoShouldNotBeListed(t *testing.T) {
	e, a, b, _, _, _ := pathsWorld(t)
	svc := paths.NewService(e.db)
	crossed := func() int {
		t.Helper()
		got, err := svc.Crossings(context.Background(), a)
		if err != nil {
			t.Fatal(err)
		}
		return len(got)
	}
	if crossed() != 1 {
		t.Fatal("control: they crossed")
	}
	for _, c := range []struct{ name, apply, undo string }{
		{"a block by the viewer", `INSERT INTO blocks (blocker_id, blocked_id) VALUES ('%[1]s','%[2]s')`, `DELETE FROM blocks WHERE blocker_id IN ('%[1]s','%[2]s')`},
		{"a block by them", `INSERT INTO blocks (blocker_id, blocked_id) VALUES ('%[2]s','%[1]s')`, `DELETE FROM blocks WHERE blocker_id IN ('%[1]s','%[2]s')`},
		{"an Incognito member", `UPDATE profiles SET mode='incognito' WHERE user_id='%[2]s'`, `UPDATE profiles SET mode='open' WHERE user_id='%[2]s'`},
		{"a member in Hotel mode", `UPDATE profiles SET mode='hotel' WHERE user_id='%[2]s'`, `UPDATE profiles SET mode='open' WHERE user_id='%[2]s'`},
		{"an Invisible member", `UPDATE profiles SET invisible=true WHERE user_id='%[2]s'`, `UPDATE profiles SET invisible=false WHERE user_id='%[2]s'`},
		{"a banned member", `UPDATE users SET is_banned=true WHERE id='%[2]s'`, `UPDATE users SET is_banned=false WHERE id='%[2]s'`},
		{"an unverified member", `UPDATE users SET is_verified=false WHERE id='%[2]s'`, `UPDATE users SET is_verified=true WHERE id='%[2]s'`},
		// And the viewer's own side: the query is empty for someone who is not opted in or is anonymous themself.
		{"a viewer who is Incognito", `UPDATE profiles SET mode='incognito' WHERE user_id='%[1]s'`, `UPDATE profiles SET mode='open' WHERE user_id='%[1]s'`},
		{"a viewer who is Invisible", `UPDATE profiles SET invisible=true WHERE user_id='%[1]s'`, `UPDATE profiles SET invisible=false WHERE user_id='%[1]s'`},
		{"a viewer who turned it off", `DELETE FROM path_optins WHERE user_id='%[1]s'`, `INSERT INTO path_optins (user_id) VALUES ('%[1]s') ON CONFLICT DO NOTHING`},
	} {
		e.exec(fmt.Sprintf(c.apply, a, b))
		if n := crossed(); n != 0 {
			t.Errorf("%s: the query must leave them out, found %d", c.name, n)
		}
		e.exec(fmt.Sprintf(c.undo, a, b))
		if crossed() != 1 {
			t.Fatalf("control after %s: they cross again", c.name)
		}
	}
}
