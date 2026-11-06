// Package config loads and validates process configuration from the environment.
package config

import (
	"errors"
	"fmt"
	"net/url"
	"os"
	"strconv"
	"strings"
	"time"

	"connectme/pkg/middleware"

	"github.com/joho/godotenv"
)

const minJWTSecretBytes = 32

type Config struct {
	Env                 string
	Port                string
	AllowedOrigins      []string
	PostgresURL         string
	RedisURL            string
	MongoURL            string
	JWTSecret           string
	JWTAccessExpiry     time.Duration
	JWTRefreshExpiry    time.Duration
	StripeSecretKey     string
	StripeWebhookSecret string
	AIServiceURL        string
	AIServiceKey        string
	CSAMProvider        string
	CSAMReporter        string // the filing adapter; scanning cannot be on without one
	ModerationDevBypass bool   // development only: let content through when screening is down
	AITextTimeoutMS     int
	AIImageTimeoutMS    int
	MediaDir            string
	StripeAPIBase       string
	// StripeAutomaticTax turns on Stripe Tax at checkout (VAT, GST, sales tax). It
	// needs Stripe Tax enabled and tax registrations set up in the Stripe
	// dashboard, so it is off unless STRIPE_AUTOMATIC_TAX=true.
	StripeAutomaticTax bool
	// StripeTaxBehavior is "exclusive" (tax added on top of the price, the US
	// way) or "inclusive" (the price already contains tax, the EU way).
	StripeTaxBehavior string
	// StripeTrialDays is the free trial a member gets on their first ever
	// subscription (0 = no trial). The card is collected up front.
	StripeTrialDays int
	// StripeAllowPromoCodes lets a member enter a promotion code (made in the
	// Stripe dashboard) at the subscription checkout. Never for coin packs.
	StripeAllowPromoCodes bool
	CheckoutSuccessURL    string
	CheckoutCancelURL     string
	SMTPHost              string // empty = emails are only logged (development)
	TwilioAccountSID      string // with TWILIO_AUTH_TOKEN and TWILIO_FROM: text alerts to trusted contacts
	TwilioAuthToken       string
	TwilioFrom            string
	SMTPPort              int
	SMTPUsername          string
	SMTPPassword          string
	SMTPFrom              string
	SMTPAllowPlaintext    bool   // local test relays only
	S3Endpoint            string // empty = media stays on local disk (MEDIA_DIR)
	S3Bucket              string
	S3AccessKey           string
	S3SecretKey           string
	S3Region              string
	S3UseSSL              bool
	S3SSE                 bool
	PushProvider          string // stub | fcm
	FCMProjectID          string
	FirebaseCredentials   string // path to a service-account JSON key
	EnableVideo           bool   // short videos and profile reels
	EnableLiveStreams     bool   // live streams and audio rooms: removed from launch (decision 268); refused in production
	AppURL                string // where links in emails open (the web app)
	EnableInvestors       bool   // public ownership board and pledges (needs legal sign-off before production)
	InvestorOwnerName     string // shown as the 51% holder
	InvestorModel         string // "prorata" (default) or "fixed"
	InvestorPriceUSD      string // dollars for 1% (default 1000)
	InvestorPaymentNote   string // how a pledger sends the money
	VideoScanner          string // stub | http; production needs http
	VideoScannerURL       string
	VideoScannerKey       string
	LiveKitURL            string // calls need it; empty disables calls
	FeatureCacheMS        int    // how long a server reuses the admin panel's feature switches (0 = always read)
	LiveKitAPIKey         string
	LiveKitAPISecret      string
	MetricsAddr           string // private listener for /metrics; empty disables
	SentryDSN             string // optional Sentry-compatible DSN; empty disables error reporting
	GIFProvider           string // builtin | tenor | none
	TenorAPIKey           string
	TrustedProxies        []string // CIDRs/IPs of our load balancers (X-Forwarded-For is honoured only from these)
	TrustedProxiesSet     bool     // TRUSTED_PROXY_CIDRS was given (a list, or "none")
}

// IsProduction is true for every ENV except "development" and "test",
// including an unset ENV: a forgotten setting must never switch off the
// production safety checks.
func (c Config) IsProduction() bool {
	switch strings.ToLower(strings.TrimSpace(c.Env)) {
	case "development", "test":
		return false
	}
	return true
}

// ImplementedCSAMProviders lists the CSAM_PROVIDER values that have a working
// adapter. internal/csam registers them; production refuses to start with any
// other value (a skeleton adapter would reject every upload).
var ImplementedCSAMProviders []string

