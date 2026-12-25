package privacy

import (
	"connectme/internal/reports"
	"context"
	"encoding/json"
	"time"
)

// Export is everything the server holds about a person, in a portable form.
// It deliberately contains no other person's data: counterparts appear only
// as the opaque refs the user already knows. Chat content is not here
// because it is end-to-end encrypted: it exists only on the user's devices.
type Export struct {
	GeneratedAt     time.Time        `json:"generated_at"`
	Account         map[string]any   `json:"account"`
	Profile         map[string]any   `json:"profile"`
	Details         map[string]any   `json:"profile_details"`
	Prompts         []map[string]any `json:"profile_prompts"`
	Visits          []map[string]any `json:"profile_visits_made"`
	CrossedPaths    map[string]any   `json:"crossed_paths"`
	Matches         []map[string]any `json:"matches"`
	Swipes          map[string]int   `json:"swipes"`
	Blocks          int              `json:"blocks"`
	BlockedContacts []map[string]any `json:"blocked_contacts"`
	Groups          []map[string]any `json:"groups"`
	Payments        []map[string]any `json:"payments"`
	Subscriptions   []map[string]any `json:"subscriptions"`
	Coins           map[string]any   `json:"coins"`
	Gifts           map[string]int   `json:"gifts"`
	Reports         map[string]int   `json:"reports"`
	Notes           []string         `json:"notes"`
}

