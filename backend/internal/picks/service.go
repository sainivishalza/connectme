package picks

import (
	"context"
	"errors"
	"time"

	"connectme/internal/users"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Hints say why a member has no picks that they can do something about.
const (
	HintNoGoal  = "no_goal"
	HintFewTags = "few_tags"
)

// maxPicks is how many members a day holds.
const maxPicks = 3

// candidatePool caps how many members are scored for one viewer: enough to rank
// well, and a bound on the work one first read can cause.
const candidatePool = 500

// Pick is one member chosen for a viewer for one day. ID is the pick's own
// identifier: it names this viewer, this day and this member, and means nothing
// anywhere else.
type Pick struct {
	ID       string
	TargetID string
	Position int
	// State is what the viewer has done about the pick: "new", "liked",
	// "superliked", "passed" or "matched".
	State string
}

// Day is a viewer's picks for one pick day.
type Day struct {
	Day   string
	Hint  string
	Picks []Pick
}

// Service chooses and remembers each member's daily picks.
type Service struct {
	db  *pgxpool.Pool
	now func() time.Time
}

func NewService(db *pgxpool.Pool) *Service { return NewServiceAt(db, time.Now) }

// NewServiceAt is NewService with a clock, so tests can cross the day boundary.
func NewServiceAt(db *pgxpool.Pool, now func() time.Time) *Service {
	return &Service{db: db, now: now}
}

// Today returns the viewer's picks for the current pick day, choosing them on
// the first call. Whoever has since become someone the viewer must not be shown
// (banned, Invisible, blocked, or in Hotel mode at a hotel the viewer is not at)
// is left out, and nobody takes their place.
func (s *Service) Today(ctx context.Context, viewerID string) (Day, error) {
	day := PickDay(s.now())
	out := Day{Day: day, Picks: []Pick{}}

	me, err := s.person(ctx, viewerID)
	if err != nil {
		return out, err
	}
	switch {
	case normalize(me.Goal) == "":
		out.Hint = HintNoGoal
		return out, nil
	case countShared(me.Tags, me.Tags) < minShared:
		out.Hint = HintFewTags
		return out, nil
	}
	if err := s.choose(ctx, viewerID, day, me); err != nil {
		return out, err
	}
	out.Picks, err = s.load(ctx, viewerID, day)
	return out, err
}

func (s *Service) person(ctx context.Context, userID string) (Person, error) {
	var p Person
	var goal *string
	err := s.db.QueryRow(ctx, `
		SELECT d.goal, pr.tags FROM profiles pr LEFT JOIN profile_details d ON d.user_id = pr.user_id
		 WHERE pr.user_id = $1::uuid`, userID).Scan(&goal, &p.Tags)
	if errors.Is(err, pgx.ErrNoRows) {
		return p, users.ErrNotFound
	}
	if goal != nil {
		p.Goal = *goal
	}
	return p, err
}

// choose makes the viewer's picks for the day if nobody has yet. The run row is
// inserted first: a second reader at the same moment waits on it, then finds
// the first reader's picks.
func (s *Service) choose(ctx context.Context, viewerID, day string, me Person) error {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }() // after a commit this does nothing
	tag, err := tx.Exec(ctx, `INSERT INTO daily_pick_runs (viewer_id, pick_day) VALUES ($1::uuid, $2::date) ON CONFLICT DO NOTHING`, viewerID, day)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 1 {
		cands, err := s.candidates(ctx, tx, viewerID, me)
		if err != nil {
			return err
		}
		for i, c := range Choose(viewerID, day, me, cands, maxPicks) {
			if _, err := tx.Exec(ctx, `INSERT INTO daily_picks (viewer_id, pick_day, position, target_id) VALUES ($1::uuid, $2::date, $3, $4::uuid)`,
				viewerID, day, i+1, c.ID); err != nil {
				return err
			}
		}
	}
	return tx.Commit(ctx)
}

// showableSQL is true for a member the viewer ($1) may be shown at all right now.
// It is checked when picks are made and again every time they are read.
var showableSQL = `
	u.is_verified AND NOT u.is_banned AND NOT p.invisible
	AND ` + users.NotBlockedSQL("p.user_id", "$1::uuid") + `
	AND (p.mode <> 'hotel' OR EXISTS (
	      SELECT 1 FROM hotel_checkins a JOIN hotel_checkins b ON b.hotel_id = a.hotel_id
	       WHERE a.user_id = $1::uuid AND b.user_id = p.user_id
	         AND a.checked_out_at IS NULL AND a.auto_delete_at > NOW()
	         AND b.checked_out_at IS NULL AND b.auto_delete_at > NOW()))`

