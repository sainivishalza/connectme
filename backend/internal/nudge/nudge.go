// Package nudge sends one gentle reminder to both people of a match that has gone
// quiet. It is deliberately small: a match is nudged once, ever, after 24 hours of
// silence and only while the silence is less than a week old (a conversation that
// died long ago is not woken up). The reminder is the generic "a match is waiting"
// push: no names, no text, and it follows each person's match-notification setting
// and quiet hours because it goes through the same delivery as every other push.
package nudge

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"connectme/internal/push"
	"connectme/pkg/metrics"

	"github.com/jackc/pgx/v5/pgxpool"
	"go.mongodb.org/mongo-driver/v2/bson"
	"go.mongodb.org/mongo-driver/v2/mongo"
	"go.mongodb.org/mongo-driver/v2/mongo/options"
)

const (
	// Silence is how long nothing must have been said before the reminder.
	Silence = 24 * time.Hour
	// Stale is how old the silence may be: past it the conversation is left alone.
	Stale = 7 * 24 * time.Hour

	horizon = 30 * 24 * time.Hour // matches older than this are never looked at
	batch   = 500
)

type Service struct {
	db       *pgxpool.Pool
	messages *mongo.Collection
	notifier push.Notifier
	enabled  func(context.Context) bool
	now      func() time.Time
}

// NewService takes the admin switch as a function so it is read on every run.
func NewService(db *pgxpool.Pool, mdb *mongo.Database, n push.Notifier, enabled func(context.Context) bool) *Service {
	return &Service{db: db, messages: mdb.Collection("chat_messages"), notifier: n, enabled: enabled, now: time.Now}
}

// RunOnce sends the reminders that are due and returns how many matches were nudged.
func (s *Service) RunOnce(ctx context.Context) (int, error) {
	if s.notifier == nil || s.enabled == nil || !s.enabled(ctx) {
		return 0, nil
	}
	now := s.now()
	rows, err := s.db.Query(ctx, `
		SELECT m.id::text, m.user1_id::text, m.user2_id::text, m.created_at
		  FROM matches m
		  JOIN users a ON a.id = m.user1_id AND a.is_verified AND NOT a.is_banned
		  JOIN users b ON b.id = m.user2_id AND b.is_verified AND NOT b.is_banned
		 WHERE m.status = 'matched' AND m.created_at <= $1 AND m.created_at > $2
		   AND NOT EXISTS (SELECT 1 FROM match_nudges n WHERE n.match_id = m.id)
		   AND NOT EXISTS (SELECT 1 FROM blocks bl
		                    WHERE (bl.blocker_id = m.user1_id AND bl.blocked_id = m.user2_id)
		                       OR (bl.blocker_id = m.user2_id AND bl.blocked_id = m.user1_id))
		 ORDER BY m.created_at DESC
		 LIMIT $3`, now.Add(-Silence), now.Add(-horizon), batch)
	if err != nil {
		return 0, err
	}
	type cand struct {
		id, u1, u2 string
		created    time.Time
	}
	var cands []cand
	for rows.Next() {
		var c cand
		if err := rows.Scan(&c.id, &c.u1, &c.u2, &c.created); err != nil {
			rows.Close()
			return 0, err
		}
		cands = append(cands, c)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return 0, err
	}

	sent := 0
	for _, c := range cands {
		last, err := s.lastActivity(ctx, c.id, c.created)
		if err != nil {
			slog.Warn("nudge: could not read the conversation", "err", err)
			continue
		}
		if last.After(now.Add(-Silence)) || !last.After(now.Add(-Stale)) {
			continue
		}
		// Claim first: a reminder that is claimed and then lost is better than one sent twice.
		tag, err := s.db.Exec(ctx, `INSERT INTO match_nudges (match_id) VALUES ($1::uuid) ON CONFLICT DO NOTHING`, c.id)
		if err != nil {
			return sent, err
		}
		if tag.RowsAffected() == 0 {
			continue
		}
		s.notifier.Notify(ctx, c.u1, push.KindNudge, c.id)
		s.notifier.Notify(ctx, c.u2, push.KindNudge, c.id)
		metrics.Event("match_nudged")
		sent++
	}
	return sent, nil
}

// lastActivity is the time of the latest message, or of the match itself when
// nothing was ever said.
func (s *Service) lastActivity(ctx context.Context, matchID string, matchedAt time.Time) (time.Time, error) {
	var doc struct {
		CreatedAt time.Time `bson:"created_at"`
	}
	err := s.messages.FindOne(ctx, bson.M{"match_id": matchID},
		options.FindOne().SetSort(bson.D{{Key: "_id", Value: -1}}).SetProjection(bson.M{"created_at": 1})).Decode(&doc)
	if errors.Is(err, mongo.ErrNoDocuments) {
		return matchedAt, nil
	}
	if err != nil {
		return time.Time{}, err
	}
	if doc.CreatedAt.After(matchedAt) {
		return doc.CreatedAt, nil
	}
	return matchedAt, nil
}

// StartJob runs RunOnce every interval until ctx ends.
func (s *Service) StartJob(ctx context.Context, interval time.Duration) {
	go func() {
		t := time.NewTicker(interval)
		defer t.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-t.C:
				if _, err := s.RunOnce(ctx); err != nil {
					slog.Warn("nudge: run failed", "err", err)
				}
			}
		}
	}()
}