func (s *Service) Export(ctx context.Context, userID string) (*Export, error) {
	ex := &Export{
		GeneratedAt: s.now().UTC(),
		Swipes:      map[string]int{},
		Notes: []string{
			"Chat messages are end-to-end encrypted and are stored only on your devices; the server cannot read or export them.",
			"Exact coordinates are held server-side to compute coarse distances and are included below only as a yes/no.",
		},
	}

	var email, role string
	var phone *string
	var dob, created time.Time
	var verified, banned bool
	var idVerified *time.Time
	err := s.db.QueryRow(ctx, `
		SELECT email, phone, date_of_birth, role, is_verified, is_banned, created_at, id_verified_at
		  FROM users WHERE id=$1::uuid`, userID).
		Scan(&email, &phone, &dob, &role, &verified, &banned, &created, &idVerified)
	if err != nil {
		return nil, ErrNotFound
	}
	ex.Account = map[string]any{
		"email": email, "phone": phone, "date_of_birth": dob.Format("2006-01-02"), "role": role,
		"email_verified": verified, "created_at": created, "id_verified": idVerified != nil,
	}

	var name, bio, intro, gender, mood, mode *string
	var tags []string
	var photos []byte
	var hasLoc, invisible, showSeen, showJoined, showVisits bool
	var lastSeen *time.Time
	err = s.db.QueryRow(ctx, `
		SELECT display_name, bio, intro, gender, mood, mode, tags, photos,
		       location IS NOT NULL, invisible, show_last_seen, last_seen_at, show_joined, show_visits
		  FROM profiles WHERE user_id=$1::uuid`, userID).
		Scan(&name, &bio, &intro, &gender, &mood, &mode, &tags, &photos, &hasLoc, &invisible, &showSeen, &lastSeen, &showJoined, &showVisits)
	if err == nil {
		var ph []map[string]any
		_ = json.Unmarshal(photos, &ph)
		ex.Profile = map[string]any{
			"display_name": name, "bio": bio, "intro": intro, "gender": gender,
			"mood": mood, "mode": mode, "tags": tags, "photo_count": len(ph), "has_location": hasLoc,
			"invisible": invisible, "show_last_seen": showSeen, "last_seen_at": lastSeen, "show_joined": showJoined, "show_visits": showVisits,
		}
	}

	// Rich profile fields and prompt answers (one row each; absent = never set).
	if rows, e := s.maps(ctx, `
		SELECT height_cm, job_title, education, hometown, zodiac, goal, kids, drinking, smoking, exercise, pets, languages
		  FROM profile_details WHERE user_id=$1::uuid`, userID); e == nil && len(rows) > 0 {
		ex.Details = rows[0]
	}
	ex.Prompts, _ = s.maps(ctx, `SELECT slot, prompt_key, answer FROM profile_prompts WHERE user_id=$1::uuid ORDER BY slot`, userID)
	if ex.Prompts == nil {
		ex.Prompts = []map[string]any{}
	}

	// Profile visits the member made (others' visits to them are those people's data).
	ex.Visits, _ = s.maps(ctx, `
		SELECT p.public_ref::text AS ref, v.last_visit_at AS at
		  FROM profile_visits v JOIN profiles p ON p.user_id = v.target_id
		 WHERE v.viewer_id = $1::uuid ORDER BY v.last_visit_at DESC LIMIT 100`, userID)
	if ex.Visits == nil {
		ex.Visits = []map[string]any{}
	}

	// Crossed paths: the choice, and the areas (grid cells about a kilometre wide, shown by
	// their middle) and two-hour windows kept for the last 48 hours. Never an exact position.
	var pathsOn bool
	_ = s.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM path_optins WHERE user_id = $1::uuid)`, userID).Scan(&pathsOn)
	points, _ := s.maps(ctx, `
		SELECT window_start AS window, (cell_lat + 0.5) * 0.01 AS area_lat, (cell_lng + 0.5) * 0.01 AS area_lng
		  FROM path_points WHERE user_id = $1::uuid ORDER BY window_start DESC LIMIT 100`, userID)
	if points == nil {
		points = []map[string]any{}
	}
	ex.CrossedPaths = map[string]any{"enabled": pathsOn, "points": points}

	ex.Matches, err = s.maps(ctx, `
		SELECT m.id::text AS match_id, m.mode, m.status, m.created_at, m.compat_score,
		       (SELECT public_ref::text FROM profiles p
		         WHERE p.user_id = CASE WHEN m.user1_id=$1::uuid THEN m.user2_id ELSE m.user1_id END) AS counterpart_ref
		  FROM matches m WHERE m.user1_id=$1::uuid OR m.user2_id=$1::uuid ORDER BY m.created_at DESC`, userID)
	if err != nil {
		return nil, err
	}

	rows, err := s.db.Query(ctx, `SELECT action, COUNT(*) FROM swipes WHERE actor_id=$1::uuid GROUP BY action`, userID)
	if err != nil {
		return nil, err
	}
	for rows.Next() {
		var a string
		var n int
		if err := rows.Scan(&a, &n); err != nil {
			rows.Close()
			return nil, err
		}
		ex.Swipes[a] = n
	}
	rows.Close()

	if err := s.db.QueryRow(ctx, `SELECT COUNT(*) FROM blocks WHERE blocker_id=$1::uuid AND NOT from_contact`, userID).Scan(&ex.Blocks); err != nil {
		return nil, err
	}
	if ex.BlockedContacts, err = s.maps(ctx, `
		SELECT hint, created_at FROM blocked_contacts WHERE user_id=$1::uuid ORDER BY created_at`, userID); err != nil {
		return nil, err
	}
	if ex.Groups, err = s.maps(ctx, `
		SELECT g.id::text AS group_id, g.name, g.type, g.activity, m.role, m.joined_at
		  FROM group_members m JOIN groups g ON g.id = m.group_id WHERE m.user_id=$1::uuid`, userID); err != nil {
		return nil, err
	}
	if ex.Payments, err = s.maps(ctx, `
		SELECT type, amount_cents, currency, status, coins, created_at
		  FROM payments WHERE user_id=$1::uuid ORDER BY created_at DESC`, userID); err != nil {
		return nil, err
	}
	if ex.Subscriptions, err = s.maps(ctx, `
		SELECT tier, status, started_at, expires_at, cancel_at_period_end
		  FROM subscriptions WHERE user_id=$1::uuid ORDER BY started_at DESC`, userID); err != nil {
		return nil, err
	}

	var balance int64
	var entries int
	if err := s.db.QueryRow(ctx,
		`SELECT COALESCE(SUM(delta),0)::bigint, COUNT(*) FROM coin_ledger WHERE user_id=$1::uuid`, userID).
		Scan(&balance, &entries); err != nil {
		return nil, err
	}
	ex.Coins = map[string]any{"balance": balance, "ledger_entries": entries}

	var sent, received, filed, against int
	if err := s.db.QueryRow(ctx, `
		SELECT (SELECT COUNT(*) FROM gifts_sent WHERE from_user=$1::uuid),
		       (SELECT COUNT(*) FROM gifts_sent WHERE to_user=$1::uuid),
		       (SELECT COUNT(*) FROM reports WHERE reporter_id=$1::uuid),
		       (SELECT COUNT(*) FROM reports WHERE reported_id=$1::uuid AND NOT (reason = ANY($2::text[])))`, userID, reports.AdminOnlyReasons()).
		Scan(&sent, &received, &filed, &against); err != nil {
		return nil, err
	}
	ex.Gifts = map[string]int{"sent": sent, "received": received}
	ex.Reports = map[string]int{"filed_by_you": filed, "about_you": against}
	return ex, nil
}

// maps runs a query and returns each row as a column-name keyed map.
func (s *Service) maps(ctx context.Context, sql string, args ...any) ([]map[string]any, error) {
	rows, err := s.db.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	cols := rows.FieldDescriptions()
	out := []map[string]any{}
	for rows.Next() {
		vals, err := rows.Values()
		if err != nil {
			return nil, err
		}
		m := make(map[string]any, len(cols))
		for i, c := range cols {
			m[c.Name] = vals[i]
		}
		out = append(out, m)
	}
	return out, rows.Err()
}
