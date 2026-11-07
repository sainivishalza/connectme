# Security audit (Phase 1, read-only)

Branch `security-hardening`, cut from `safety-fail-closed` (the latest code; `main` is missing the purge and the safety fixes, so auditing it would audit code that is no longer shipped).
**No application code was changed in this phase.** The only additions are this report, `docs/SECURITY_ROUTES.md` and one generator test (`backend/internal/integration/security_routes_test.go`).

How to read the evidence: `file:line` points at the code I read. "Reviewed" means I read the service code that decides the question. "Spot-checked" means I looked but did not prove every method. Anything not listed was not looked at. Nothing below is a claim from a comment or a doc: AUDIT.md and the README were not trusted.

## Baseline

| Check | Result |
|---|---|
| `go build ./...`, `go vet ./...` | pass |
| `go test -p 1 ./...` (real Postgres, Redis, Mongo) | 20 packages ok, 0 failures |
| `go test -race` | **cannot run here**: this Windows PC has no C compiler (CGO is off). It has to run in Docker or CI. |
| `flutter analyze` | no issues |
| `flutter test` | 315 passed |
| `pytest` (ai-service) | 148 passed |
| Realtime (Node) `npm test` | 9 passed |
| `govulncheck ./...` | 1 reachable vulnerability (stdlib), 3 in required modules not called |
| `pip-audit -r ai-service/requirements.txt` | no known vulnerabilities |
| `npm audit --omit=dev` (realtime) | 0 vulnerabilities |
| gitleaks | **not installed**; I used a regex scan instead (see item 8) |

## Phase 0: route map

`docs/SECURITY_ROUTES.md` is generated from the live router. 265 routes: 219 signed-in, 31 staff, 15 public.

- Every route reports a rate limit except the three public health/webhook routes (`/healthz`, `/readyz`, `/payments/webhook`).
- Every route that takes an identifier has an ownership rule: 95 routes **reviewed** in code, 23 **spot-checked**, 120 act only on the caller's own data (the user id comes from the signed token). Zero are unreviewed.
- Inputs come from: JSON bodies (most handlers use `DisallowUnknownFields`), multipart photo and voice uploads, chat media (ciphertext), query strings (`limit`, `before`, `radius_km`, filters), path ids, the Stripe webhook body and `Stripe-Signature` header, `Authorization`, `X-Forwarded-For` (only from trusted proxies), and the Socket.IO events listed at the bottom of `SECURITY_ROUTES.md`.

## The 20 items

Severity: P0 exploitable now, P1 serious, P2 hardening, P3 note.

