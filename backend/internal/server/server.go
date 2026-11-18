// Package server wires configuration, connectors and routes into an http.Server.
package server

import (
	"connectme/internal/analytics"
	"connectme/internal/authaudit"
	"connectme/internal/retention"
	"context"
	"log/slog"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"

	"connectme/internal/admin"
	"connectme/internal/aiclient"
	"connectme/internal/audio"
	"connectme/internal/auth"
	"connectme/internal/calls"
	"connectme/internal/chapters"
	"connectme/internal/chat"
	"connectme/internal/communities"
	"connectme/internal/csam"
	"connectme/internal/digest"
	"connectme/internal/featureflags"
	"connectme/internal/follows"
	"connectme/internal/forums"
	"connectme/internal/games"
	"connectme/internal/geo"
	"connectme/internal/gifs"
	"connectme/internal/groups"
	"connectme/internal/idcheck"
	"connectme/internal/investors"
	"connectme/internal/levels"
	"connectme/internal/live"
	"connectme/internal/livekit"
	"connectme/internal/matching"
	"connectme/internal/nudge"
	"connectme/internal/moderation"
	"connectme/internal/paths"
	"connectme/internal/payments"
	"connectme/internal/picks"
	"connectme/internal/privacy"
	"connectme/internal/push"
	"connectme/internal/quiz"
	"connectme/internal/random"
	"connectme/internal/safety"
	"connectme/internal/scamcheck"
	"connectme/internal/signal"
	"connectme/internal/social"
	"connectme/internal/sounds"
	"connectme/internal/sponsors"
	"connectme/internal/users"
	"connectme/internal/videos"
	"connectme/pkg/config"
	"connectme/pkg/database"
	"connectme/pkg/errtrack"
	"connectme/pkg/metrics"
	"connectme/pkg/middleware"

	"github.com/go-chi/chi/v5"
	chimw "github.com/go-chi/chi/v5/middleware"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Deps are the connected backing services shared by all feature modules.
type Deps struct {
	Cfg   config.Config
	PG    *pgxpool.Pool
	Redis *database.Redis
	Mongo *database.Mongo
	Push  push.Provider // optional override (tests); otherwise built from Cfg
	CSAM  csam.Scanner  // optional override (tests); otherwise built from Cfg.CSAMProvider
}

func New(d Deps) *http.Server {
	// Live streams and audio rooms are removed from launch (decision 268). config.Load
	// already refuses this combination; checking again here means a Config built
	// some other way still cannot mount them on a production server.
	if d.Cfg.EnableLiveStreams && d.Cfg.IsProduction() {
		panic("ENABLE_LIVE_STREAMS must not be set in production (decision 268)")
	}
	// A member refused a staff-only route leaves a mark in the security audit trail.
	auth.SetDenialRecorder(func(r *http.Request, userID string) {
		authaudit.Record(authaudit.WithClientIP(r.Context(), middleware.ClientIP(r)), d.PG,
			authaudit.Event{UserID: userID, Name: authaudit.PermissionDenied, Reason: authaudit.ReasonStaffRoute})
	})
	r := chi.NewRouter()
	// Body-size caps are applied per route group (default 1 MiB), not globally,
	// because upload routes need a larger limit and nested caps cannot raise it.
	r.Use(metrics.HTTP, errtrack.Recoverer, middleware.SecurityHeaders, middleware.CORS(d.Cfg.AllowedOrigins),
		chimw.Timeout(30*time.Second), signal.Notify(d.Redis.Client))

	r.Get("/healthz", func(w http.ResponseWriter, _ *http.Request) {
		middleware.WriteJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})
	r.Get("/readyz", d.ready)

	if nets, err := middleware.ParseCIDRs(d.Cfg.TrustedProxies); err == nil {
		middleware.SetTrustedProxies(nets)
	}
	metrics.RegisterPool(d.PG)
	secret := []byte(d.Cfg.JWTSecret)
	flags := featureflags.New(d.PG, d.Cfg, time.Duration(d.Cfg.FeatureCacheMS)*time.Millisecond)
	tokens := newTokens(d)
	mailer := newMailer(d)
	svc := auth.NewService(d.PG, d.Redis.Client, tokens, mailer, secret, d.Cfg.JWTAccessExpiry)
	r.Mount("/auth", auth.Routes(svc, d.Redis.Client, secret))

	usersSvc := newUsers(d)
	pushSvc := newPush(d)
	r.With(flags.Gate("video")).Mount("/sounds", sounds.Routes(d.Redis.Client, secret))
	r.Mount("/scamcheck", scamcheck.Routes(scamcheck.NewService(d.PG, scamcheck.NewHTTPChecker(d.Cfg.AIServiceURL, d.Cfg.AIServiceKey)), d.Redis.Client, secret))
	r.Mount("/signal", signal.Routes(signal.NewService(d.PG), d.Redis.Client, secret))
	r.Mount("/digest", digest.Routes(digest.NewService(d.PG, plainSender{mailer}, secret, d.Cfg.AppURL), d.Redis.Client, secret))
	safetySvc := safety.NewService(d.PG, usersSvc, plainSender{mailer}, d.Cfg.AppURL)
	safetySvc.SetSMS(newSMS(d))
	r.Mount("/safety", safety.Routes(safetySvc, d.Redis.Client, secret))
	middleware.SetSessionCutoff(tokens.SessionCutoff)
	middleware.SetActivityHook(usersSvc.SeenHook(d.Redis.Client))
	r.Mount("/push", push.Routes(pushSvc, d.Redis.Client, secret))
	r.Mount("/users", users.Routes(usersSvc, d.Redis.Client, secret))
	r.Mount("/media", users.MediaRoutes(usersSvc, d.Redis.Client, secret))

	r.With(flags.Gate("analytics")).Mount("/analytics", analytics.Routes(analytics.NewService(d.PG), d.Redis.Client, secret))
	r.With(flags.Gate("quiz")).Mount("/quiz", quiz.Routes(quiz.NewService(d.PG), d.Redis.Client, secret))
	followsSvc := follows.NewService(d.PG, usersSvc)
	r.With(flags.Gate("follows")).Mount("/follows", follows.Routes(followsSvc, d.Redis.Client, secret))
	chatSvc := NewChat(d)
	if chatSvc != nil {
		chatSvc.SetNotifier(pushSvc)
	}
	matchSvc := matching.NewService(d.PG, usersSvc)
	matchSvc.SetNotifier(pushSvc)
	if ai := newAI(d); ai != nil {
		var hist matching.HistoryProvider
		if chatSvc != nil {
			hist = chatSvc
		}
		matchSvc.SetScorer(aiAdapter{ai}, hist)
	}
	r.Mount("/matching", matching.Routes(matchSvc, d.Redis.Client, secret))
	r.Mount("/geo", geo.Routes(NewGeo(d), d.Redis.Client, secret))
	if chatSvc != nil {
		r.Mount("/chat", chat.Routes(chatSvc, d.Redis.Client, secret))
	}
	var stripeClient payments.Stripe
	if d.Cfg.StripeSecretKey != "" {
		stripeClient = payments.NewHTTPStripe(d.Cfg.StripeSecretKey, d.Cfg.StripeAPIBase)
	}
	paySvc := payments.NewService(d.PG, usersSvc, stripeClient, payments.Config{
		WebhookSecret: d.Cfg.StripeWebhookSecret, SuccessURL: d.Cfg.CheckoutSuccessURL, CancelURL: d.Cfg.CheckoutCancelURL,
		AutomaticTax: d.Cfg.StripeAutomaticTax, TaxBehavior: d.Cfg.StripeTaxBehavior,
		TrialDays: d.Cfg.StripeTrialDays, AllowPromoCodes: d.Cfg.StripeAllowPromoCodes})
	r.Mount("/payments", payments.Routes(paySvc, d.Redis.Client, secret))
	r.With(flags.Gate("groups")).Mount("/groups", groups.Routes(groups.NewService(d.PG, usersSvc, groups.NewHTTPSuggester(d.Cfg.AIServiceURL, d.Cfg.AIServiceKey)),
		d.Redis.Client, secret))
	var liveSvc *live.Service
	var callSvc *calls.Service
	var audioSvc *audio.Service
	if d.Cfg.LiveKitURL != "" {
		lk := livekit.Client{WSURL: d.Cfg.LiveKitURL, APIKey: d.Cfg.LiveKitAPIKey, APISecret: d.Cfg.LiveKitAPISecret}
		callSvc = calls.NewService(d.PG, usersSvc, lk)
		callSvc.SetNotifier(pushSvc)
		r.With(flags.Gate("calls")).Mount("/calls", calls.Routes(callSvc, d.Redis.Client, secret))
		// Live streams and audio rooms are removed from launch (decision 268). The
		// code stays, but nothing mounts it unless ENABLE_LIVE_STREAMS is set, and
		// production refuses that setting. There is no admin switch for them.
		if d.Cfg.EnableLiveStreams {
			liveSvc = live.NewService(d.PG, lk)
			liveSvc.SetVetter(usersSvc)
			liveSvc.SetAlerts(followsSvc, pushSvc)
			r.Mount("/live", live.Routes(liveSvc, d.Redis.Client, secret))
			audioSvc = audio.NewService(d.PG, lk, usersSvc)
			r.Mount("/audio", audio.Routes(audioSvc, d.Redis.Client, secret))
		}
	}
	r.Mount("/features", featureflags.Routes(flags, d.Redis.Client, secret))
	r.With(flags.Gate("chapters")).Mount("/chapters", chapters.Routes(chapters.NewService(d.PG, usersSvc), d.Redis.Client, secret))
	if d.Cfg.EnableInvestors {
		invSvc := investors.NewService(d.PG, d.Cfg.InvestorOwnerName, d.Cfg.InvestorPaymentNote)
		if cents, ok := investors.ParseUSD(d.Cfg.InvestorPriceUSD); ok {
			invSvc.SetModel(d.Cfg.InvestorModel, cents)
		} else {
			invSvc.SetModel(d.Cfg.InvestorModel, 0)
		}
		r.With(flags.Gate("investors")).Mount("/investors", investors.Routes(invSvc, d.Redis.Client, secret))
	}
	r.With(flags.Gate("levels")).Mount("/levels", levels.Routes(levels.NewService(d.PG), d.Redis.Client, secret))
	r.Mount("/gifs", gifs.Routes(newGIFProvider(d.Cfg), d.Redis.Client, secret))
	r.With(flags.Gate("sponsors")).Mount("/sponsors", sponsors.Routes(sponsors.NewService(d.PG, d.Redis.Client, usersSvc), d.Redis.Client, secret))
	forumSvc := forums.NewService(d.PG, usersSvc, secret)
	r.With(flags.Gate("forums")).Mount("/forums", forums.Routes(forumSvc, d.Redis.Client, secret))
	var videoSvc *videos.Service
	if d.Cfg.EnableVideo {
		videoSvc = videos.NewService(d.PG, newMedia(d, "video"), usersSvc, secret)
		videoSvc.SetNotifier(pushSvc)
		if d.Cfg.VideoScanner == "http" {
			videoSvc.SetScanner(videos.HTTPScanner{URL: d.Cfg.VideoScannerURL, Key: d.Cfg.VideoScannerKey})
		}
		r.With(flags.Gate("video")).Mount("/videos", videos.Routes(videoSvc, d.Redis.Client, secret))
	}
	socialSvc := social.NewService(d.PG, usersSvc)
	socialSvc.SetNotifier(pushSvc)
	r.With(flags.Gate("social")).Mount("/social", social.Routes(socialSvc, d.Redis.Client, secret))
	r.With(flags.Gate("communities")).Mount("/communities", communities.Routes(communities.NewService(d.PG, usersSvc), socialSvc, d.Redis.Client, secret))
	gamesSvc := games.NewService(d.PG)
	gamesSvc.SetVetter(usersSvc)
	r.With(flags.Gate("games")).Mount("/games", games.Routes(gamesSvc, d.Redis.Client, secret))
	randomSvc := random.NewService(d.PG, usersSvc)
	randomSvc.SetNotifier(pushSvc)
	r.With(flags.Gate("random")).Mount("/random", random.Routes(randomSvc, d.Redis.Client, secret))
	pathsSvc := paths.NewService(d.PG)
	// Crossed paths records a member's grid cell when their app sends a location, and only while
	// its admin switch is on.
	usersSvc.SetLocationObserver(pathsSvc.OnLocation(func(ctx context.Context) bool { return flags.Enabled(ctx, "paths") }))
	r.With(flags.Gate("paths")).Mount("/paths", paths.Routes(pathsSvc, usersSvc, d.Redis.Client, secret))
	r.With(flags.Gate("daily_picks")).Mount("/picks", picks.Routes(picks.NewService(d.PG), usersSvc, matchSvc, d.Redis.Client, secret))
	var chatPurger privacy.ChatPurger
	if chatSvc != nil {
		chatPurger = chatSvc
	}
	var billing privacy.SubscriptionCanceller
	if stripeClient != nil {
		billing = stripeClient
	}
	r.Mount("/admin", http.StripPrefix("", admin.Handler()))
	privacySvc := privacy.NewService(d.PG, tokens, usersSvc, chatPurger, billing)
	idSvc := newIDCheck(d)
	privacySvc.AddFilePurger(idSvc)
	r.Mount("/idcheck", idcheck.Routes(idSvc, d.Redis.Client, secret))
	if videoSvc != nil {
		privacySvc.AddFilePurger(videoSvc)
	}
	r.Mount("/privacy", privacy.Routes(privacySvc, d.Redis.Client, secret))
	modSvc := moderation.NewService(d.PG, usersSvc, tokens)
	modSvc.SetNotifier(pushSvc)
	if liveSvc != nil {
		modSvc.SetStreams(liveSvc)
	}
	if callSvc != nil {
		modSvc.SetCalls(callSvc)
	}
	if audioSvc != nil {
		modSvc.SetAudio(audioSvc)
	}
	if videoSvc != nil {
		modSvc.SetVideos(videoSvc)
	}
	modSvc.SetForums(forumSvc)
	r.Mount("/moderation", moderation.Routes(modSvc, d.Redis.Client, secret))

	// Later steps mount their routers inside this group (1 MiB body cap).
	r.Group(func(r chi.Router) {
		r.Use(middleware.MaxBody(1 << 20))
	})

	return &http.Server{
		Addr:              ":" + d.Cfg.Port,
		Handler:           r,
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       15 * time.Second,
		WriteTimeout:      35 * time.Second,
		IdleTimeout:       60 * time.Second,
	}
}

func (d Deps) ready(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 4*time.Second)
	defer cancel()
	checks := map[string]error{
		"postgres": database.PingPostgres(ctx, d.PG),
		"redis":    d.Redis.PingTimeout(ctx),
	}
	if d.Mongo != nil {
		checks["mongo"] = d.Mongo.Ping(ctx)
	}
	status, out := http.StatusOK, map[string]string{}
	for name, err := range checks {
		out[name] = "ok"
		if err != nil {
			out[name], status = "down", http.StatusServiceUnavailable
		}
	}
	middleware.WriteJSON(w, status, out)
}

