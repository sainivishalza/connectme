package auth

import (
	"context"
	"encoding/json"
	"fmt"
	"math/rand"
	"net/http/httptest"
	"strings"
	"testing"

	"connectme/internal/authaudit"
	"connectme/pkg/utils"
)

// trail returns the events recorded for one user, oldest first, as "event" or
// "event:reason".
func (e *env) trail(t *testing.T, userID string) []string {
	t.Helper()
	rows, err := e.db.Query(context.Background(),
		`SELECT event, reason FROM auth_audit_log WHERE user_id=$1::uuid ORDER BY id`, userID)
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	var out []string
	for rows.Next() {
		var ev, reason string
		if err := rows.Scan(&ev, &reason); err != nil {
			t.Fatal(err)
		}
		if reason != "" {
			ev += ":" + reason
		}
		out = append(out, ev)
	}
	return out
}

func (e *env) userID(t *testing.T, email string) string {
	t.Helper()
	var id string
	if err := e.db.QueryRow(context.Background(), `SELECT id::text FROM users WHERE LOWER(email)=$1`, email).Scan(&id); err != nil {
		t.Fatal(err)
	}
	return id
}

func TestSecurityEventsLeaveATrail(t *testing.T) {
	e := setup(t)
	ip := fmt.Sprintf("203.0.113.%d", 1+rand.Intn(250)) // TEST-NET-3; a fresh address per run keeps per-address limits out of the way
	email := uniqueEmail("trail")
	norm, _ := utils.NormalizeEmail(email)
	ghost := uniqueEmail("trail-ghost")
	ghostNorm, _ := utils.NormalizeEmail(ghost)

	e.postFrom(ip, "/register", RegisterRequest{Email: email, Password: goodPW, DateOfBirth: "1990-05-05"}, "")
	uid := e.userID(t, norm)
	e.postFrom(ip, "/verify-email", VerifyEmailRequest{Token: e.mail.verify}, "")

	e.postFrom(ip, "/login", LoginRequest{Email: email, Password: "Wrong-Pass-123!"}, "")
	e.postFrom(ip, "/login", LoginRequest{Email: ghost, Password: goodPW}, "")
	_, login := e.postFrom(ip, "/login", LoginRequest{Email: email, Password: goodPW}, "")
	access, _ := login["access_token"].(string)
	refresh1, _ := login["refresh_token"].(string)

	e.postFrom(ip, "/refresh", RefreshRequest{RefreshToken: refresh1}, "")
	e.postFrom(ip, "/refresh", RefreshRequest{RefreshToken: refresh1}, "") // replayed: reuse

	_, fresh := e.postFrom(ip, "/login", LoginRequest{Email: email, Password: goodPW}, "")
	access, _ = fresh["access_token"].(string)
	newPW := "Another-Strong-Pw-7?"
	e.postFrom(ip, "/change-password", ChangePasswordRequest{CurrentPassword: "Wrong-Pass-123!", NewPassword: newPW}, access)
	_, changed := e.postFrom(ip, "/change-password", ChangePasswordRequest{CurrentPassword: goodPW, NewPassword: newPW}, access)
	access, _ = changed["access_token"].(string)
	e.postFrom(ip, "/logout-all", struct{}{}, access)

	e.postFrom(ip, "/forgot-password", ForgotPasswordRequest{Email: email}, "")
	e.postFrom(ip, "/reset-password", ResetPasswordRequest{Token: e.mail.reset, NewPassword: "Yet-Another-Pw-5!"}, "")

	want := []string{
		"signup", "email_verified",
		"login_failed:bad_password", "login_ok", "token_reuse", "login_ok",
		"password_change_failed:bad_password", "password_changed", "logout_all",
		"password_reset_asked", "password_reset",
	}
	if got := e.trail(t, uid); strings.Join(got, " ") != strings.Join(want, " ") {
		t.Fatalf("trail for the account:\n got  %v\n want %v", got, want)
	}

	t.Run("a sign-in to an unknown email is recorded by hash, with no user", func(t *testing.T) {
		var n int
		if err := e.db.QueryRow(context.Background(),
			`SELECT COUNT(*) FROM auth_audit_log WHERE user_id IS NULL AND event='login_failed' AND reason='unknown_email' AND email_hash=$1`,
			authaudit.EmailHash(ghostNorm)).Scan(&n); err != nil || n != 1 {
			t.Fatalf("unknown-email rows = %d (err %v), want 1", n, err)
		}
	})

	t.Run("only a coarse network and a hash are stored, never the address or the email", func(t *testing.T) {
		rows, err := e.db.Query(context.Background(),
			`SELECT network, email_hash, event, reason FROM auth_audit_log WHERE network LIKE '203.0.113.%'`)
		if err != nil {
			t.Fatal(err)
		}
		defer rows.Close()
		seen := 0
		for rows.Next() {
			var network, hash, ev, reason string
			if err := rows.Scan(&network, &hash, &ev, &reason); err != nil {
				t.Fatal(err)
			}
			seen++
			if network != "203.0.113.0/24" {
				t.Errorf("network %q is not the /24", network)
			}
			all := network + hash + ev + reason
			for _, leak := range []string{ip, norm, ghostNorm, goodPW, newPW} {
				if strings.Contains(all, leak) {
					t.Errorf("row leaks %q", leak)
				}
			}
		}
		if seen < len(want) {
			t.Fatalf("only %d rows carried the network", seen)
		}
	})

	t.Run("rows cannot be changed, and recent rows cannot be deleted", func(t *testing.T) {
		if _, err := e.db.Exec(context.Background(), `UPDATE auth_audit_log SET event='login_ok' WHERE user_id=$1::uuid`, uid); err == nil {
			t.Fatal("an audit row was edited")
		}
		if _, err := e.db.Exec(context.Background(), `DELETE FROM auth_audit_log WHERE user_id=$1::uuid`, uid); err == nil {
			t.Fatal("a recent audit row was deleted")
		}
	})

	t.Run("erasing the account keeps the events but drops the link to the person", func(t *testing.T) {
		if _, err := e.db.Exec(context.Background(), `DELETE FROM users WHERE id=$1::uuid`, uid); err != nil {
			t.Fatal(err)
		}
		if got := e.trail(t, uid); len(got) != 0 {
			t.Fatalf("events are still linked to the erased user: %v", got)
		}
		var n int
		if err := e.db.QueryRow(context.Background(),
			`SELECT COUNT(*) FROM auth_audit_log WHERE user_id IS NULL AND event='password_changed'`).Scan(&n); err != nil || n < 1 {
			t.Fatalf("the event itself should remain (count %d, err %v)", n, err)
		}
	})
}