| # | Item | Status | Severity | Evidence |
|---|---|---|---|---|
| 1 | SQL / NoSQL / Redis injection | **PASS** | - | No `Sprintf`-built SQL. The few concatenations add constants or `NotBlockedSQL` fragments. The one dynamic insert (`users/details.go:219-224`) takes column names from a fixed list; profile updates use literal column names (`users/service.go:99-148`). Mongo filters use typed strings after `uuid.Parse` / `ObjectIDFromHex` (`chat/service.go:58,299`). Redis keys use ids or a hash of the email (`auth/service.go:117`). The AI service has no database. |
| 2 | XSS | **PASS** (one related finding) | - | No server-side HTML rendering. Admin dashboard has no `innerHTML` (`admin/web/app.js:1`). Emails are plain text (`auth/smtp.go:159-161`). Push text is generic. **Related: F1 email header injection.** |
| 3 | CSRF | **PASS** | - | No cookies anywhere (`SetCookie` does not appear); auth is `Authorization: Bearer` only (`pkg/middleware/auth.go:66`). |
| 4 | File uploads | **PASS** (photos), **not reviewed** (voice, ID-check, video bytes) | P3 | Photos: 5 MB cap (`users/photos.go:24`), magic-byte check, dimension/pixel limits, full re-encode to JPEG that drops EXIF/GPS (`photos.go:90-118`), uuid filenames, uuid check blocks traversal (`photos.go:46-52`), nosniff header. I did not read the voice, ID-check or video upload paths in detail. |
| 5 | BOLA / IDOR | **PASS** for everything reviewed | - | See `SECURITY_ROUTES.md`. Chat (`chat/service.go:58`), media, calls (`calls/service.go:204-210`), matches (`matching/matches.go:161-200`, `voicestep.go:25`), photos (`users/photos.go:227`), hotel mode (`geo/service.go:219`), safety (`safety/service.go:187,239,355`), scam check, social (`social/service.go:389`), key bundles. Unknown or forbidden objects return 404. 23 routes are spot-checked only (videos, communities, group/party games, masked rooms, voice, public profile, chapters). Not done: a live cross-user test for every route (that is Phase 2). |
| 6 | Rate limiting | **PARTIAL** | P2 | Redis sliding window, atomic (`middleware/ratelimit.go:14-27`). Fails **closed** with 503 except read/list/events limiters (`ratelimit.go:44-57`): correct. Signed-in routes key on user, public ones on IP; login also locks per email (`auth/service.go:117-120`). **Gaps:** (a) the Node relay keeps its limits in memory per node (`realtime/src/server.js:91,103`), no per-IP connect limit, no cap on sockets per user (F3); (b) `TRUSTED_PROXY_CIDRS` is optional in production (F4); (c) `/payments/webhook` has no limiter (signature-gated). |
| 7 | JWT | **PASS** (small gaps) | P3 | HS256 pinned, issuer, `exp` required, `typ=access` (`middleware/auth.go:60-75`). Secret at least 32 bytes and placeholder rejected (`config.go:17,175`). Refresh tokens opaque, hashed, rotated with reuse detection (`auth/tokens.go`). Password change, reset and ban revoke all sessions (`auth/account.go:57,65`, `moderation/staff.go:193`). Gaps: no `aud` claim; the session-cutoff lookup **fails open** if Redis is down (`middleware/auth.go:101`, F2). |
| 8 | Secrets in repo / client | **PASS** | P3 | No keys in tracked files or in the history (regex scan of all commits for Stripe, AWS, Google, GitHub, Slack keys and private-key blocks: 0 hits; **gitleaks was not available**). The app reads only `API_BASE` and `REALTIME_BASE` from `--dart-define` (`mobile/lib/core/config.dart:13-14`). The one regex hit in `api_client.dart:182` is a label, not a secret. Note: during this audit a search printed a local development test-account password from `ops/dev/test_account_2.txt` (gitignored, local database only). Treat it as seen and change it if you reuse it anywhere. |
| 9 | Password hashing / reset | **PASS** | - | bcrypt cost 12 (`auth/service.go:24`), timing equalizer for unknown emails (`:32-34,132`), same error for every login failure, registration and forgot-password do not reveal accounts. Reset and verify tokens are random, SHA-256 hashed in the database, single use, expiring (`auth/service.go:268-290`). |
| 10 | MFA | **NONE** | **P1 for staff** | No TOTP/MFA anywhere in the code. Staff and admin accounts can view ID documents, ban people and manage investor pledges and sponsor placements on password alone. Report only; design comes in Phase 2. |
| 11 | CORS | **PASS** (small gap) | P3 | Exact-match allowlist, no `*`, credentials only for listed origins (`middleware/cors.go`); production requires `APP_ALLOWED_ORIGINS`. Config does not reject a literal `*` entry. |
| 12 | Token storage | **PASS** (web note) | P3 | Tokens and chat keys use `flutter_secure_storage` (`core/network/token_store.dart:17-20`, `chat/crypto/secret_store.dart`). `SharedPreferences` only holds display settings. On the **web** build `flutter_secure_storage` falls back to browser storage, which a script injected into the page could read. |
| 13 | Server-side permissions / mass assignment | **PASS** | - | Roles come from the signed token and `RequirePermission` (`pkg/middleware`, `auth/rbac.go`); an existing audit test checks that ordinary users get 403 on the routes in its staff list. That list is matched by exact path, so it silently skips `GET /sponsors/` and `POST /sponsors/` (trailing slash); I read the permission check on those two in `sponsors/handler.go:27-36` and it is present (F16). Request structs are explicit; most decoders use `DisallowUnknownFields` (`auth/handler.go:53` and others). No request struct binds `role`, `is_verified`, `tier` or `coins`. |
| 14 | Row-level security | **FAIL: none** | P2 | No `ROW LEVEL SECURITY` or policy in any migration. The app connects as `connectme` (`.env.example:16`), which the Postgres image creates as a **superuser** and owner of every table. Any SQL bug therefore reads every member's rows. Report only; design comes in Phase 2. |
| 15 | Webhooks | **PASS** | - | HMAC-SHA256 over the raw body, constant-time compare, 5-minute tolerance, multiple `v1` values (`payments/stripe.go:19-72`); event id inserted with `ON CONFLICT DO NOTHING` before processing (`payments/webhook.go:45`); coins and refunds are idempotent by ref. |
| 16 | SSRF | **PASS / N/A** | - | Every outbound HTTP call goes to a configured base URL, never a user-supplied one (AI service, Tenor, Stripe, FCM, Twilio, LiveKit, video scanner). No link previews or image fetch. The Python service only calls its configured LLM endpoint (`ai-service/wingman/llm.py`). A shared safe-fetch client is still worth adding as a guardrail (Phase 2). |
| 17 | Debug exposure | **PASS** | - | No pprof or expvar. Metrics on a private listener (`127.0.0.1:9464`, `server.go` ServeMetrics). FastAPI docs, redoc and openapi are off (`ai-service/main.py:27`). The panic recoverer reports to Sentry with scrubbing and does not return stack traces. |
| 18 | Default credentials | **MOSTLY PASS** | P3 | Compose requires `POSTGRES_PASSWORD`, `REDIS_PASSWORD`, `MONGO_PASSWORD`, `AI_SERVICE_KEY` (`${VAR:?}`) and binds every port to `127.0.0.1`. k8s reads a secret. Seeds use an unusable password hash. **Exception:** the dev monitoring stack sets Grafana to `admin` / `admin` (`ops/dev/monitoring/docker-compose.yml:17`), bound to localhost only. |
| 19 | Sensitive data in logs | **PASS in production** | P3 | There is no request-logging middleware, so no bodies or headers are logged. The AI service logs categories, never text. The only calls that log emails, tokens, message bodies or phone numbers (`auth/mailer.go:24,35`, `safety/sms.go:35`) run only when no mail or SMS provider is configured; production refuses to start without SMTP and uses no SMS sender when Twilio is unset (`server.go:266-274`). |
| 20 | Dependencies | **FAIL (minor)** | P2 | `govulncheck`: **GO-2026-6809** `crypto/x509` in Go 1.27.2, fixed in 1.27.3, reachable through `payments/stripe.go:191`. Required modules, not called: `golang.org/x/net` 0.60.0 (GO-2026-6866, GO-2026-6860, fixed in 0.62.0) and `golang.org/x/crypto` 0.58.0 (GO-2026-5932, no fix released). Python and Node: clean. Flutter: minor updates available (`geolocator`, `go_router`, `livekit_client`, `crypto`, `meta` and others; `flutter pub outdated` has no vulnerability database, so this is version drift, not CVEs). **`libsignal_protocol_dart` 0.8.2** is a community Dart port of the Signal protocol, not maintained by Signal; it is actively released (0.8.2 on 2026-06-20) but I found no public independent security audit. |

## Findings, in priority order