// NewGeo builds the geo service; later steps pass extra Purgers (e.g. chat).
func NewGeo(d Deps, purgers ...geo.Purger) *geo.Service {
	return geo.NewService(d.PG, newUsers(d), purgers...)
}

// NewChat builds the chat service, or nil when MongoDB is not configured.
func NewChat(d Deps) *chat.Service {
	if d.Mongo == nil {
		return nil
	}
	return chat.NewService(d.PG, d.Mongo.DB, newMedia(d, "chat"))
}

// newMailer builds the account mailer: SMTP when configured, the log otherwise.
func newMailer(d Deps) auth.Mailer {
	if d.Cfg.SMTPHost != "" {
		sm, err := auth.NewSMTPMailer(auth.SMTPConfig{Host: d.Cfg.SMTPHost, Port: d.Cfg.SMTPPort,
			Username: d.Cfg.SMTPUsername, Password: d.Cfg.SMTPPassword, From: d.Cfg.SMTPFrom,
			AllowPlaintext: d.Cfg.SMTPAllowPlaintext})
		if err != nil {
			panic("smtp: " + err.Error()) // misconfiguration must stop startup, not silently drop emails
		}
		return sm
	}
	return auth.LogMailer{Production: d.Cfg.IsProduction()}
}

// newSMS returns the text-message sender: Twilio when configured, a logger in
// development, and nothing in production without a provider (the feature then
// says it is not available instead of pretending to send).
func newSMS(d Deps) safety.SMS {
	if d.Cfg.TwilioAccountSID != "" && d.Cfg.TwilioAuthToken != "" && d.Cfg.TwilioFrom != "" {
		return safety.TwilioSMS{AccountSID: d.Cfg.TwilioAccountSID, AuthToken: d.Cfg.TwilioAuthToken, From: d.Cfg.TwilioFrom}
	}
	if d.Cfg.IsProduction() {
		return nil
	}
	return safety.LogSMS{}
}