// ImplementedCSAMReporters lists the CSAM_REPORTER values that have a working
// filing adapter. None exists yet: counsel decides the body, the format and the
// deadline first (docs/CSAM_RUNBOOK.md). "stub" files nothing and is accepted
// outside production only.
var ImplementedCSAMReporters []string

func csamReporterImplemented(name string) bool {
	for _, p := range ImplementedCSAMReporters {
		if strings.EqualFold(p, name) {
			return true
		}
	}
	return false
}

func csamImplemented(name string) bool {
	for _, p := range ImplementedCSAMProviders {
		if strings.EqualFold(p, name) {
			return true
		}
	}
	return false
}

// Load reads .env files (if present) then the process environment, and fails
// fast with every problem listed so misconfiguration is fixed in one pass.
func Load() (Config, error) {
	// Optional files; real environment variables always win. Loaded one at a
	// time because godotenv.Load stops at the first missing file.
	for _, f := range []string{".env", "../.env"} {
		_ = godotenv.Load(f)
	}

	c := Config{
		Env:                   strings.ToLower(strings.TrimSpace(os.Getenv("ENV"))),
		Port:                  get("PORT", "8080"),
		PostgresURL:           os.Getenv("POSTGRES_URL"),
		RedisURL:              os.Getenv("REDIS_URL"),
		MongoURL:              os.Getenv("MONGO_URL"),
		JWTSecret:             os.Getenv("JWT_SECRET"),
		StripeSecretKey:       os.Getenv("STRIPE_SECRET_KEY"),
		StripeWebhookSecret:   os.Getenv("STRIPE_WEBHOOK_SECRET"),
		AIServiceURL:          os.Getenv("AI_SERVICE_URL"),
		AIServiceKey:          os.Getenv("AI_SERVICE_KEY"),
		CSAMProvider:          os.Getenv("CSAM_PROVIDER"),
		CSAMReporter:          os.Getenv("CSAM_REPORTER"),
		ModerationDevBypass:   os.Getenv("MODERATION_DEV_BYPASS") == "true",
		AITextTimeoutMS:       getInt("AI_TEXT_TIMEOUT_MS", 2000),
		AIImageTimeoutMS:      getInt("AI_IMAGE_TIMEOUT_MS", 6000),
		MetricsAddr:           get("METRICS_ADDR", "127.0.0.1:9464"),
		SentryDSN:             os.Getenv("SENTRY_DSN"),
		GIFProvider:           get("GIF_PROVIDER", "builtin"),
		TenorAPIKey:           os.Getenv("TENOR_API_KEY"),
		SMTPHost:              os.Getenv("SMTP_HOST"),
		TwilioAccountSID:      os.Getenv("TWILIO_ACCOUNT_SID"),
		TwilioAuthToken:       os.Getenv("TWILIO_AUTH_TOKEN"),
		TwilioFrom:            os.Getenv("TWILIO_FROM"),
		SMTPPort:              getInt("SMTP_PORT", 587),
		SMTPUsername:          os.Getenv("SMTP_USERNAME"),
		SMTPPassword:          os.Getenv("SMTP_PASSWORD"),
		SMTPFrom:              os.Getenv("SMTP_FROM"),
		SMTPAllowPlaintext:    os.Getenv("SMTP_ALLOW_PLAINTEXT") == "true",
		S3Endpoint:            os.Getenv("S3_ENDPOINT"),
		S3Bucket:              os.Getenv("S3_BUCKET"),
		S3AccessKey:           os.Getenv("S3_ACCESS_KEY"),
		S3SecretKey:           os.Getenv("S3_SECRET_KEY"),
		S3Region:              os.Getenv("S3_REGION"),
		S3UseSSL:              get("S3_USE_SSL", "true") != "false",
		S3SSE:                 os.Getenv("S3_SSE") == "true",
		PushProvider:          get("PUSH_PROVIDER", "stub"),
		FCMProjectID:          os.Getenv("FCM_PROJECT_ID"),
		FirebaseCredentials:   os.Getenv("FIREBASE_CREDENTIALS"),
		EnableVideo:           os.Getenv("ENABLE_VIDEO") == "true",
		EnableLiveStreams:     os.Getenv("ENABLE_LIVE_STREAMS") == "true",
		EnableInvestors:       os.Getenv("ENABLE_INVESTORS") == "true",
		AppURL:                get("APP_URL", "http://localhost:8081"),
		InvestorOwnerName:     get("INVESTOR_OWNER_NAME", "Vishal Saini"),
		InvestorModel:         get("INVESTOR_MODEL", "prorata"),
		InvestorPriceUSD:      get("INVESTOR_PRICE_PER_PERCENT", "1000"),
		InvestorPaymentNote:   os.Getenv("INVESTOR_PAYMENT_NOTE"),
		VideoScanner:          get("VIDEO_SCANNER", "stub"),
		VideoScannerURL:       os.Getenv("VIDEO_SCANNER_URL"),
		VideoScannerKey:       os.Getenv("VIDEO_SCANNER_KEY"),
		FeatureCacheMS:        getInt("FEATURE_CACHE_MS", 3000),
		LiveKitURL:            os.Getenv("LIVEKIT_URL"),
		LiveKitAPIKey:         os.Getenv("LIVEKIT_API_KEY"),
		LiveKitAPISecret:      os.Getenv("LIVEKIT_API_SECRET"),
		MediaDir:              get("MEDIA_DIR", "./data/media"),
		StripeAPIBase:         get("STRIPE_API_BASE", "https://api.stripe.com"),
		StripeAutomaticTax:    os.Getenv("STRIPE_AUTOMATIC_TAX") == "true",
		StripeTaxBehavior:     strings.ToLower(get("STRIPE_TAX_BEHAVIOR", "exclusive")),
		StripeTrialDays:       getInt("STRIPE_TRIAL_DAYS", 0),
		StripeAllowPromoCodes: os.Getenv("STRIPE_ALLOW_PROMO_CODES") == "true",
		CheckoutSuccessURL:    get("CHECKOUT_SUCCESS_URL", "connectme://payments/success"),
		CheckoutCancelURL:     get("CHECKOUT_CANCEL_URL", "connectme://payments/cancel"),
	}
	// TRUSTED_PROXY_CIDRS=none says "no load balancer in front of the API"; it is
	// an explicit choice, not a blank, because a blank behind a balancer makes
	// every member share the balancer's address (see validate).
	c.TrustedProxiesSet = strings.TrimSpace(os.Getenv("TRUSTED_PROXY_CIDRS")) != ""
	for _, p := range strings.Split(os.Getenv("TRUSTED_PROXY_CIDRS"), ",") {
		if p = strings.TrimSpace(p); p != "" && !strings.EqualFold(p, "none") {
			c.TrustedProxies = append(c.TrustedProxies, p)
		}
	}
	for _, o := range strings.Split(os.Getenv("APP_ALLOWED_ORIGINS"), ",") {
		if o = strings.TrimSpace(o); o != "" {
			c.AllowedOrigins = append(c.AllowedOrigins, o)
		}
	}

	var errs []error
	var err error
	if c.JWTAccessExpiry, err = duration("JWT_ACCESS_EXPIRY", "15m"); err != nil {
		errs = append(errs, err)
	}
	if c.JWTRefreshExpiry, err = duration("JWT_REFRESH_EXPIRY", "168h"); err != nil {
		errs = append(errs, err)
	}
	if !c.IsProduction() {
		// Development and tests keep the old conveniences.
		if c.AIServiceURL == "" && os.Getenv("AI_SERVICE_URL") == "" {
			c.AIServiceURL = "http://localhost:8000"
		}
		if c.CSAMProvider == "" {
			c.CSAMProvider = "stub"
		}
	}
	errs = append(errs, c.validate()...)
	return c, errors.Join(errs...)
}

