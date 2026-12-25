package integration

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"testing"
	"time"
)

type blockedContact struct {
	ID   string `json:"id"`
	Hint string `json:"hint"`
}

func (e *env) blockedContacts(uid string) []blockedContact {
	e.t.Helper()
	c, b := e.call("GET", "/moderation/blocked-contacts", nil, uid)
	if c != 200 {
		e.t.Fatalf("list: %d %s", c, b)
	}
	var r struct{ Contacts []blockedContact }
	if err := json.Unmarshal(b, &r); err != nil {
		e.t.Fatal(err)
	}
	return r.Contacts
}

func (e *env) emailOf(uid string) string {
	e.t.Helper()
	var s string
	if err := e.db.QueryRow(context.Background(), `SELECT email FROM users WHERE id=$1::uuid`, uid).Scan(&s); err != nil {
		e.t.Fatal(err)
	}
	return s
}

func (e *env) blocked(a, b string) bool {
	return e.count(`SELECT COUNT(*) FROM blocks WHERE blocker_id=$1::uuid AND blocked_id=$2::uuid`, a, b) == 1
}

// A member can name an email or a phone number and never meet whoever has it,
// now or when they join later. The answer never says whether anyone has it.
func TestBlockedContacts(t *testing.T) {
	e := setup(t)
	me, ex, byPhone, stranger := e.user("Me"), e.user("Ex"), e.user("Phone"), e.user("Stranger")
	e.exec(`UPDATE users SET phone = '+66 81 234 5678' WHERE id=$1::uuid`, byPhone)
	add := func(contact string) (int, string) {
		c, b := e.call("POST", "/moderation/blocked-contacts", map[string]string{"contact": contact}, me)
		return c, string(b)
	}

	if c, _ := e.call("GET", "/moderation/blocked-contacts", nil, ""); c != 401 {
		t.Errorf("signed out: %d", c)
	}
	known, knownBody := add("  " + strings.ToUpper(e.emailOf(ex)) + " ")
	later := fmt.Sprintf("later-%d@example.com", time.Now().UnixNano())
	unknown, unknownBody := add(later)
	if known != 204 || unknown != 204 || knownBody != unknownBody {
		t.Fatalf("the answer must not tell them apart: %d %q / %d %q", known, knownBody, unknown, unknownBody)
	}
	if c, _ := add("66812345678"); c != 204 {
		t.Fatalf("phone: %d", c)
	}
	for _, bad := range []string{"", "hello", "12", "a@"} {
		if c, _ := add(bad); c != 422 {
			t.Errorf("%q accepted: %d", bad, c)
		}
	}
	if !e.blocked(me, ex) || !e.blocked(me, byPhone) || e.blocked(me, stranger) {
		t.Fatal("the named people, and only they, are blocked")
	}

	// Someone who signs up afterwards with that address is blocked from the start.
	if c, b := e.call("POST", "/auth/register", map[string]string{
		"email": later, "password": "A long enough passphrase 9!", "date_of_birth": "1995-05-05"}, ""); c >= 300 {
		t.Fatalf("register: %d %s", c, b)
	}
	var newcomer string
	if err := e.db.QueryRow(context.Background(), `SELECT id::text FROM users WHERE email=$1`, later).Scan(&newcomer); err != nil {
		t.Fatal(err)
	}
	if !e.blocked(me, newcomer) {
		t.Error("a later sign-up with a blocked address is not blocked")
	}

	list := e.blockedContacts(me)
	if len(list) != 3 {
		t.Fatalf("list: %+v", list)
	}
	for _, c := range list {
		if strings.Contains(c.Hint, e.emailOf(ex)) || strings.Contains(c.Hint, "812345678") {
			t.Errorf("the list keeps only a masked hint: %q", c.Hint)
		}
	}
	if n := len(e.blockedContacts(stranger)); n != 0 {
		t.Errorf("another member sees my list: %d", n)
	}
	if c, _ := e.call("DELETE", "/moderation/blocked-contacts/"+list[0].ID, nil, stranger); c != 404 {
		t.Errorf("a stranger removed my entry: %d", c)
	}
	for _, c := range list {
		if code, b := e.call("DELETE", "/moderation/blocked-contacts/"+c.ID, nil, me); code != 204 {
			t.Fatalf("remove: %d %s", code, b)
		}
	}
	if e.blocked(me, ex) || e.blocked(me, byPhone) || e.blocked(me, newcomer) {
		t.Error("removing the entry lifts the block it made")
	}
}

// A block the member made by hand survives removing a contact entry.
func TestRemovingAContactKeepsAHandMadeBlock(t *testing.T) {
	e := setup(t)
	me, ex := e.user("Me"), e.user("Ex")
	e.call("POST", "/moderation/blocks", map[string]string{"ref": e.refOf(ex)}, me)
	e.call("POST", "/moderation/blocked-contacts", map[string]string{"contact": e.emailOf(ex)}, me)
	list := e.blockedContacts(me)
	if len(list) != 1 {
		t.Fatalf("list: %+v", list)
	}
	e.call("DELETE", "/moderation/blocked-contacts/"+list[0].ID, nil, me)
	if !e.blocked(me, ex) {
		t.Error("the hand-made block was lifted")
	}
}