// plainSender lets the safety toolkit send plain emails through whichever
// mailer is configured.
type plainSender struct{ m auth.Mailer }

func (p plainSender) Send(ctx context.Context, to, subject, body string) error {
	if s, ok := p.m.(interface {
		Send(ctx context.Context, to, subject, body string) error
	}); ok {
		return s.Send(ctx, to, subject, body)
	}
	return nil
}

// StartJobs launches background workers; they stop when ctx is cancelled.
func StartJobs(ctx context.Context, d Deps) {
	matching.NewService(d.PG, newUsers(d)).StartRevealJob(ctx, 5*time.Second)
	digest.NewService(d.PG, plainSender{newMailer(d)}, []byte(d.Cfg.JWTSecret), d.Cfg.AppURL).StartJob(ctx, time.Hour)
	if d.Mongo != nil {
		flags := featureflags.New(d.PG, d.Cfg, time.Duration(d.Cfg.FeatureCacheMS)*time.Millisecond)
		nudge.NewService(d.PG, d.Mongo.DB, newPush(d), func(c context.Context) bool { return flags.Enabled(c, "nudge") }).StartJob(ctx, 15*time.Minute)
	}
	{
		sf := safety.NewService(d.PG, newUsers(d), plainSender{newMailer(d)}, d.Cfg.AppURL)
		sf.SetNotifier(newPush(d))
		sf.SetSMS(newSMS(d))
		sf.StartJob(ctx, time.Minute)
	}
	c := NewChat(d)
	if c != nil {
		if err := c.EnsureIndexes(ctx); err != nil {
			slog.Error("chat: ensure indexes", "err", err)
		}
	}
	random.NewService(d.PG, newUsers(d)).StartJob(ctx, 15*time.Second)
	newRetention(d, c).Start(ctx, d.PG)
}