func (c Config) validate() []error {
	var errs []error
	for name, v := range map[string]string{
		"POSTGRES_URL": c.PostgresURL,
		"REDIS_URL":    c.RedisURL,
		"MONGO_URL":    c.MongoURL,
	} {
		if v == "" {
			errs = append(errs, fmt.Errorf("%s is required", name))
		}
	}
	switch {
	case len(c.JWTSecret) < minJWTSecretBytes:
		errs = append(errs, fmt.Errorf("JWT_SECRET must be at least %d bytes", minJWTSecretBytes))
	case strings.HasPrefix(strings.ToLower(c.JWTSecret), "change-me"):
		errs = append(errs, errors.New("JWT_SECRET is still the placeholder value"))
	}
	if c.StripeTaxBehavior != "exclusive" && c.StripeTaxBehavior != "inclusive" {
		errs = append(errs, fmt.Errorf("STRIPE_TAX_BEHAVIOR must be exclusive or inclusive, not %q", c.StripeTaxBehavior))
	}
	if c.StripeTrialDays < 0 || c.StripeTrialDays > 30 {
		errs = append(errs, fmt.Errorf("STRIPE_TRIAL_DAYS must be between 0 and 30, not %d", c.StripeTrialDays))
	}
	if c.IsProduction() {
		if c.StripeSecretKey == "" || c.StripeWebhookSecret == "" {
			errs = append(errs, errors.New("STRIPE_SECRET_KEY and STRIPE_WEBHOOK_SECRET are required in production"))
		}
		if len(c.AllowedOrigins) == 0 {
			errs = append(errs, errors.New("APP_ALLOWED_ORIGINS is required in production"))
		}
		for _, o := range c.AllowedOrigins {
			if strings.Contains(o, "*") {
				errs = append(errs, fmt.Errorf("APP_ALLOWED_ORIGINS must list exact origins, not %q", o))
			}
		}
		if !c.TrustedProxiesSet {
			errs = append(errs, errors.New("TRUSTED_PROXY_CIDRS is required in production: list the load balancers' CIDRs, or set it to \"none\" if the API is reached directly (otherwise every member shares one address and the per-IP limits lock everyone out together)"))
		}
		if c.AIServiceURL == "" {
			errs = append(errs, errors.New("AI_SERVICE_URL is required in production (content moderation fails closed without it)"))
		}
		if err := weakSecret("AI_SERVICE_KEY", c.AIServiceKey, 16); err != nil {
			errs = append(errs, err)
		}
		errs = append(errs, checkDatabaseURLs(c)...)
		if c.ModerationDevBypass {
			errs = append(errs, errors.New("MODERATION_DEV_BYPASS must not be set in production"))
		}
		if c.SMTPHost == "" || c.SMTPFrom == "" {
			errs = append(errs, errors.New("SMTP_HOST and SMTP_FROM are required in production (email verification and password reset need real delivery)"))
		}
		if c.SMTPAllowPlaintext {
			errs = append(errs, errors.New("SMTP_ALLOW_PLAINTEXT must not be set in production"))
		}
		switch {
		case c.CSAMProvider == "" || strings.EqualFold(c.CSAMProvider, "stub"):
			errs = append(errs, errors.New("CSAM_PROVIDER must be a real provider in production (stub accepts everything)"))
		case !csamImplemented(c.CSAMProvider):
			errs = append(errs, fmt.Errorf("CSAM_PROVIDER %q has no working adapter yet; production cannot start until one is implemented (docs/CSAM_RUNBOOK.md)", c.CSAMProvider))
		}
	}
	// "No filing adapter" is an invariant, not a fact about today: scanning may
	// not be on unless a hit can be filed, in every environment.
	if p := strings.TrimSpace(c.CSAMProvider); p != "" && !strings.EqualFold(p, "stub") {
		r := strings.TrimSpace(c.CSAMReporter)
		switch {
		case r == "":
			errs = append(errs, errors.New("CSAM scanning is enabled (CSAM_PROVIDER) but no filing adapter is configured (CSAM_REPORTER); refusing to start so a match can never be recorded without being filed"))
		case strings.EqualFold(r, "stub") && c.IsProduction():
			errs = append(errs, errors.New("CSAM_REPORTER=stub is not allowed in production (it files nothing)"))
		case !strings.EqualFold(r, "stub") && !csamReporterImplemented(r):
			errs = append(errs, fmt.Errorf("CSAM_REPORTER %q has no working adapter yet (docs/CSAM_RUNBOOK.md)", c.CSAMReporter))
		}
	}
	switch c.PushProvider {
	case "stub":
	case "fcm":
		if c.FCMProjectID == "" || c.FirebaseCredentials == "" {
			errs = append(errs, errors.New("PUSH_PROVIDER=fcm needs FCM_PROJECT_ID and FIREBASE_CREDENTIALS (path to the service-account key)"))
		}
	default:
		errs = append(errs, errors.New("PUSH_PROVIDER must be stub or fcm"))
	}
	if c.EnableLiveStreams && c.IsProduction() {
		// Decision 268: live streams and audio rooms are out of the first launch.
		// Their routes exist only for development and tests. Bringing them back
		// needs a new decision and screening of live_rooms.title first.
		errs = append(errs, errors.New("ENABLE_LIVE_STREAMS is not allowed in production (live streams and audio rooms are removed from launch, decision 268)"))
	}
	if c.EnableVideo {
		switch c.VideoScanner {
		case "stub":
			if c.IsProduction() {
				errs = append(errs, errors.New("ENABLE_VIDEO in production needs VIDEO_SCANNER=http (the stub allows everything)"))
			}
		case "http":
			if c.VideoScannerURL == "" || c.VideoScannerKey == "" {
				errs = append(errs, errors.New("VIDEO_SCANNER=http needs VIDEO_SCANNER_URL and VIDEO_SCANNER_KEY"))
			} else if c.IsProduction() && !strings.HasPrefix(c.VideoScannerURL, "https://") {
				errs = append(errs, errors.New("VIDEO_SCANNER_URL must be https in production"))
			}
		default:
			errs = append(errs, errors.New("VIDEO_SCANNER must be stub or http"))
		}
	}
	if c.S3Endpoint != "" && (c.S3Bucket == "" || c.S3AccessKey == "" || c.S3SecretKey == "") {
		errs = append(errs, errors.New("S3_BUCKET, S3_ACCESS_KEY and S3_SECRET_KEY are required when S3_ENDPOINT is set"))
	}
	if c.IsProduction() && c.S3Endpoint != "" && !c.S3UseSSL {
		errs = append(errs, errors.New("S3_USE_SSL must not be false in production"))
	}
	if c.LiveKitURL != "" && (c.LiveKitAPIKey == "" || len(c.LiveKitAPISecret) < minJWTSecretBytes) {
		errs = append(errs, errors.New("LIVEKIT_API_KEY and a LIVEKIT_API_SECRET of at least 32 bytes are required when LIVEKIT_URL is set"))
	}
	for _, p := range c.TrustedProxies {
		if _, err := middleware.ParseCIDRs([]string{p}); err != nil {
			errs = append(errs, fmt.Errorf("TRUSTED_PROXY_CIDRS: invalid entry %q", p))
		}
	}
	if c.JWTAccessExpiry > time.Hour {
		errs = append(errs, errors.New("JWT_ACCESS_EXPIRY must be <= 1h"))
	}
	return errs
}

