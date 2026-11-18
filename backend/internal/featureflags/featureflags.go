// Package featureflags is the switchboard for optional features. Every feature
// in the registry can be turned on or off from the admin panel while the server
// runs; a route behind a gate answers 404 while its feature is off, and the app
// asks GET /features which ones to show.
//
// Core features (sign-in, profiles, matching, chat, hotel mode, safety,
// payments) are not in the registry on purpose: nobody should be able to
// switch them off by accident.
//
// A feature is effective only when the deployment can actually run it (for
// example Live needs LiveKit) and its switch is on. The switch defaults come
// from the registry below.
package featureflags

import (
	"connectme/internal/staffaudit"
	"context"
	"errors"
	"sort"
	"sync"
	"time"

	"connectme/pkg/config"

	"github.com/jackc/pgx/v5/pgxpool"
)

var (
	ErrUnknown      = errors.New("unknown feature")
	ErrUnavailable  = errors.New("this server cannot run that feature")
	ErrNeedsConfirm = errors.New("confirm to switch this feature on")
)

// Feature describes one switchable feature.
type Feature struct {
	Key         string `json:"key"`
	Title       string `json:"title"`
	Description string `json:"description"`
	Group       string `json:"group"`
	Default     bool   `json:"default"`
	// Risk, when set, is shown before the feature is switched on and the
	// request must carry confirm=true.
	Risk string `json:"risk,omitempty"`
	// needs returns why this deployment cannot run the feature, or "".
	needs func(config.Config) string
}

func needsLiveKit(c config.Config) string {
	if c.LiveKitURL == "" {
		return "LiveKit is not configured on this server (LIVEKIT_URL)."
	}
	return ""
}

// registry is the list of switchable features, in the order the admin panel
// shows them.
func registry() []Feature {
	return []Feature{
		{Key: "calls", Title: "Calls", Description: "Voice and video calls between matches.", Group: "Video and voice", Default: true, needs: needsLiveKit},
		{Key: "video", Title: "Short videos and reels", Description: "A feed of short clips and a video on the profile.", Group: "Video and voice", Default: false,
			needs: func(c config.Config) string {
				if !c.EnableVideo {
					return "Videos are not enabled on this server (ENABLE_VIDEO and a video scanner)."
				}
				return ""
			},
			Risk: "Videos need a real video scanner in production. Switch on only when one is configured."},
		{Key: "social", Title: "Moments, Little Universe, missed connections", Description: "Posts from people nearby and at your venue.", Group: "Social", Default: true},
		{Key: "communities", Title: "Nearby groups", Description: "Interest groups near you and for a hotel's guests.", Group: "Social", Default: true},
		{Key: "forums", Title: "Forums", Description: "Boards for advice, travel tips and city chat.", Group: "Social", Default: true},
		{Key: "follows", Title: "Follows", Description: "Follow members and see who follows you.", Group: "Social", Default: true},
		{Key: "groups", Title: "Group dates", Description: "Double and group dates with shared planning.", Group: "Dating", Default: true},
		{Key: "random", Title: "Random chat", Description: "Anonymous one-to-one chat with someone new.", Group: "Dating", Default: true},
		{Key: "daily_picks", Title: "Daily picks", Description: "Up to three members chosen for each member every day, from a shared goal and shared interests.", Group: "Dating", Default: false},
		{Key: "paths", Title: "Crossed paths", Description: "Members who chose it see who was near them, in the same two-hour window, in the last 48 hours. Records only while the app is open, and nothing for anyone who did not opt in.", Group: "Dating", Default: false},
		{Key: "nudge", Title: "Gentle nudge", Description: "One reminder to both people of a match that has been silent for a day. Generic wording, follows each person's match notifications and quiet hours, and is sent once per match.", Group: "Dating", Default: false},
		{Key: "games", Title: "Games", Description: "Truth or dare, would-you-rather, quizzes and masked rooms.", Group: "Dating", Default: true},
		{Key: "quiz", Title: "Compatibility quiz", Description: "Answer questions and see how well you match before photos.", Group: "Dating", Default: true},
		{Key: "chapters", Title: "Profile stories", Description: "Short written chapters on a profile.", Group: "Profile", Default: true},
		{Key: "levels", Title: "Levels and leaderboards", Description: "Charm and supporter levels from gifts.", Group: "Profile", Default: true},
		{Key: "sponsors", Title: "Sponsored cards", Description: "Sponsored placements in the feed.", Group: "Business", Default: true},
		{Key: "analytics", Title: "Purchase analytics", Description: "Counts paywall and purchase steps (which offer was shown, which plan was picked) to see what members find worth buying. First-party, no messages or profile content.", Group: "Business", Default: false},
		{Key: "investors", Title: "Investor board", Description: "Public ownership board and pledges.", Group: "Business", Default: false,
			needs: func(c config.Config) string {
				if !c.EnableInvestors {
					return "The investor board is not enabled on this server (ENABLE_INVESTORS)."
				}
				return ""
			},
			Risk: "How equity is offered needs legal approval in your country. Switch on only with sign-off."},
	}
}