// NewRetention builds the registry StartJobs runs, for tests to look at.
func NewRetention(d Deps) *retention.Registry { return newRetention(d, NewChat(d)) }

// newRetention is the only place a kind of record that is deleted by age is
// registered, and every one is run by the same scheduler (retention.Registry),
// which records each run. A package that starts its own cleanup ticker instead is
// caught by TestOnlyTheKnownJobsStartTheirOwnTicker. [chat] is nil when chat
// storage is not configured. A job keeps the metrics name it always had, because
// alerts watch some of them.
func newRetention(d Deps, c *chat.Service) *retention.Registry {
	reg := retention.Default(d.PG)
	var purgers []geo.Purger
	if c != nil {
		purgers = append(purgers, c) // hotel retention also wipes chat for the stay
	}
	g := NewGeo(d, purgers...)
	posts := social.NewService(d.PG, newUsers(d))
	masked := games.NewService(d.PG)
	devices := push.NewService(d.PG, d.Redis.Client, &push.Stub{})
	ids := newIDCheck(d)

	subjects := []retention.Subject{
		{
			Name: "post_expiry", Keep: "until each post's own expiry time",
			Why:   "A moment, a universe post or a missed connection is meant to disappear; once it has expired nobody can see it.",
			Every: 5 * time.Minute, Job: "post_expiry",
			Purge: func(ctx context.Context, _ *pgxpool.Pool) (retention.Outcome, error) {
				n, err := posts.Expire(ctx)
				return retention.Outcome{Deleted: n, Counts: map[string]int{"deleted": n}}, err
			},
		},
		{
			Name: "masked_rooms", Keep: "1 hour after the room ended",
			Why:   "A masked room is anonymous and temporary: its aliases, answers and game state go an hour after it ends.",
			Every: 10 * time.Minute,
			Purge: func(ctx context.Context, _ *pgxpool.Pool) (retention.Outcome, error) {
				n, err := masked.ExpireMasked(ctx)
				return retention.Outcome{Deleted: n}, err
			},
		},
		{
			Name: "push_devices", Keep: "90 days without being seen",
			Why:   "A device token not seen for three months is dead; keeping it would hold an identifier for nothing.",
			Every: 6 * time.Hour,
			Purge: func(ctx context.Context, _ *pgxpool.Pool) (retention.Outcome, error) {
				n, err := devices.PurgeStale(ctx)
				return retention.Outcome{Deleted: n}, err
			},
		},
		{
			Name: "hotel_checkins", Keep: "24 hours after check-out; a drink record it sent, 30 days",
			Why:   "Hotel mode promises that a stay's matches, reveal consents, swipes, board posts, chats and photos are deleted a day after it ends. The same pass checks out people past the maximum stay or outside the fence.",
			Hold:  "a drink record with an open or under-review report is kept until the report is resolved",
			Every: time.Minute, Job: "geo_retention",
			Purge: func(ctx context.Context, _ *pgxpool.Pool) (retention.Outcome, error) {
				res, err := g.RunOnce(ctx)
				return retention.Outcome{Deleted: res.Purged, Counts: map[string]int{"purged_stays": res.Purged, "auto_checkouts": res.AutoCheckedOut}}, err
			},
		},
		{
			Name: "id_check_images", Keep: "until the check is decided or has expired",
			Why:   "An ID photo and selfie exist only for a person to review; they are deleted once the check is approved, rejected or expired.",
			Every: 10 * time.Minute,
			Purge: func(ctx context.Context, _ *pgxpool.Pool) (retention.Outcome, error) {
				n, err := ids.Sweep(ctx)
				return retention.Outcome{Deleted: n}, err
			},
		},
	}
	if c != nil {
		subjects = append(subjects, retention.Subject{
			Name: "chat_messages", Keep: "30 days from sending at most; sooner when a timer runs from the read",
			Why:   "A disappearing message lives for the shorter of its timer from the read and 30 days from the send (decision 251); an attachment never attached is deleted after an hour; the messages of a match that has ended go with it.",
			Every: time.Minute, Job: "chat_retention",
			Purge: func(ctx context.Context, _ *pgxpool.Pool) (retention.Outcome, error) {
				n, err := c.RunJob(ctx)
				return retention.Outcome{Deleted: int(n), Counts: map[string]int{"burned_messages": int(n)}}, err
			},
		})
	}
	for _, sub := range subjects {
		if err := reg.Register(sub); err != nil {
			panic(err.Error()) // a programming error, found the first time the server starts
		}
	}
	return reg
}