func TestLockoutIsRecorded(t *testing.T) {
	e := setup(t)
	email := uniqueEmail("trail-lock")
	norm, _ := utils.NormalizeEmail(email)
	ip := fmt.Sprintf("198.51.100.%d", 1+rand.Intn(250))
	e.postFrom(ip, "/register", RegisterRequest{Email: email, Password: goodPW, DateOfBirth: "1990-05-05"}, "")
	for i := 0; i < maxLoginFailures; i++ {
		e.postFrom(ip, "/login", LoginRequest{Email: email, Password: "Wrong-Pass-123!"}, "")
	}
	if c, _ := e.postFrom(ip, "/login", LoginRequest{Email: email, Password: goodPW}, ""); c != 429 {
		t.Fatalf("expected the lockout, got %d", c)
	}
	var n int
	if err := e.db.QueryRow(context.Background(),
		`SELECT COUNT(*) FROM auth_audit_log WHERE event='login_locked' AND reason='too_many_attempts' AND email_hash=$1 AND network='198.51.100.0/24'`,
		authaudit.EmailHash(norm)).Scan(&n); err != nil || n != 1 {
		t.Fatalf("lockout rows = %d (err %v), want 1", n, err)
	}
}

// get is a signed-in GET from a fixed client address.
func (e *env) get(path, bearer string) (int, map[string]any) {
	req := httptest.NewRequest("GET", path, nil)
	if bearer != "" {
		req.Header.Set("Authorization", "Bearer "+bearer)
	}
	req.RemoteAddr = fmt.Sprintf("10.%d.%d.%d:1", rand.Intn(256), rand.Intn(256), rand.Intn(256))
	rec := httptest.NewRecorder()
	e.h.ServeHTTP(rec, req)
	var out map[string]any
	_ = json.Unmarshal(rec.Body.Bytes(), &out)
	return rec.Code, out
}

func TestAMemberSeesOnlyTheirOwnSignInActivity(t *testing.T) {
	e := setup(t)
	mk := func(prefix string) (email string, access string) {
		email = uniqueEmail(prefix)
		e.post("/register", RegisterRequest{Email: email, Password: goodPW, DateOfBirth: "1990-05-05"}, "")
		e.post("/verify-email", VerifyEmailRequest{Token: e.mail.verify}, "")
		_, l := e.post("/login", LoginRequest{Email: email, Password: goodPW}, "")
		access, _ = l["access_token"].(string)
		return
	}
	aEmail, aTok := mk("activity-a")
	_, bTok := mk("activity-b")

	// Someone guesses A's password, then A changes it.
	e.post("/login", LoginRequest{Email: aEmail, Password: "Wrong-Pass-123!"}, "")
	e.post("/change-password", ChangePasswordRequest{CurrentPassword: goodPW, NewPassword: "Another-Strong-Pw-7?"}, aTok)

	code, body := e.get("/auth/activity", aTok)
	if code != 200 {
		// The router is mounted at the root in this test.
		code, body = e.get("/activity", aTok)
	}
	if code != 200 {
		t.Fatalf("activity: %d", code)
	}
	list, _ := body["events"].([]any)
	var seen []string
	for _, it := range list {
		m := it.(map[string]any)
		seen = append(seen, fmt.Sprint(m["event"], ":", m["reason"]))
		if _, leaks := m["email_hash"]; leaks {
			t.Fatal("the e-mail hash must never be returned")
		}
		if n, _ := m["network"].(string); n != "" && !strings.HasSuffix(n, "/24") && !strings.HasSuffix(n, "/48") {
			t.Fatalf("only a coarse network may be shown: %q", n)
		}
	}
	want := []string{"password_changed:", "login_failed:bad_password", "login_ok:"} // newest first
	if strings.Join(seen, " ") != strings.Join(want, " ") {
		t.Fatalf("A's activity:\n got  %v\n want %v", seen, want)
	}

	// B sees none of A's events.
	_, bBody := e.get("/activity", bTok)
	for _, it := range bBody["events"].([]any) {
		if ev := fmt.Sprint(it.(map[string]any)["event"]); ev == "login_failed" || ev == "password_changed" {
			t.Fatalf("B was shown an event that belongs to A: %s", ev)
		}
	}

	// Sign-up and e-mail steps are not part of what a member is shown.
	for _, s := range seen {
		if strings.HasPrefix(s, "signup") || strings.HasPrefix(s, "email_verified") || strings.HasPrefix(s, "password_reset_asked") {
			t.Fatalf("%s should not be listed", s)
		}
	}

	// Signed-out callers get nothing.
	if c, _ := e.get("/activity", ""); c != 401 {
		t.Fatalf("signed out: want 401, got %d", c)
	}
}
