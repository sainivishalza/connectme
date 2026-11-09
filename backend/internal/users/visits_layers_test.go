package users

import (
	"context"
	"testing"
)

// The recording statement and the list query each refuse anonymous members on
// their own, as well as the checks around them, so these call them directly.

func TestTheRecordingStatementItselfRefusesAnAnonymousOwnerOrViewer(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.setVisits(viewer, true)
	e.setVisits(owner, true)
	ctx := context.Background()
	set := func(uid, sql string) {
		if _, err := e.db.Exec(ctx, sql, uid); err != nil {
			t.Fatal(err)
		}
	}
	set(owner, `UPDATE profiles SET mode='incognito' WHERE user_id=$1`)
	e.svc.recordVisit(ctx, viewer, e.refOf(owner))
	if n := e.storedVisitsBy(viewer); n != 0 {
		t.Fatalf("an Incognito owner must never be recorded as visited: %d", n)
	}
	set(owner, `UPDATE profiles SET mode='open' WHERE user_id=$1`)
	set(viewer, `UPDATE profiles SET mode='incognito' WHERE user_id=$1`)
	e.svc.recordVisit(ctx, viewer, e.refOf(owner))
	if n := e.storedVisitsBy(viewer); n != 0 {
		t.Fatalf("an Incognito viewer must never be recorded: %d", n)
	}
	set(viewer, `UPDATE profiles SET mode='open' WHERE user_id=$1`)
	e.svc.recordVisit(ctx, viewer, e.refOf(owner))
	if n := e.storedVisitsBy(viewer); n != 1 {
		t.Fatalf("control: two Open members who both opted in are recorded: %d", n)
	}
}

func TestTheListQueryItselfRefusesVisitorsWhoDidNotAgreeOrWentAnonymous(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.setVisits(owner, true)
	ctx := context.Background()
	// A row put there directly, as if left over from before the visitor changed their mind.
	if _, err := e.db.Exec(ctx, `INSERT INTO profile_visits (viewer_id, target_id) VALUES ($1,$2)`, viewer, owner); err != nil {
		t.Fatal(err)
	}
	if got := len(e.visitors(owner).Results); got != 0 {
		t.Fatalf("a visitor who has not chosen to show visits must not be listed: %d", got)
	}
	if _, err := e.db.Exec(ctx, `UPDATE profiles SET show_visits=true WHERE user_id=$1`, viewer); err != nil {
		t.Fatal(err)
	}
	if got := len(e.visitors(owner).Results); got != 1 {
		t.Fatalf("control: once they have, they are listed: %d", got)
	}
	if _, err := e.db.Exec(ctx, `UPDATE profiles SET mode='incognito' WHERE user_id=$1`, viewer); err != nil {
		t.Fatal(err)
	}
	if got := len(e.visitors(owner).Results); got != 0 {
		t.Fatalf("a visitor in Incognito must not be listed: %d", got)
	}
}

// Two members matched in Incognito stay anonymous to each other until both
// reveal, even though both are in Open mode now. Their cards are anonymous, so
// a visit between them is neither recorded nor listed.
func TestAnonymousMatchesAreNeitherRecordedNorListedAsVisits(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.setVisits(viewer, true)
	e.setVisits(owner, true)
	ctx := context.Background()
	if _, err := e.db.Exec(ctx, `INSERT INTO matches (user1_id, user2_id, status, mode) VALUES (LEAST($1::uuid,$2::uuid), GREATEST($1::uuid,$2::uuid), 'matched', 'incognito')`, viewer, owner); err != nil {
		t.Fatal(err)
	}
	e.openProfile(viewer, owner)
	if n := e.storedVisitsBy(viewer); n != 0 {
		t.Fatalf("a visit to someone you know only anonymously must not be recorded: %d", n)
	}
	// And a visit that is already stored is not listed, because the card would be anonymous.
	if _, err := e.db.Exec(ctx, `INSERT INTO profile_visits (viewer_id, target_id) VALUES ($1,$2)`, viewer, owner); err != nil {
		t.Fatal(err)
	}
	if got := e.visitors(owner); len(got.Results) != 0 {
		t.Fatalf("an anonymous match must not appear as a named visitor: %v", e.names(got))
	}
}

func TestTheNewestVisitorIsFirst(t *testing.T) {
	e, first, owner := presenceWorld(t)
	second := e.user(true, "Second", "b") // opening a profile by reference needs no nearness
	for _, u := range []string{first, second, owner} {
		e.setVisits(u, true)
	}
	e.openProfile(first, owner)
	e.openProfile(second, owner)
	if _, err := e.db.Exec(context.Background(), `UPDATE profile_visits SET last_visit_at = NOW() - INTERVAL '2 days' WHERE viewer_id=$1`, first); err != nil {
		t.Fatal(err)
	}
	got := e.names(e.visitors(owner))
	if len(got) != 2 || got[0] != "Second" || got[1] != "Viewer" {
		t.Fatalf("newest first: %v", got)
	}
}

// A visitor who is openly matched with the owner is still shown in full when
// they go Incognito, because the match governs how they appear in the chat.
// The visitors list is stricter: someone who is in Incognito now is never
// listed, so a list of visitors can never be used to tell who went quiet.
func TestAVisitorInIncognitoIsNotListedEvenWhenOpenlyMatched(t *testing.T) {
	e, viewer, owner := presenceWorld(t)
	e.setVisits(viewer, true)
	e.setVisits(owner, true)
	ctx := context.Background()
	if _, err := e.db.Exec(ctx, `INSERT INTO matches (user1_id, user2_id, status, mode) VALUES (LEAST($1::uuid,$2::uuid), GREATEST($1::uuid,$2::uuid), 'matched', 'open')`, viewer, owner); err != nil {
		t.Fatal(err)
	}
	e.openProfile(viewer, owner)
	if len(e.visitors(owner).Results) != 1 {
		t.Fatal("control: an open match's visit is recorded and listed")
	}
	if _, err := e.db.Exec(ctx, `UPDATE profiles SET mode='incognito' WHERE user_id=$1`, viewer); err != nil {
		t.Fatal(err)
	}
	if got := e.visitors(owner); len(got.Results) != 0 {
		t.Fatalf("a visitor who is in Incognito now is never listed: %v", e.names(got))
	}
}