// newAI returns the AI client, or nil when no AI service is configured.
func newAI(d Deps) *aiclient.Client {
	if d.Cfg.AIServiceURL == "" {
		return nil
	}
	c := aiclient.New(d.Cfg.AIServiceURL, d.Cfg.AIServiceKey)
	c.SetTimeouts(time.Duration(d.Cfg.AITextTimeoutMS)*time.Millisecond, time.Duration(d.Cfg.AIImageTimeoutMS)*time.Millisecond)
	return c
}

// newMedia returns the blob store for a namespace: an S3-compatible bucket
// when S3_ENDPOINT is set, otherwise local disk under MEDIA_DIR. A bad S3
// configuration stops startup rather than silently falling back to disk.
func newMedia(d Deps, ns string) users.MediaStore {
	if d.Cfg.S3Endpoint == "" {
		if ns == "photos" {
			return users.LocalStore{Dir: d.Cfg.MediaDir}
		}
		return users.LocalStore{Dir: filepath.Join(d.Cfg.MediaDir, ns)}
	}
	st, err := users.NewS3Store(users.S3Config{Endpoint: d.Cfg.S3Endpoint, Bucket: d.Cfg.S3Bucket,
		AccessKey: d.Cfg.S3AccessKey, SecretKey: d.Cfg.S3SecretKey, Region: d.Cfg.S3Region,
		UseSSL: d.Cfg.S3UseSSL, Prefix: ns, SSE: d.Cfg.S3SSE})
	if err != nil {
		panic("s3: " + err.Error())
	}
	return st
}