| ID | Severity | Finding | Evidence | Fix |
|---|---|---|---|---|
| F1 | **P1** | **Email header injection through the display name.** A member can set a display name containing line breaks (proven: `StripTags` keeps `\r\n`, only the 50-character limit applies). The name is put straight into the `Subject:` of emails sent to trusted contacts, and the SMTP writer does not strip line breaks. An attacker who persuades someone to confirm them as a trusted contact can then send that person forged headers (Reply-To, extra body text) in a genuine email from our SMTP account. The envelope recipient cannot be changed. | `users/service.go:92-99`, `pkg/utils/validation.go:109-115`, `safety/service.go:292,379,381,461`, `auth/smtp.go:159` | Reject control characters in names at input and strip CR/LF in the mail writer (defence in depth). |
| F2 | P2 | Session revocation fails open: if Redis is down, logged-out, banned or password-reset tokens keep working for up to 15 minutes. | `middleware/auth.go:101` | Fail closed for staff routes; keep failing open for plain reads only if you accept it. Your decision. |
| F3 | P2 | Realtime relay: rate limits are in memory per node (budget multiplies with node count); no per-IP connect limit; no cap on sockets per user; an open socket is never closed when its token expires, the user logs out or is banned (it just stops being able to send). | `realtime/src/server.js:91,103,156-175` | Redis-backed limits, connection caps, close on expiry. |
| F4 | P2 | `TRUSTED_PROXY_CIDRS` is optional in production. Behind a load balancer with it unset, every member shares the balancer's address, so the login limit (20) and register limit (10) become global and one person can lock everyone out. | `config.go:170-172,282`; `middleware/clientip.go:61` | Require it in production, or fail startup. |
| F5 | P2 | The app's database account is a superuser that owns the tables, and there is no row-level security. | `.env.example:16`, no policies in `migrations/` | Separate least-privilege role first; RLS design (Phase 2, needs your approval). |
| F6 | P1 (staff) | No MFA for staff/admin. | no TOTP code anywhere | TOTP design (Phase 2, needs your approval). |
| F7 | P2 | Go 1.27.2 standard library vulnerability reachable (GO-2026-6809); `golang.org/x/net` below the fixed version. | `govulncheck` output | Upgrade the Go toolchain to 1.27.3 and `x/net` to 0.62.0. |
| F8 | P2 | **My own earlier change:** `csam.RecordHit` bans the account but does not revoke its sessions, so the current access token works for up to 15 minutes (refresh is already blocked for banned users). | `csam/hit.go:17-47` | Revoke all sessions in the same step as the ban. |
| F9 | P3 | Login lockout is per email: 10 bad guesses lock that address for 15 minutes, so anyone can lock out a known email. | `auth/service.go:25-26,120` | Lock on email + IP together. |
| F10 | P3 (withdrawn) | I said a match partner could drain someone's one-time prekeys. That was wrong: `FetchBundle` hands out at most one prekey per requester, per conversation, per day (`chat/keys.go:107-120`). I had only read the first half of the function. | `chat/keys.go:107-120` | none needed |
| F11 | P3 | `/payments/webhook` has no rate limit (it is signature-gated). | `SECURITY_ROUTES.md` | IP limiter generous enough for Stripe. |
| F12 | P3 | Production config does not reject a `*` CORS origin. | `config.go:148` | Validate. |
| F13 | P3 | Grafana `admin`/`admin` in the dev monitoring compose (localhost only). | `ops/dev/monitoring/docker-compose.yml:17` | Require a variable. |
| F14 | P3 | No `aud` claim in access tokens. | `middleware/auth.go` | Add and check. |
| F17 | P2 | New, found while fixing the upload item: ID-check photos were stored exactly as uploaded. Only a size cap and a magic-byte check applied; no decode, no canvas limit, EXIF/GPS kept. | `idcheck/handler.go:86-101`, `idcheck/service.go` | shared validator; ID photos stored as a cleaned JPEG |
| F16 | P3 | The staff-route test matches exact paths, so the two trailing-slash sponsor routes are not covered by the "ordinary users get 403" check. | `integration/audit_routes_test.go:152-160` | Normalize paths in the test (Phase 2 route-registry test). |
| F15 | P3 | Dev-only mailer and SMS log tokens, bodies and phone numbers. | `auth/mailer.go:24,35`, `safety/sms.go:35` | Redact even in development. |

Also noted, not exploitable: end-to-end chat means the server could in principle hand out its own keys, so the app's "verify security key" screen is the real protection and should be promoted in onboarding.

## Proposed fix order (Phase 2, after you say "go")

1. F1 email header injection (small, certain).
2. F8 revoke sessions on a CSAM hit (small, mine).
3. F7 toolchain and `x/net` upgrades.
4. F4 require `TRUSTED_PROXY_CIDRS` in production.
5. F3 realtime limits and socket caps (Redis-backed), or fold into the planned Go WebSocket rewrite.
6. F2 session-cutoff behaviour (needs your decision on fail-open vs fail-closed for reads).
7. Shared helpers and tests the prompt asks for: cross-user test suite for every ID route, shared safe-fetch client and upload validator, redaction helper with a log test, stricter config validation, route-registry test.
8. F9-F15 hardening.
9. **MFA design** (F6) and **RLS design** (F5): documents only, then stop for your approval.
10. Phase 3 guardrails (CLAUDE.md rules, CI jobs, pre-commit hook, PR template).

## Needs your decision before Phase 2

- F2: when Redis is down, should a revoked or banned person's token keep working for reads (current), or should the app refuse everyone?
- MFA scope: TOTP for staff/admin only (as proposed), yes or no, and should it be mandatory before staff can open the dashboard?
- RLS: is the added operational complexity acceptable for launch, or should step one be only a non-superuser database role?
- Is the realtime Go rewrite still post-launch? F3 fixes depend on it.

## Not covered

Live cross-user attack tests (Phase 2), voice, ID-check and video upload internals, the 23 spot-checked route groups in full, Kubernetes network policies, load behaviour, `go test -race` (no C compiler here), and a gitleaks run.


---

# Phase 2: what was fixed

Each fix has a test that failed before the change and passes now; the tests are in the repository. One commit per item.

| Commit | Finding | What changed | Test |
|---|---|---|---|
| `sec(F1)` | F1 email header injection (P1) | Display names may not contain control characters; the mail writer turns control characters in From, To and Subject into spaces. A NUL in a name used to cause a 500. | `TestMessageHeadersCannotBeInjected`, `TestDisplayNameRejectsControlCharacters`, `TestHasControl` |
| `sec(F8)` | F8 (P2) | A CSAM match now ends the member's sessions in the same step as the ban. | `TestCSAMHitEndsTheSessionImmediately` |
| `sec(F4,F12)` | F4, F12 (P2/P3) | `TRUSTED_PROXY_CIDRS` is required in production (or the explicit value `none`); a wildcard in `APP_ALLOWED_ORIGINS` is refused. | `TestProductionSafetyRules` cases |
| `sec(F13)` | F13 (P3) | Grafana's admin password is a required variable, not `admin`. | `docker compose config` refuses without it |
| `sec(F2,F14)` | F2 (P2), F14 (P3) | If the revocation lookup is down, staff tokens and every write are refused (member reads continue). Access tokens carry `aud=connectme-api`; the API and the realtime relay both require it. | `TestSessionRevocationOutage`, `TestAccessTokenAudience`, relay audience cases |
| `sec(F9)` | F9 (P3) | Login lockout is per email and address (limit 10) plus per email alone (limit 50): the guesser is locked out, not the owner. | `TestAttackerCannotLockTheOwnerOut`, `TestGuessingFromManyAddressesStillLocksTheEmail` |
| `sec(F11)` | F11 (P3) | The public Stripe webhook is limited to 600 requests a minute per address. | `TestWebhookIsRateLimitedPerAddress` |
| `sec(F15)` | F15 (P3) | The dev mailer and SMS sender log masked values unless `DEV_LOG_SECRETS=true`; a `slog` wrapper redacts fields named like secrets, ciphertext or bodies. | `TestRequestsDoNotLogSecrets`, `logredact` tests |
| `sec(F3)` | F3 (P2) | Relay: sockets are closed after token expiry plus a 30 second grace period, capped at 5 per user per node, connections are limited per address, and the budgets live in Redis (shared by all nodes, fail closed). | 5 new relay tests including a two-node Redis test |
| `sec(F7)` | F7 (P2) | Go 1.27.3 and `golang.org/x/net` 0.62.0. | `govulncheck`: 0 reachable vulnerabilities |
| `sec(#13)` | mass assignment | Every request body is decoded with unknown fields refused (five decoders fixed, new `middleware.DecodeStrict`). | `TestEveryRequestDecoderRefusesUnknownFields` (scans the source) |
| `sec(F16)` | F16 and the route-registry guardrail | A new route cannot be added without a security decision; the older staff-route test now matches trailing-slash paths. | `TestRouteRegistry` |
| `sec(#5)` | BOLA | 35 routes tried as a stranger, as a member the owner blocked, and anonymously: 404 or 401 every time. | `TestCrossUserAccessIsRefused` (a mutation check proved it fails when a participant check is removed) |
| `sec(#4,F17)` | uploads (P2) | `pkg/uploadcheck`: one validator for profile photos and ID-check photos. | `TestIDCheckImagesLoseTheirLocationData`, `TestIDCheckRefusesAnImageThatIsAPixelBomb`, package tests |
| `sec(#16)` | SSRF guardrail | `pkg/safefetch`: dial-time address check, redirect re-validation, https only, size and time caps; the Tenor client uses it. | `TestTenorMediaRedirectsAreRevalidated`, safefetch tests |
| `sec(#18)` | default credentials | Production refuses weak, short, default or unencrypted database credentials and a short AI key. | 8 new config cases |
| `sec(#20)` | dependencies | `geolocator`, `go_router`, `livekit_client`, `flutter_webrtc` patch updates. | analyze and 315 tests |

