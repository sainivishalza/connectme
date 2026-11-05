package integration

import "testing"

func TestAMemberReachingForAStaffRouteLeavesAMark(t *testing.T) {
	e := setup(t)
	member := e.user("Prober")
	denied := func(uid string) int {
		return e.count(`SELECT COUNT(*) FROM auth_audit_log WHERE user_id=$1::uuid AND event='permission_denied' AND reason='staff_route'`, uid)
	}
	if c, _ := e.call("GET", "/moderation/reports", nil, member); c != 403 {
		t.Fatalf("a member must be refused a staff route: %d", c)
	}
	if denied(member) != 1 {
		t.Fatalf("the refusal should be recorded once, got %d", denied(member))
	}
	// Hammering it does not fill the table.
	for i := 0; i < 5; i++ {
		e.call("GET", "/moderation/reports", nil, member)
	}
	if denied(member) != 1 {
		t.Fatalf("repeated refusals must be throttled to one record, got %d", denied(member))
	}

	// Staff allowed in are not recorded as denied.
	admin := e.newUser("admin", true, "Allowed")
	if c, _ := e.callAs("GET", "/moderation/reports", nil, admin, "admin"); c == 403 {
		t.Fatalf("an admin must be let in")
	}
	if denied(admin) != 0 {
		t.Fatal("an allowed admin was recorded as denied")
	}

	// A moderator reaching for an admin-only switch is refused and recorded too.
	mod := e.newUser("moderator", true, "Moderator")
	if c := e.switchAs(mod, "moderator", "forums", map[string]any{"enabled": true}); c != 403 {
		t.Fatalf("a moderator must not flip feature switches: %d", c)
	}
	if denied(mod) != 1 {
		t.Fatalf("the moderator's refusal should be recorded, got %d", denied(mod))
	}

	// And the member does not see this in their own sign-in activity list.
	if e.count(`SELECT COUNT(*) FROM auth_audit_log WHERE user_id=$1::uuid AND event = ANY($2)`, member, []string{"login_ok", "login_failed"}) != 0 {
		t.Fatal("setup: the member never signed in here")
	}
}