// maxDistanceM is how far apart two members with known locations may be.
const maxDistanceM = 100000

func (s *Service) candidates(ctx context.Context, tx pgx.Tx, viewerID string, me Person) ([]Candidate, error) {
	rows, err := tx.Query(ctx, `
		SELECT p.user_id::text, p.last_active, d.goal, p.tags
		  FROM profiles p
		  JOIN users u ON u.id = p.user_id
		  JOIN profile_details d ON d.user_id = p.user_id
		  LEFT JOIN profiles mine ON mine.user_id = $1::uuid
		 WHERE p.user_id <> $1::uuid AND d.goal = $2 AND p.tags && $3::text[]
		   AND `+showableSQL+`
		   AND NOT EXISTS (SELECT 1 FROM swipes w WHERE w.actor_id = $1::uuid AND w.target_id = p.user_id)
		   AND NOT EXISTS (SELECT 1 FROM swipes w WHERE w.actor_id = p.user_id AND w.target_id = $1::uuid AND w.action = 'pass')
		   AND NOT EXISTS (SELECT 1 FROM matches m
		                    WHERE (m.user1_id = $1::uuid AND m.user2_id = p.user_id)
		                       OR (m.user2_id = $1::uuid AND m.user1_id = p.user_id))
		   AND (mine.location IS NULL OR p.location IS NULL OR ST_DWithin(p.location, mine.location, $4::float8))
		 ORDER BY p.last_active DESC
		 LIMIT $5`, viewerID, normalize(me.Goal), normalized(me.Tags), maxDistanceM, candidatePool)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Candidate
	for rows.Next() {
		var c Candidate
		if err := rows.Scan(&c.ID, &c.LastActive, &c.Goal, &c.Tags); err != nil {
			return nil, err
		}
		out = append(out, c)
	}
	return out, rows.Err()
}

func normalized(tags []string) []string {
	out := []string{}
	for _, t := range tags {
		if t = normalize(t); t != "" {
			out = append(out, t)
		}
	}
	return out
}

// load reads the day's picks, leaving out anyone who may no longer be shown.
func (s *Service) load(ctx context.Context, viewerID, day string) ([]Pick, error) {
	rows, err := s.db.Query(ctx, `
		SELECT k.id::text, k.target_id::text, k.position,
		       CASE WHEN EXISTS (SELECT 1 FROM matches m WHERE m.status = 'matched'
		                          AND ((m.user1_id = k.viewer_id AND m.user2_id = k.target_id)
		                            OR (m.user2_id = k.viewer_id AND m.user1_id = k.target_id))) THEN 'matched'
		            ELSE COALESCE((SELECT CASE w.action WHEN 'like' THEN 'liked' WHEN 'superlike' THEN 'superliked' ELSE 'passed' END
		                             FROM swipes w WHERE w.actor_id = k.viewer_id AND w.target_id = k.target_id), 'new') END
		  FROM daily_picks k
		  JOIN profiles p ON p.user_id = k.target_id
		  JOIN users u ON u.id = k.target_id
		 WHERE k.viewer_id = $1::uuid AND k.pick_day = $2::date AND `+showableSQL+`
		 ORDER BY k.position`, viewerID, day)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Pick{}
	for rows.Next() {
		var p Pick
		if err := rows.Scan(&p.ID, &p.TargetID, &p.Position, &p.State); err != nil {
			return nil, err
		}
		out = append(out, p)
	}
	return out, rows.Err()
}

// ErrNotFound is returned for a pick that is not the viewer's, is not today's,
// or whose member may not be shown any more. The three look the same on purpose.
var ErrNotFound = errors.New("pick not found")

// SwipeRef returns the profile reference to swipe on for one of the viewer's
// picks today. It is for the server's own use and is never sent to the app.
func (s *Service) SwipeRef(ctx context.Context, viewerID, pickID string) (string, error) {
	if _, err := uuid.Parse(pickID); err != nil {
		return "", ErrNotFound
	}
	var ref string
	err := s.db.QueryRow(ctx, `
		SELECT p.public_ref::text
		  FROM daily_picks k
		  JOIN profiles p ON p.user_id = k.target_id
		  JOIN users u ON u.id = k.target_id
		 WHERE k.id = $2::uuid AND k.viewer_id = $1::uuid AND k.pick_day = $3::date AND `+showableSQL, viewerID, pickID, PickDay(s.now())).Scan(&ref)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", ErrNotFound
	}
	return ref, err
}

// Tags returns a member's own interests, for the cards of their picks.
func (s *Service) Tags(ctx context.Context, userID string) ([]string, error) {
	p, err := s.person(ctx, userID)
	return p.Tags, err
}