## Before and after, item by item

| # | Item | Before | After |
|---|---|---|---|
| 1 | Injection | PASS | PASS |
| 2 | XSS and email | PASS, one related finding | PASS (F1 fixed) |
| 3 | CSRF | PASS | PASS |
| 4 | Uploads | PASS for photos; ID photos stored raw | PASS, one validator for both (F17 fixed) |
| 5 | BOLA | PASS (read in code) | PASS, now proven by a 35-route cross-user suite |
| 6 | Rate limiting | PARTIAL | relay budgets shared and fail closed (F3), proxy setting required (F4), webhook limited (F11) |
| 7 | JWT | PASS with gaps | audience added (F14); revocation outage fails closed for staff and writes (F2) |
| 8 | Secrets | PASS | PASS (regex scan of every commit: 0 hits; gitleaks added to CI, not run locally) |
| 9 | Passwords and reset | PASS | PASS |
| 10 | MFA | none | design written, waiting for your approval (`docs/SECURITY_MFA_DESIGN.md`) |
| 11 | CORS | PASS with a gap | wildcard refused in production (F12) |
| 12 | Token storage | PASS (web note) | unchanged; the web build's browser storage is a known limit |
| 13 | Permissions and mass assignment | PASS | strict decoding everywhere, enforced by a test |
| 14 | Row-level security | FAIL | design written, waiting for your approval (`docs/SECURITY_RLS_DESIGN.md`) |
| 15 | Webhooks | PASS | PASS, plus a rate limit |
| 16 | SSRF | PASS / N/A | PASS, shared safe-fetch client in place |
| 17 | Debug exposure | PASS | PASS |
| 18 | Default credentials | MOSTLY PASS | PASS (Grafana, database and key checks) |
| 19 | Logs | PASS in production | PASS, now enforced by a log-capture test and a redacting handler |
| 20 | Dependencies | FAIL (minor) | Go, Python and Node clean; one unfixable advisory in `x/crypto` that our code does not call |

## Not fixed, and why

- **MFA (F6) and the database role / row-level security (F5):** your rules say stop and show the design first. Both designs are written; nothing was built.
- **`golang.org/x/crypto` GO-2026-5932:** no fixed version exists; `govulncheck` shows our code does not call it.
- **`go test -race`:** cannot run on this Windows machine (no C compiler). It is in the CI job and in `make check`; I have not seen it pass.
- **gitleaks:** not installed here. A regex scan of every commit found nothing; the CI job runs the real tool.
- **Branch protection:** the CI jobs are defined, but "a failing job blocks the merge" is a GitHub setting you must switch on for `main`.
- **Not touched:** voice-intro uploads, and the Flutter web build's token storage.

## Deployment notes

- Access tokens issued before this release lack the new `aud` claim, so every signed-in member is refreshed once, silently, within 15 minutes of going live.
- Production needs `TRUSTED_PROXY_CIDRS` (or `none`), strong database passwords, and a 16-character-or-longer `AI_SERVICE_KEY`.
- Behind a load balancer also set `REALTIME_TRUST_PROXY=true` for the relay, otherwise its per-address limit sees only the balancer.
- `DEV_LOG_SECRETS=true` is for a developer machine only. Your local `.env` already has `MODERATION_DEV_BYPASS=true`.

## Auth audit trail (added after the second review)

Staff actions were already recorded in `staff_audit_log`; ordinary accounts had no record of security events. `auth_audit_log` (migration 071) now records: sign-up, e-mail verified, sign-in succeeded or failed (with the reason), lockout, refresh-token reuse, password changed or refused, password reset asked and completed, sign-out everywhere, and account erasure (refused or done).

- **What is stored:** user id (null for an unknown e-mail, and after the account is erased), a fixed event name and reason, a coarse network (IPv4 /24 or IPv6 /48), and for a sign-in to an unknown e-mail a 16-character one-way hash. There is no free-text column, so no secret, e-mail address or body can be written.
- **Append-only:** a database trigger refuses edits, and refuses deletes of rows younger than 180 days. The one permitted change is the foreign-key `SET NULL` when a user is erased.
- **Best effort:** a failed write is logged and never blocks the sign-in.
- **Tests:** `TestSecurityEventsLeaveATrail`, `TestLockoutIsRecorded` (fail when the calls are removed, checked), erase cases in `internal/integration/privacy_test.go`, unit tests in `internal/authaudit`.
- **Retention:** `internal/retention` deletes audit rows older than 181 days (and the other short-lived tables listed in that package) every six hours.
- **Members can see their own sign-in activity** (Profile, Sign-in activity): `GET /auth/activity`, own events only.
- **Permission denials:** a signed-in member refused a staff-only route is recorded as `permission_denied` (at most one record per member per five minutes), so probing shows up.
- **Not done:** nothing further from this list.

## Anonymous surfaces: does each one hand out an identifier, or detail, it does not need?

The question, asked of every place that shows someone else an anonymous card or alias: *does this surface give the client an identifier, or enough content, to re-identify the person that it does not need?* A profile's `public_ref` is the same value in the nearby feed, a match and a Random pairing (it changes only at a Hotel check-in), so any surface that hands it to a stranger lets that stranger compare it with the anonymous cards around them. Three surfaces failed. All three are fixed and tested.