// newTokens builds the refresh-token store. It holds no state of its own (the
// tokens live in Redis), so every copy sees the same sessions.
func newTokens(d Deps) *auth.TokenStore {
	return auth.NewTokenStore(d.Redis.Client, d.Cfg.JWTRefreshExpiry)
}

// UsersBuilt, when set, is told about every users service this package builds.
// Tests use it to check each one; it is nil in production.
var UsersBuilt func(*users.Service)

// IDCheckBuilt, when set, is called with every ID-check service the server builds.
// Tests use it to check each one; it is nil in production.
var IDCheckBuilt func(*idcheck.Service)

// newIDCheck is the only place an ID-check service is built. Every one carries
// the session revoker, so a scanner match on an ID photo ends the member's
// sessions whichever entry point (the router, a background job) built it.
func newIDCheck(d Deps) *idcheck.Service {
	s := idcheck.NewService(d.PG, newMedia(d, "idcheck"), csamScanner(d))
	s.SetSessionRevoker(newTokens(d))
	if IDCheckBuilt != nil {
		IDCheckBuilt(s)
	}
	return s
}

// newUsers is the only place a users service is built. Every one carries the
// session revoker, so a scanner match on a photo upload ends the member's
// sessions whichever entry point (the router, geo, a background job) built it.
func newUsers(d Deps) *users.Service {
	u := users.NewService(d.PG, newMedia(d, "photos"), csamScanner(d))
	u.SetSessionRevoker(newTokens(d))
	u.SetDevBypass(d.Cfg.ModerationDevBypass && !d.Cfg.IsProduction())
	if ai := newAI(d); ai != nil {
		u.SetChecker(aiAdapter{ai})
	}
	if UsersBuilt != nil {
		UsersBuilt(u)
	}
	return u
}

