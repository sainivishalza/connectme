// Package authaudit records security events of ordinary accounts (sign-ins,
// lockouts, password changes, erasure) in auth_audit_log.
//
// An Event has no free-text field on purpose: only fixed event names and
// reasons can be written, so a secret, an email address or a message body has
// no way in. Recording is best effort: a failure is logged and never blocks
// the sign-in or password change it describes.
package authaudit

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"log/slog"
	"net"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// What happened.
const (
	Signup               = "signup"
	LoginOK              = "login_ok"
	LoginFailed          = "login_failed"
	LoginLocked          = "login_locked"
	TokenReuse           = "token_reuse"
	LogoutAll            = "logout_all"
	PasswordChanged      = "password_changed"
	PasswordChangeFailed = "password_change_failed"
	PasswordResetAsked   = "password_reset_asked"
	PasswordReset        = "password_reset"
	EmailVerified        = "email_verified"
	AccountErased        = "account_erased"
	AccountEraseFailed   = "account_erase_failed"
	PermissionDenied     = "permission_denied" // a member without the role reached for a staff-only route
)

// Why, for a failure.
const (
	ReasonUnknownEmail = "unknown_email"
	ReasonMismatch     = "bad_password"
	ReasonBanned       = "banned"
	ReasonTooMany      = "too_many_attempts"
	ReasonStaffRoute   = "staff_route" // an ordinary member reached for a staff-only route
)

// Event is one thing to record. UserID may be empty (for example a sign-in to
// an email that has no account).
type Event struct {
	UserID string
	Name   string
	Reason string
	// Email is hashed before it is stored; the address itself never is.
	Email string
	// IP is reduced to a coarse network before it is stored.
	IP string
}

type ipKey struct{}

// WithClientIP remembers the caller's address on the context, so code far from
// the HTTP handler (an erasure, a password change) can still record it.
func WithClientIP(ctx context.Context, ip string) context.Context {
	return context.WithValue(ctx, ipKey{}, ip)
}

// ClientIP is the address stored by WithClientIP, or "".
func ClientIP(ctx context.Context) string {
	ip, _ := ctx.Value(ipKey{}).(string)
	return ip
}

// Execer is the part of a pool or transaction that Record needs.
type Execer interface {
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
}

// Record writes the event. It never returns an error: a failure is logged.
func Record(ctx context.Context, q Execer, ev Event) {
	// The caller may be gone (a cancelled request) but the event still happened.
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 3*time.Second)
	defer cancel()
	if ev.IP == "" {
		ev.IP = ClientIP(ctx)
	}
	var user *string
	if ev.UserID != "" {
		user = &ev.UserID
	}
	if _, err := q.Exec(ctx,
		`INSERT INTO auth_audit_log (user_id, event, reason, email_hash, network) VALUES ($1::uuid,$2,$3,$4,$5)`,
		user, ev.Name, ev.Reason, EmailHash(ev.Email), Network(ev.IP)); err != nil {
		slog.Error("auth audit: could not record event", "event", ev.Name, "err", err)
	}
}

// EmailHash is a short one-way fingerprint of an email address: enough to see
// repeated guesses at the same address, not enough to recover it.
func EmailHash(email string) string {
	if email == "" {
		return ""
	}
	sum := sha256.Sum256([]byte("auth-audit|" + email))
	return hex.EncodeToString(sum[:])[:16]
}

// Network reduces an address to an IPv4 /24 or an IPv6 /48, or "" when it is
// not an address.
func Network(ip string) string {
	p := net.ParseIP(ip)
	if p == nil {
		return ""
	}
	if v4 := p.To4(); v4 != nil {
		return v4.Mask(net.CIDRMask(24, 32)).String() + "/24"
	}
	return p.Mask(net.CIDRMask(48, 128)).String() + "/48"
}

// Entry is one event as a member sees it in their own sign-in activity.
type Entry struct {
	Event   string    `json:"event"`
	Reason  string    `json:"reason"`
	Network string    `json:"network"`
	At      time.Time `json:"at"`
}

// Rows is the part of a pool that Recent needs.
type Rows interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
}

// shown are the events a member is shown about their own account: sign-ins,
// failed attempts and password or session changes. Sign-up, e-mail checks and
// "forgot password" requests are left out because they are not what someone
// looking for a break-in needs to see.
var shown = []string{LoginOK, LoginFailed, PasswordChanged, PasswordChangeFailed, PasswordReset, TokenReuse, LogoutAll}

// Recent returns a member's own latest events, newest first. It never reads
// anyone else's, and never returns the e-mail hash.
func Recent(ctx context.Context, q Rows, userID string, limit int) ([]Entry, error) {
	rows, err := q.Query(ctx, `
		SELECT event, reason, network, created_at FROM auth_audit_log
		 WHERE user_id=$1::uuid AND event = ANY($2)
		 ORDER BY id DESC LIMIT $3`, userID, shown, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Entry{}
	for rows.Next() {
		var e Entry
		if err := rows.Scan(&e.Event, &e.Reason, &e.Network, &e.At); err != nil {
			return nil, err
		}
		out = append(out, e)
	}
	return out, rows.Err()
}