**Fixed: a drink named its sender.** `GET /geo/hotels/{id}/drinks` returned the sender's reference (`from_ref`) to the recipient's app. The screen ignored it, but a modified app could use it to tell which guest card sent the drink. It now returns only an opaque drink id and a time (`TestDrinkNeverNamesItsSender`, which fails when the join is restored). The recipient can report a drink without learning who sent it: `POST /moderation/drinks/{id}/report` finds the sender on the server and files an ordinary report against them (`TestDrinkCanBeReportedAndTracedAfterTheStay`), so the report survives the drink's record. That record is kept for 30 days after the sender's stay ends (it used to go with the stay at 24 hours), is deleted afterwards, and is kept while an open report is about it. The cost, which the app now says: the stay-data promise has one exception, a private note of drinks you send. Staff resolve a sender with `GET /moderation/drinks/{id}/sender`, audited as `resolve_drink_sender`.

**Fixed: a Random pairing partner was a nearby card with a name tag.** The partner arrived as a normal anonymous card: the real reference, intro, status, distance, lifestyle answers and quiz percentage. Two people who had just been paired could compare any of those with the cards in their own nearby feed. The partner is now `users.PairingCard`: the reference is replaced by `pairing:<match id>` (it names the pairing and works only for its two members), and the card keeps **only the interests the viewer and the stranger share**. The card is therefore per viewer, and two identical strangers show two different viewers two different cards (`TestRandomPairingCardShowsOnlySharedInterestsPerViewer`). Report and block go by the pairing; gifts are not offered to a partner known only by alias. The same card is used in the pairing status, the matches list and a call. Once both have revealed the real card is shown.

*A compromise we chose knowingly:* shared interests are still a fingerprint. If the viewer and the stranger share two rare interests, that narrows the nearby cards the stranger could be. Stronger anonymity would drop tags entirely and say "you share 3 interests". We kept the shared tags because an opener such as "you both like chess" is the point of the feature. If re-identification ever matters more than the opener, change `PairingCard` to return a count and nothing else.

**Fixed: another group's Incognito members were shown by reference.** A member of the other side of a group match, or of a group met while browsing, carried their real reference, intro, status and distance. The payload is now rebuilt, not relabelled: each such member is exactly `{ref, anonymous, mode, tags}`, where `ref` is `member:<group id>:<n>` (scoped to that group, so it cannot be joined to the nearby feed), `tags` is empty, and there is no distance, intro, status, lifestyle or name (`users.OtherGroupMemberCard`). `TestOtherGroupsIncognitoMembersAreNotShownByReference` reads the JSON of `GET /groups/matches` and fails on any real profile reference, intro or status anywhere in it, on any field of a member beyond those four, and on a ref that is not the alias; it fails when the card is left as it was (checked). The group itself still has its own coarse distance label, which is about the group and not a member. Members of your own group keep their cards. The alias comes from the order people joined the group (ties broken by id), never from a member's mode, so switching Incognito, Hotel and back does not move it (checked in the same test); it does shift if someone leaves, which a viewer can already see from the member count.

| Surface | What the other side receives | Needed? | Result |
|---|---|---|---|
| Nearby and discover | anonymous card with the reference, tags, intro, status, distance bucket, lifestyle | the reference is needed to like or pass; this is where cards first appear | by design |
| Likes you | the liker's card as their mode allows | reference needed to like back; the card is the same one they showed | by design |
| Matches (Incognito, Hotel) | the partner's card with the reference | the partner was chosen from a card, so the link already exists | by design |
| **Random pairing** | was the full card and reference | no | **fixed** |
| Call peer | the partner's card | same rule as the match | fixed for Random pairings |
| Hotel guest feed | anonymous cards, hotel name and Stay purpose, no distance | references rotate at each check-in, and hotel guests are not in the nearby feed | acceptable |
| **Hotel drinks** | was the sender's reference | no | **fixed** |
| **Other groups' members** | was the full card and reference | no | **fixed** |
| Missed connection claims | the claimant's card, as their mode allows, to the author | the author chooses among claimants | by design |
| Universe and Missed posts | no author card at all; Universe uses a random alias | n/a | checked: never linked to a profile |
| Moments and Community posts | the author's card, as their mode allows | the author is meant to be seen | by design |
| Post comments | a per-post alias that cannot be linked across posts | n/a | good |
| Masked game rooms | a per-room alias only; reports go by room | n/a | good, and the model the others follow |
| **Most Likely To polls** | was every member of a group match, including the other group's, by real reference | no | **fixed** |
| Follows, Levels, clips | Open-mode, non-invisible members only | n/a | n/a |

**Open, with an owner and a timeline**
- **Fixed: the Most Likely To poll handed out real references.** What it was: a game for a matched pair of groups, in which every member of both groups votes for one member of the two. `GET /games/group/{id}/mlt` returned a candidate for each member as `{id, label}`, and `id` was the member's real profile reference, the same value that identifies their card in the nearby feed; the label was a name for members shown in full and "Member A, B, ..." for the rest. Who could see it: any member of either group, once any member had started a round, so an anonymous member of the other group could be matched to their nearby card (tags, intro, status, distance) by comparing references. The vote counts were aggregate only, so how individuals voted never leaked. It was live: the code has been published since 28 October, `games` is on by default, and the screen is in the app on the phone. Now: each candidate is a handle, `sha256(round salt : member id)`, truncated; the salt is per round (migration 079) and never leaves the server, so a handle cannot be reversed, cannot be guessed, and differs in the next round; a profile reference is refused as a vote; `my_vote` and the counts use handles too. `TestMostLikelyToNeverHandsOutARealReferenceOrAHandleThatCarriesOver` reads the response of the start, the vote and every member's view and fails on any member's profile reference, user id or name, and on a handle reused in the next round; it fails with the handle set to the user id, and with the salt ignored (both checked). The existing vote test passes unchanged, and the app treats `id` as opaque, so it needed no change.
- **A stored "looking for" value was collected and never used. Stage one is done.** Edit profile had a "Looking for" dropdown (women, men, everyone) whose value no rule read, and which is close to sexual-orientation data. The app no longer asks for it, the API accepts and drops it (older builds still send it), and it is no longer returned or exported (`TestLookingForIsNoLongerCollected`, which fails when it is stored again, checked). Existing values are untouched. Still to do, in order: remove the field from the API contract once old builds are gone; purge the existing values after you approve it, with a backup (a migration here never rewrites data on its own).

## Where an id can leave the process

Found by accident for crash reports, then checked everywhere an identifier or a person's data could leave the server.