// ServeMetrics exposes Prometheus metrics on a PRIVATE address (default
// 127.0.0.1:9464). It is a separate listener so /metrics can never be
// reached through the public API; in a cluster, bind the pod IP and restrict
// it with a NetworkPolicy.
func ServeMetrics(ctx context.Context, addr string) {
	mux := http.NewServeMux()
	mux.Handle("/metrics", metrics.Handler())
	srv := &http.Server{Addr: addr, Handler: mux, ReadHeaderTimeout: 5 * time.Second}
	go func() {
		<-ctx.Done()
		sctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		defer cancel()
		_ = srv.Shutdown(sctx)
	}()
	go func() {
		if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			slog.Error("metrics listener stopped", "addr", addr, "err", err)
		}
	}()
}

// newPush builds the push service from configuration and starts its delivery
// workers. With PUSH_PROVIDER=stub (the default) nothing leaves the process.
func newPush(d Deps) *push.Service {
	var p push.Provider = &push.Stub{}
	if d.Push != nil {
		p = d.Push // tests inject their own
	} else if d.Cfg.PushProvider == "fcm" {
		raw, err := os.ReadFile(d.Cfg.FirebaseCredentials)
		if err == nil {
			var f *push.FCM
			if f, err = push.NewFCM(d.Cfg.FCMProjectID, raw); err == nil {
				p = f
			}
		}
		if err != nil {
			// A bad key must stop the server, not silently drop every notification.
			slog.Error("push: FCM is configured but unusable", "err", err)
			panic("push: " + err.Error())
		}
	}
	svc := push.NewService(d.PG, d.Redis.Client, p)
	svc.Start(context.Background())
	return svc
}

// newGIFProvider picks the GIF source: generated stickers by default, Tenor
// when asked for and keyed, or nothing.
func newGIFProvider(c config.Config) gifs.Provider {
	switch c.GIFProvider {
	case "tenor":
		if c.TenorAPIKey != "" {
			return gifs.NewTenor(c.TenorAPIKey)
		}
		slog.Warn("GIF_PROVIDER=tenor needs TENOR_API_KEY; GIFs are off")
		return nil
	case "none":
		return nil
	}
	return gifs.NewBuiltin()
}

// csamScanner builds the image scanner named by CSAM_PROVIDER. Config
// validation already refuses a production start without a real provider; this
// stops the process too if the name is wrong.
func csamScanner(d Deps) csam.Scanner {
	if d.CSAM != nil {
		return d.CSAM
	}
	c := d.Cfg
	sc, err := csam.New(c.CSAMProvider, c.IsProduction())
	if err != nil {
		panic("csam: " + err.Error())
	}
	// Scanning on means a hit must be fileable. Config already refuses this
	// combination; stopping here too makes it an invariant of the process.
	if p := strings.TrimSpace(c.CSAMProvider); p != "" && !strings.EqualFold(p, "stub") {
		rep, err := csam.NewReporter(c.CSAMReporter, c.IsProduction())
		if err != nil {
			panic("csam: " + err.Error())
		}
		csam.SetReporter(rep)
	}
	return sc
}