func get(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}

func getInt(key string, def int) int {
	if v := os.Getenv(key); v != "" {
		if n, err := strconv.Atoi(v); err == nil {
			return n
		}
	}
	return def
}

func duration(key, def string) (time.Duration, error) {
	d, err := time.ParseDuration(get(key, def))
	if err != nil || d <= 0 {
		return 0, fmt.Errorf("%s must be a positive duration", key)
	}
	return d, nil
}

// weakSecrets are values nobody should run production with.
var weakSecrets = map[string]bool{
	"password": true, "passw0rd": true, "postgres": true, "connectme": true, "changeme": true, "change-me": true,
	"admin": true, "root": true, "secret": true, "test": true, "redis": true, "mongo": true, "mongodb": true,
	"123456": true, "12345678": true, "qwerty": true, "letmein": true,
}

// weakSecret says what is wrong with a secret, or returns nil.
func weakSecret(name, v string, min int) error {
	switch {
	case v == "":
		return fmt.Errorf("%s is required in production", name)
	case weakSecrets[strings.ToLower(v)], strings.HasPrefix(strings.ToLower(v), "change-me"), strings.HasPrefix(strings.ToLower(v), "changeme"):
		return fmt.Errorf("%s is a default or placeholder value", name)
	case len(v) < min:
		return fmt.Errorf("%s must be at least %d characters", name, min)
	}
	return nil
}