| Place | What was found | Result |
|---|---|---|
| Crash reports (`errtrack.Scrub`) | no URL, headers, body, IP or user; the text was scrubbed of emails, tokens, long digit runs and queries but **not UUIDs**, and a database error can echo a row's ids | fixed: any UUID becomes `[id]` (`TestScrubRemovesIDs`) |
| Log lines (`logredact`) | secrets, bodies, emails and phones were masked, but nothing masked ids | fixed: a UUID becomes `[id]` in the message, at every level (debug included), in any attribute whatever its key (`err`, `error`, `detail`, `stacktrace`, a structured value, a group). Only the keys `user` and `checkin`, which name an id on purpose, keep it, and adding a key is a reviewed change. `TestIDsAreMaskedWhereverALogLineCanCarryOne` covers the shapes, and `TestRealDatabaseErrorsAreMaskedInLogs` uses a real foreign-key violation from Postgres, whose detail echoes the row's ids, logged as text and as JSON |
| Log lines with an id key | only five calls named an id. A CSAM match used to log the member's id; it now logs the `csam_hits` record's id and nothing about the person (`TestCSAMHitLogNamesTheRecordNotThePerson`). A purge logs a check-in id (not a person, the one key `logredact` still allows), and the development mailer logs a masked address and a redacted token | fixed for CSAM; checked for the rest |
| Push payloads | generic title and body ("You have a new message"), and only the kind plus an opaque match or call id; a drink sends no push at all | checked, no change |
| Request ids and access logs | the server issues no request id and mounts no access logger, so paths with ids are not logged; metrics use the route pattern, never the raw path | checked, no change |
| Error responses to clients | internal errors return a generic `internal error` and not the database text | checked (seen in a test run) |

## Repository hygiene (found while working on the above)

- **`.gitignore` hid source.** A bare `data/` rule excluded `mobile/lib/features/chat/data` (11 Dart files: chat models, repository, cache, realtime client and others). `git log` shows they were never committed before `e46489e`, and the `archive/full-scope` tag does not have them, so no clone of the repository could ever have built the app. The rule is now `/data/` and `/backend/data/`.
- **Every source folder checked.** `git check-ignore` over `mobile/lib`, `mobile/test`, `mobile/web`, `mobile/assets`, `backend/internal`, `backend/cmd`, `backend/pkg`, `backend/migrations`, `realtime`, `docs` and `prompts` finds nothing ignored. What is ignored elsewhere is generated or local by design (build output, the installed security skills, model files, upload folders, local credentials and test-account notes).
- **A second hidden dependency, found by a real fresh clone.** The Go backend and the Dart code (analyze, all 988 tests) built from a clean clone. The Android build failed at `processDebugGoogleServices` because `android/app/google-services.json` is deliberately never committed but the build required it. The plugin is now applied only when the file exists (decision 254).
- **A guard.** `ops/ci/check_tracked_source.py` is the first CI job (decision 255). It fails on the repository as it was before the fix and names each missing import.
- **Secret scan.** The pre-commit hook (`.githooks/pre-commit`, installed with `make hooks`) is **not installed in this checkout** and `gitleaks` is not on this machine, so commits here have not been scanned by it. I scanned the 31 files of the fix by hand for private keys, AWS, Google, Stripe and webhook keys, JWTs, credentials in URLs and quoted secrets: no hits; the only matches for a loose 40-character pattern were test names, comment rulers and an import path. CI runs gitleaks over the full history on push, so the real scan happens there; run `make hooks` and install gitleaks locally.

**Before the first push (90+ local commits).** Nothing had ever run CI, gitleaks or a fresh clone against this history, so these were done first:
- **Full-history secret scan.** `gitleaks` v8.18.4 (the version CI pins) over `--log-opts=--all`: 106 commits scanned, one finding, and it is not a secret. `mobile/test/core_test.dart:58` is a made-up token for a unit test of `jwtSubject`: decoded it is the header `{"alg":"HS256"}`, the payload `{"sub":"user-42"}` and a 2-byte signature (a real HS256 signature is 32 bytes). It is recorded by fingerprint, with the reason, in `.gitleaksignore`, so CI stays green without hiding anything else.
- **Sensitive files never tracked.** `git log --all --full-history` finds no commit that ever contained a `google-services*.json`, `firebase-key*`, keystore, `.jks`, `key.properties`, `.pem`, `.key`, `GoogleService-Info.plist`, `local.properties` or `.env` (only `.env.example`). The 11 chat files were never committed before `e46489e`, and the `archive/full-scope` tag does not have them. So there is nothing to rotate.
- **Push in CI.** The Android build is now built twice in CI (decision 258): with no Firebase file, as a developer's clone would, and with a placeholder file (`mobile/android/app/google-services.ci.json`, project `connectme-ci-placeholder`, no real key), so the push code compiles with the plugin on. A check on the built APK fails the job if the plugin ran when it should not have, or did not when it should.
- **Without Firebase at run time.** `initPush` catches the failure and falls back to `NoPushTokenSource`; the registrar does nothing when push is unavailable; Notifications says "not available in this version of the app", never "on". `push_init_test.dart` runs `initPush` with no Firebase project and expects exactly that.
- **Account deletion and drink records.** Erasure deletes the user row and the drink records cascade (`TestErasingAnAccountDeletesItsDrinkRecords`, both directions). The privacy policy now says the sender's note is kept 30 days and deleted with the account.
- **The guard cannot quietly weaken.** The exceptions are an explicit file of exact paths (`ops/ci/tracked_source_allowlist.txt`, no patterns, a reason on each line), and `.github/CODEOWNERS` names the owner for it, for `.gitignore`, `.gitleaksignore`, the workflows and the hooks. CODEOWNERS only enforces anything once branch protection requires a code-owner review, which is a GitHub setting for you to turn on.

## The CSAM trail (a legal surface, for counsel)

Written after a review asked five direct questions of it, then changed to answer them. **What it does today: it records, suspends and tries to hand the hit to a filing adapter. No filing adapter exists, so nothing is filed, and the system now refuses to start in any way that would let that go unnoticed.**

