// Package paths is Crossed paths: members who chose it, who were near each other in the
// same two-hour window while the app was open, see each other for 48 hours.
//
// It is built to know as little as it can. It records only for a member who opted in
// and is in Open mode, only when the app is open and already sends a location (there is
// no background location), and only the grid cell (the same 0.01 degree cell, about
// 1.1 km, that the app never locates anyone more precisely than) and the two-hour
// window. What a member is shown says "hours", "day" or "days", never a clock time, a
// place or a count. Everything is deleted after 48 hours, when the member turns it off,
// and with the account.
package paths

import (
	"context"
	"errors"
	"math"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	// CellDeg is the grid: the same size as users' snap grid, so crossing is never more
	// precise than the app already is.
	CellDeg = 0.01
	// KeepHours is how long a point is kept and how far back crossings are looked for.
	KeepHours = 48
	// maxResults caps the list.
	maxResults = 50
)

// ErrNotFound is returned for a request about something that does not exist.
var ErrNotFound = errors.New("not found")

// Service stores and compares the points.
type Service struct {
	db  *pgxpool.Pool
	now func() time.Time
}

// NewService builds the service.
func NewService(db *pgxpool.Pool) *Service { return &Service{db: db, now: time.Now} }

// Enabled reports whether the member chose Crossed paths.
func (s *Service) Enabled(ctx context.Context, userID string) (bool, error) {
	var on bool
	err := s.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM path_optins WHERE user_id = $1::uuid)`, userID).Scan(&on)
	return on, err
}

// SetEnabled is the member's choice. Turning it off deletes every point stored about
// them and the choice itself, in one transaction.
func (s *Service) SetEnabled(ctx context.Context, userID string, on bool) error {
	if on {
		_, err := s.db.Exec(ctx, `INSERT INTO path_optins (user_id) VALUES ($1::uuid) ON CONFLICT DO NOTHING`, userID)
		return err
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if _, err := tx.Exec(ctx, `DELETE FROM path_points WHERE user_id = $1::uuid`, userID); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `DELETE FROM path_optins WHERE user_id = $1::uuid`, userID); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

// cell is the grid cell a coordinate falls in.
func cell(v float64) int { return int(math.Floor(v / CellDeg)) }

// Record notes that the member's app was open here, now. It stores a point only for a
// member who opted in and is in Open mode and not Invisible: the decision and the write
// are one statement, so an anonymous member is never recorded. The caller must not let a
// failure here fail the location update.
func (s *Service) Record(ctx context.Context, userID string, lat, lng float64) error {
	if lat < -90 || lat > 90 || lng < -180 || lng > 180 {
		return nil
	}
	_, err := s.db.Exec(ctx, `
		INSERT INTO path_points (user_id, cell_lat, cell_lng, window_start)
		SELECT $1::uuid, $2::int, $3::int, date_bin('2 hours', NOW(), TIMESTAMPTZ '2000-01-01')
		  FROM path_optins o JOIN profiles p ON p.user_id = o.user_id
		 WHERE o.user_id = $1::uuid AND p.mode = 'open' AND NOT p.invisible
		ON CONFLICT DO NOTHING`, userID, cell(lat), cell(lng))
	return err
}

// Crossing is one person the member crossed paths with, and how long ago in three steps.
type Crossing struct {
	UserID string
	When   string
}

// whenLabel says how long ago a window was, in steps and never as a time. A window is two
// hours long, so "hours" is the last few hours, "day" the last day and "days" the one
// before.
func whenLabel(now, windowStart time.Time) string {
	switch age := now.Sub(windowStart); {
	case age < 6*time.Hour:
		return "hours"
	case age < 24*time.Hour:
		return "day"
	}
	return "days"
}

// Crossings lists who the member crossed paths with in the last 48 hours, newest first,
// one entry per person. Both people must have opted in and be in Open mode now, neither
// blocked the other, they are not banned, and the member has not already passed on or
// matched with them. The list is empty for a member who did not opt in themselves: it
// works both ways.
func (s *Service) Crossings(ctx context.Context, viewerID string) ([]Crossing, error) {
	rows, err := s.db.Query(ctx, `
		SELECT other.user_id::text, MAX(other.window_start)
		  FROM path_points me
		  JOIN path_points other
		    ON other.window_start = me.window_start
		   AND other.user_id <> me.user_id
		   AND other.cell_lat BETWEEN me.cell_lat - 1 AND me.cell_lat + 1
		   AND other.cell_lng BETWEEN me.cell_lng - 1 AND me.cell_lng + 1
		  JOIN path_optins oo ON oo.user_id = other.user_id
		  JOIN profiles op ON op.user_id = other.user_id AND op.mode = 'open' AND NOT op.invisible
		  JOIN users ou ON ou.id = other.user_id AND ou.is_verified AND NOT ou.is_banned
		 WHERE me.user_id = $1::uuid
		   AND me.window_start > NOW() - make_interval(hours => $2::int)
		   AND EXISTS (SELECT 1 FROM path_optins mo WHERE mo.user_id = me.user_id)
		   AND EXISTS (SELECT 1 FROM profiles mp WHERE mp.user_id = me.user_id AND mp.mode = 'open' AND NOT mp.invisible)
		   AND NOT EXISTS (SELECT 1 FROM blocks b
		                    WHERE (b.blocker_id = me.user_id AND b.blocked_id = other.user_id)
		                       OR (b.blocker_id = other.user_id AND b.blocked_id = me.user_id))
		   AND NOT EXISTS (SELECT 1 FROM swipes sw WHERE sw.actor_id = me.user_id AND sw.target_id = other.user_id)
		   AND NOT EXISTS (SELECT 1 FROM matches m
		                    WHERE m.status = 'matched'
		                      AND ((m.user1_id = me.user_id AND m.user2_id = other.user_id)
		                        OR (m.user1_id = other.user_id AND m.user2_id = me.user_id)))
		 GROUP BY other.user_id
		 ORDER BY MAX(other.window_start) DESC
		 LIMIT $3::int`, viewerID, KeepHours, maxResults)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	now := s.now()
	var out []Crossing
	for rows.Next() {
		var id string
		var w time.Time
		if err := rows.Scan(&id, &w); err != nil {
			return nil, err
		}
		out = append(out, Crossing{UserID: id, When: whenLabel(now, w)})
	}
	return out, rows.Err()
}

// OnLocation is what the users service calls after a member's location was saved. It is
// meant to be installed with users.Service.SetLocationObserver; a failure is ignored by
// the caller.
func (s *Service) OnLocation(flagOn func(context.Context) bool) func(context.Context, string, float64, float64) {
	return func(ctx context.Context, userID string, lat, lng float64) {
		if flagOn != nil && !flagOn(ctx) {
			return // the admin switch is off: nothing is recorded
		}
		_ = s.Record(ctx, userID, lat, lng)
	}
}