// checkDatabaseURLs refuses default, short or missing database credentials and
// unencrypted PostgreSQL connections to anything but this machine.
func checkDatabaseURLs(c Config) []error {
	var errs []error
	if u, err := url.Parse(c.PostgresURL); err == nil && u.Host != "" {
		pw, _ := u.User.Password()
		if e := weakSecret("POSTGRES_URL password", pw, 12); e != nil {
			errs = append(errs, fmt.Errorf("POSTGRES_URL: %w", e))
		}
		if u.Query().Get("sslmode") == "disable" && !isLocalHost(u.Hostname()) {
			errs = append(errs, errors.New("POSTGRES_URL: sslmode=disable sends data unencrypted; use sslmode=require (or verify-full) in production"))
		}
	}
	if u, err := url.Parse(c.RedisURL); err == nil && u.Host != "" {
		pw, _ := u.User.Password()
		if e := weakSecret("REDIS_URL password", pw, 12); e != nil {
			errs = append(errs, fmt.Errorf("REDIS_URL: %w", e))
		}
	}
	if u, err := url.Parse(c.MongoURL); err == nil && u.Host != "" {
		pw, _ := u.User.Password()
		if u.User == nil || u.User.Username() == "" {
			errs = append(errs, errors.New("MONGO_URL: credentials are required in production"))
		} else if e := weakSecret("MONGO_URL password", pw, 12); e != nil {
			errs = append(errs, fmt.Errorf("MONGO_URL: %w", e))
		}
	}
	return errs
}

func isLocalHost(h string) bool { return h == "localhost" || h == "127.0.0.1" || h == "::1" }