**What a hit does.** `csam.RecordHit` writes a `csam_hits` row (member id, SHA-256 of the image, source, the provider's reference, time), suspends the account, ends its sessions, opens an internal `csam_hit` report, logs one line that names the record and not the member, and passes the hit to the configured `Reporter`. The image is never stored.

**1. "No adapter" is an invariant, not a fact about today.** Config refuses to start, in every environment, when scanning is on (`CSAM_PROVIDER` is anything but `stub`) and `CSAM_REPORTER` is empty; the stub reporter is refused in production; and a reporter name with no implementation is refused. The server builds the reporter whenever it builds a real scanner and stops if it cannot (`TestCSAMScanningNeedsAFilingAdapter`, which fails with the check removed). A hit that no reporter files stays visibly **unfiled** (`filed_at` is null) and is logged at error level by record id; a hit filed with a reference records it once (`TestAHitIsFiledOnlyWhenAReporterReturnsAReference`). There is still no real adapter: production cannot start until counsel has decided the body, the format and the deadline and one is written.

**2. Who can read it.** The permission `csam:view` is held by admins only. `GET /moderation/csam-hits` returns the trail, with the raw member id (chain of custody), and every read is written to the staff audit log before anything is returned; if the audit entry cannot be written, nothing is shown. The `csam_hit` report no longer appears in the ordinary moderation views: not in the report queue, a member's report history, the open-report counts or the analytics, and a moderator cannot resolve it (`TestCSAMTrailIsAdminOnlyAuditedAndInvisibleElsewhere`). The table is append-only at the database level (migration 078): no delete, no edit of the record, and only two things can ever be set, each once and from empty, the filing reference and the legal-hold release (`TestCSAMHitsAreAppendOnly`). **Retention is explicit: indefinite, until counsel sets a period, and then only a reviewed migration may change the trigger.**

**3 and 4. Erasure is refused, and the hold is the default.** An account with an unreleased hit cannot be erased: the endpoint refuses (409, with a message that does not say why) before any billing cancellation, purge or deletion, and the database refuses any `DELETE` of the user row, so a support script or a future route cannot sever the trail either. Counsel's exception is `POST /moderation/csam-hits/{id}/release-hold` (admins only): it needs a counsel reference of 8 to 200 characters, is audited before it takes effect, works once, and deletes nothing; only then can the account be erased, and the record survives with the person cut from it and the release reference kept (`TestAccountWithACSAMHitIsUnderLegalHold`). A suspended member could, before this, authenticate far enough to call the erase endpoint and a banned account's erasure leaves an email hash by design; for an account with a hit that path is now closed.

**5. Can a sweep delete content under the trail?** No. A hit comes only from a profile photo or an ID-check photo, and the image is never stored. The 30-day disappearing-message sweep acts on chat messages, which are end-to-end ciphertext that is never scanned and so never has a trail. The conversation pause for open reports was removed. The drink-record and message jobs do not touch `csam_hits` or its report.

**For counsel before launch (nothing here is legal advice).** Which obligations apply in each market (the US reporting and preservation duties under 18 U.S.C. § 2258A and the protection that depends on doing them properly, and the equivalents elsewhere); the reporting channel, deadline and who files, so the adapter can be written; whether the image must be preserved (today it is not stored, so there is nothing to preserve, and an evidence store would have to be designed); a retention period for `csam_hits`, which today is indefinite; whether the legal hold may be released at all, by whom and on what evidence; who may hold the `csam:view` permission and the on-call procedure when an alert arrives; the end-to-end encrypted chat media, short videos and voice intros that nothing scans; and staff welfare for reviewers.

## Free-text screening: the column test (found after the third review)

The question, asked of the whole schema instead of one feature at a time: *which columns hold text that a member typed, who can read it, and is it screened before it is stored?* `TestEveryTextColumnIsAccountedForAndScreenedTextIsProven` (`backend/internal/integration/free_text_columns_test.go`) reads the 194 text columns in the schema and fails unless each has an entry in a registry. 68 are limited by a `CHECK` to a listed set of values and need none. Of the other 126, 32 are labelled *screened* and are proven by writing through the real route as a member: text written while the checker is down is refused with 503 and not stored, blocked text is refused with 422 and not stored, and clean text is stored (so a probe cannot pass without reaching the write). 74 are *exempt*, each with the reason and the code or route that constrains the value, and 20 are *archived* (the tables of removed features). The label is a claim; only the probe is proof. The test fails, and does not skip, when the databases are not configured, and CI sets them.

**Fixed: text that leaves the app, or is shown to others, was stored unscreened (commit `8785d77`).**
- `date_plans.place` goes out to the trusted contact, who is outside the app and never agreed to our terms. It is always on, not behind a switch. A member could put abuse or a threat in it and ConnectMe would send it. It is now screened first, and the safety routes answer 503 `moderation_unavailable` instead of 500 when screening cannot run. What leaves the app, exactly (read from `safety/service.go` and `safety/sms.go`): the confirmation email and text carry the member's display name and a confirmation link; the plan email carries the member's display name, `place`, the match partner's display name when the member chose to share it (`date_plans.who`) and the times; the cancellation email carries the display name and `place`; the missed check-in alert, by email and by text, carries the display name, `place` and the times; the all-clear carries the display name only. So the outsider-facing text is `place` (member-typed, was unscreened), `who` and the member's own display name (both display names, screened when they are stored, `users/service.go:100`). `trusted_contacts.name` is screened as well, but I first described it wrongly as going out: it is in none of those messages and is shown back only to the member who typed it, so that one is defence in depth and not a leak.
- `group_dates.venue` and `group_dates.address` are shown to every member of both groups of a match.
- `communities.tag` and `groups.activity_label` are shown to everyone who browses communities or groups. The earlier checks screened the name and the description of each and not these two. The static scan I wrote first called both screened, because the file screens other fields; only the behavioural probe found them.

All six columns failed their probe before the fix and fail again when the fix is removed. `date_plans.who` is exempt: it is the match partner's display name, copied only when they are shown in full, and `users/service.go:100` screens a display name before it is stored (that profile update is the only code that writes `profiles.display_name`).

**Not fixed, on purpose: `live_rooms.title` was never screened.** `live/service.go` (`StartThemed`) checks the length and control characters of a stream's title and stores it without `VetText`, though the same package screens chat, the pinned line and poll questions. The title is public text in the room list. It was reachable by one admin click from 1 November, when the live code was put back behind a switch that defaults to off, until decision 268 removed that switch; the development database never had it on, and nothing is deployed, so I know of no exposure. It stays unfixed because the feature cannot be reached: the routes mount only with `ENABLE_LIVE_STREAMS=true`, `config.Load` refuses that in production before the database connects, `server.New` panics on the same combination for a Config built any other way, and the deploy config sets `ENV=production` (an unset or misspelled `ENV` also counts as production). The column test records `live_*` and `audio_*` as archived with the trigger: re-enabling needs a new decision and every free-text column of those tables screened, with a probe. For five days the documents said these features were removed while the code was one click from reachable (decision 245 against commit `c258117`); decision 268 makes them agree.

**Fixed: the users service was built six times, and only one copy could end a session.** `server.go` called `newUsers(d)` at six places (the router, the geo service and four background jobs; seven services at run time, because the geo service is built twice). `SetSessionRevoker` was called only on the router's copy. A photo scan that finds a CSAM hit records it and then ends the member's sessions through that revoker (`csam.RecordHit` skips the step when it is nil), so an upload through any other copy would have recorded the hit and left the member signed in. Nothing was wrong at the time, since only the router's copy takes uploads; it was a trap for the next change that let another module accept a photo. `newUsers` now attaches the revoker itself, so every copy has it. The copies are still separate instances; the fix is that none can be built without the revoker. `TestEveryUsersServiceInTheProcessHasTheSessionRevoker` checks each copy that `server.New` and `NewGeo` build (the jobs build theirs through the same `newUsers`), and `TestUsersServiceIsBuiltInOnePlaceOnly` fails if the server package gains a second place that calls `users.NewService`. Both were mutation-checked: removing the call from `newUsers` fails the first, adding a second constructor fails the second. Still open, in the same test shape: `auth.denialRecorder`, `csam.current` and `levels.CacheTTL`. The ID-check service has the same shape (its job copy has no revoker), but that copy only sweeps and never takes a photo.

*What the column test does not cover:* columns that are not `text` or `varchar` (the 12 `jsonb` and array columns, for example the captions inside `profiles.photos`, which `photos_order.go` screens but this test does not probe), chat bodies (end-to-end encrypted, in MongoDB), and the *exempt* entries, which are reasons I checked by reading the code and not by a test. A wrong exemption is the way this gate would fail, so each one names what to read to check it.

## Before the push: what is public, and what is on this machine

- **Update, 6 November: the repository is now private.** The owner changed it and checked logged out in a private window: the URL answers 404. Everything below describes the state before that; the 60 published commits stay published.
- **The repository was public.** Checked logged out, with no token: `github.com/sainivishalza/connectme` and its API answer `private: false`, created 28 October, last pushed 5 November. It has no forks, no stars and no watchers. A web search does not list it; grep.app could not be queried (it puts up a bot challenge), so I cannot say it is not indexed there. 60 commits are already published, across six branches, so history rewriting is closed for those; the full-history scan above covered them and found no real secret. 46 commits are local only (`origin/chat-view-once..HEAD`; the earlier "90+" was the distance from `main`, which is 104).
- **What is already public, and what a push adds.** Going private does not un-publish: `docs/SECURITY_AUDIT.md`, `docs/CSAM_RUNBOOK.md`, `docs/AUDIT.md`, `docs/SECURITY_MFA_DESIGN.md` and `docs/SECURITY_RLS_DESIGN.md` are all in the 60 published commits (first published 17 to 30 October). Those versions already say, in the owner's own words, that there is no CSAM provider adapter, that end-to-end encrypted chat media, short videos and voice intros are unscanned, that MFA and row-level security were designed and not built, and that branch protection is not on. So the main unfixed items were public before this work. The 46 local commits add the findings of this review, and the ones that were open (the drink and pairing leaks, the other-group member cards, the Most Likely To poll, the CSAM trail) are fixed in the same commits. What remains in them is accepted compromises, owner decisions and the counsel list.
- **Make it private before the push anyway.** It costs nothing and stops further publication. Settings, General, scroll to Danger Zone, Change repository visibility, Make private. I could not do it: the browser I have is not signed in to GitHub as you (the settings page answers 404), and I will not sign in on your behalf.
- **Real third-party credentials sit on this machine, never committed.** The local `.env` has real values for LiveKit Cloud (key and secret), SMTP (user and password) and the Firebase service account (`backend/firebase-key.json`, which can mint tokens for the project). The database, cache and JWT values in it are local development ones. None is tracked, none was ever committed (`git log --all`), and the folder is not in any synced location or backup I could find (Desktop is not redirected into OneDrive; the project is outside the OneDrive, Google Drive and iCloud folders; File History was never set up; there are no restic, rsync or rclone tasks). I cannot see Windows restore points or a backup tool outside what I checked.
- **To do, by the owner, before the push:** rotate all three in their consoles (`docs/RUNBOOK.md`, "Rotating the three credentials"), then keep the new values out of the project folder with `ops/dev/secrets.ps1` (Windows per-user encryption; `.env` keeps only names and non-secret defaults). I have not touched your `.env` or the key file, because the running development stack depends on them and the old values should be revoked, not just moved.
- **Explicit ignore rules and a guard.** The secret files are ignored by exact paths (`/.env`, `/backend/.env`, `/backend/firebase-key.json`, `/mobile/android/app/google-services.json`, `/mobile/android/key.properties`, `/mobile/ios/Runner/GoogleService-Info.plist`, and the other services' `.env`) as well as the broader patterns, and `ops/ci/check_tracked_source.py` fails if any secret-looking file (an `.env` other than `.env.example`, a key, a service-account or Firebase file, a keystore) is ever tracked; it fails on a fake one (checked).
- **Branch protection is yours to turn on.** `.github/CODEOWNERS` names the owner for the workflows, `.gitignore`, `.gitleaksignore`, the hooks, `ops/ci/` and the allowlist, but it only enforces anything once branch protection on `main` (and any branch you protect) requires a code-owner review. That is a GitHub setting; I have not changed it.
- **A flake, fixed after the push.** The integration package opened a new Postgres pool (five connections held open), Redis client and Mongo client for every test, so one run on this machine used up about 14,600 local ports (TIME_WAIT) and failed together; a rerun passed. `setup(t)` now reuses one set of connections for the whole run, closed in `TestMain`. `TestSetupDoesNotOpenNewConnectionsPerTest` counts connections as Postgres and Redis see them: 20 environments opened 126 Postgres sessions and 22 Redis connections before, and none after. The package runs in about 120s instead of 180s, and ports in TIME_WAIT after a run dropped from about 2,000 to about 240.
- **The Firebase service account is far broader than push needs.** The key is for `firebase-adminsdk-fbsvc@connectme-2282b.iam.gserviceaccount.com`, the default Firebase Admin SDK account, and it still works. I could not list its role names (it may not read the project's IAM policy: 403), so I asked Google which of 26 permissions it holds. The app needs one, `cloudmessaging.messages.create`, to send a push. It also holds the permissions to create, update, delete and read Firebase Authentication users and change the sign-in configuration, update the Firebase project, read and delete Firestore/Datastore entities, read and delete Cloud Storage objects and **delete buckets**, and get access tokens for service accounts. It does not hold IAM administration, project deletion, service enabling, compute, BigQuery or Secret Manager. The app uses none of Firebase Auth, Firestore or Storage. Replace it, do not just rotate it: create a dedicated service account for the API whose only role is **Firebase Cloud Messaging API Admin** (`roles/firebasecloudmessaging.admin`) or a custom role with `cloudmessaging.messages.create`, generate its key, and delete the old account's keys. I used the old key for the read-only checks above, the first time anything other than the app has used it.


- **Firebase service account replaced (2026-11-06).** The old admin account `firebase-adminsdk-fbsvc` was replaced for push by `connectme-fcm-push`, a dedicated account that sends push messages and does nothing else. The old key is being revoked once a push has been confirmed with the new one (if Google refuses to delete the default account, it stays with zero keys: "account retained (default), all keys revoked"). The new key lives outside the repository at `%USERPROFILE%\.connectme\firebase-key.json` and `.env` points to it. That key was exposed in an AI-assistant transcript on this machine when the file was attached to the chat, so it will be rotated at the end of this round: a fresh key saved straight to that path, a push verified, then the exposed key deleted. Only the path is ever given to the assistant, never the file.