// Status is a feature plus its current state, for the admin panel.
type Status struct {
	Feature
	Enabled     bool       `json:"enabled"`
	Available   bool       `json:"available"`
	Unavailable string     `json:"unavailable_reason,omitempty"`
	ChangedAt   *time.Time `json:"changed_at,omitempty"`
	ChangedBy   string     `json:"changed_by,omitempty"`
}

type override struct {
	enabled bool
	at      time.Time
	by      string
}

// Service reads and writes the switches.
type Service struct {
	db       *pgxpool.Pool
	features []Feature
	byKey    map[string]Feature
	reason   map[string]string // key -> why the deployment cannot run it
	ttl      time.Duration

	mu     sync.Mutex
	cache  map[string]override
	loaded time.Time
	ok     bool
}

// New builds the service. ttl is how long a node may use what it read before
// asking the database again (0 = always ask); a switch made on another server
// shows up within that time.
func New(db *pgxpool.Pool, cfg config.Config, ttl time.Duration) *Service {
	s := &Service{db: db, ttl: ttl, features: registry(), byKey: map[string]Feature{}, reason: map[string]string{}}
	for _, f := range s.features {
		s.byKey[f.Key] = f
		if f.needs != nil {
			s.reason[f.Key] = f.needs(cfg)
		}
	}
	return s
}

// load returns the overrides, from memory when fresh. If the database cannot
// be read the last known answer is kept; with none, the registry defaults.
func (s *Service) load(ctx context.Context) map[string]override {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.ok && s.ttl > 0 && time.Since(s.loaded) < s.ttl {
		return s.cache
	}
	rows, err := s.db.Query(ctx, `SELECT key, enabled, updated_at, COALESCE(updated_by::text,'') FROM feature_flags`)
	if err != nil {
		return s.cache
	}
	defer rows.Close()
	m := map[string]override{}
	for rows.Next() {
		var k string
		var o override
		if rows.Scan(&k, &o.enabled, &o.at, &o.by) == nil {
			m[k] = o
		}
	}
	if rows.Err() != nil {
		return s.cache
	}
	s.cache, s.loaded, s.ok = m, time.Now(), true
	return m
}

func (s *Service) effective(f Feature, o map[string]override) bool {
	if s.reason[f.Key] != "" {
		return false
	}
	if v, ok := o[f.Key]; ok {
		return v.enabled
	}
	return f.Default
}

// Enabled reports whether the feature is on right now. An unknown key is off.
func (s *Service) Enabled(ctx context.Context, key string) bool {
	f, ok := s.byKey[key]
	if !ok {
		return false
	}
	return s.effective(f, s.load(ctx))
}

// Effective returns every feature's state, for the app.
func (s *Service) Effective(ctx context.Context) map[string]bool {
	o := s.load(ctx)
	out := make(map[string]bool, len(s.features))
	for _, f := range s.features {
		out[f.Key] = s.effective(f, o)
	}
	return out
}

// List returns every feature with its state, for the admin panel.
func (s *Service) List(ctx context.Context) []Status {
	o := s.load(ctx)
	out := make([]Status, 0, len(s.features))
	for _, f := range s.features {
		st := Status{Feature: f, Enabled: s.effective(f, o), Available: s.reason[f.Key] == "", Unavailable: s.reason[f.Key]}
		if v, ok := o[f.Key]; ok {
			at := v.at
			st.ChangedAt, st.ChangedBy = &at, v.by
		}
		out = append(out, st)
	}
	return out
}

// Keys returns all known feature keys, sorted.
func (s *Service) Keys() []string {
	ks := make([]string, 0, len(s.features))
	for _, f := range s.features {
		ks = append(ks, f.Key)
	}
	sort.Strings(ks)
	return ks
}

// Set switches a feature on or off and records who did it in the staff audit
// log. Switching a risky feature on needs confirm=true; a feature this server
// cannot run cannot be switched on.
func (s *Service) Set(ctx context.Context, actorID, actorRole, key string, on, confirm bool) error {
	f, ok := s.byKey[key]
	if !ok {
		return ErrUnknown
	}
	if on && s.reason[key] != "" {
		return ErrUnavailable
	}
	if on && f.Risk != "" && !confirm {
		return ErrNeedsConfirm
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx) //nolint:errcheck
	if _, err := tx.Exec(ctx, `
		INSERT INTO feature_flags (key, enabled, updated_by, updated_at) VALUES ($1,$2,$3::uuid,NOW())
		ON CONFLICT (key) DO UPDATE SET enabled=EXCLUDED.enabled, updated_by=EXCLUDED.updated_by, updated_at=NOW()`,
		key, on, actorID); err != nil {
		return err
	}
	if err := staffaudit.Record(ctx, tx, staffaudit.Entry{Actor: actorID, Role: actorRole, Action: "feature_toggle", Detail: map[string]any{"feature": key, "enabled": on}}); err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return err
	}
	s.mu.Lock()
	s.loaded, s.ok = time.Time{}, false // this server sees the change at once
	s.mu.Unlock()
	return nil
}
