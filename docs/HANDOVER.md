# ConnectMe: handover for the next developer or AI assistant

Written 25 December 2026, at commit `a31e667` on `main`. Read all of this before changing anything.
When this file and the code disagree, the code wins. Fix this file.

## 1. Read these, in this order

1. This file.
2. `CLAUDE.md`: the security, UI and working rules. They apply to every assistant and every person, not only Claude.
3. `CONTEXT.md`: the words of the product. Use them exactly (Member, not user, in product text).
4. `DESIGN.md`: the design system. Read before any screen change.
5. `docs/DECISIONS.md`: 289 numbered decisions. Search it before "fixing" something that looks odd.
6. As needed: `docs/SECURITY_AUDIT.md`, `docs/SECURITY_ROUTES.md`, `docs/FEATURES.md`, `docs/FEATURE_SWITCHES.md`, `docs/DEPLOYMENT.md`, `docs/RUNBOOK.md`, `docs/CSAM_RUNBOOK.md`.

`README.md` is partly out of date (for example it says the Firebase plugin is not in the app; it is).

## 2. What the product is

ConnectMe is a privacy-first dating app. A member chooses how visible to be:

- **Open**: shown normally.
- **Incognito**: shown as an anonymous card (no name or photo) until both reveal.
- **Hotel**: meets only other guests of the same hotel; everything from the stay is deleted 24 hours after checkout.

Features: swipe, likes and super likes, matches, end-to-end encrypted chat (text, photo, video, voice, view once, disappearing), voice and video calls, group and double dates, games, compatibility quiz, forums, posts, communities, safety (block, report, blocked contacts, trusted contacts, date plans), ID check reviewed by a person, subscriptions (Silver, Gold, Platinum), coins and gifts, a moderator dashboard.

It is **not launch-ready** and **not deployed**. It runs only on the owner's computer.

## 3. Architecture

| Part | Technology | Folder | Port |
|---|---|---|---|
| App (Android, web; iOS not built) | Flutter, Riverpod 3, go_router, `libsignal_protocol_dart`, Dio | `mobile/` | 3000 and 3002 for the web preview |
| API | Go 1.27.5, chi, pgx | `backend/` | 8080 |
| Realtime relay | Node.js 22, Socket.IO, Redis adapter | `realtime/` | 3001 |
| AI service (moderation, scoring, group helper) | Python 3.12, FastAPI, ONNX Runtime | `ai-service/` | 8000 |
| Data | PostgreSQL 16 + PostGIS, MongoDB 7 (chat ciphertext only), Redis 7 | `docker-compose.yml` | 5432, 27017, 6379 |
| Ops | Prometheus, Grafana, Kubernetes manifests (never applied), backup drill | `ops/` | |

A message's path: the app encrypts it on the phone, the API stores the ciphertext in MongoDB, Redis passes an event to the relay, the relay tells the other phone. The server cannot read messages.

The "signals" mechanism: after a successful write, the API publishes a topic name on Redis (`backend/internal/signal`). The relay forwards it. The screen then re-reads through the normal API. A signal carries no data.

### Where things are

- `backend/internal/<module>/`: one folder per area (auth, users, matching, chat, moderation, games, payments, privacy, retention, featureflags, contacts, signal, and so on).
- `backend/internal/integration/`: most backend tests, including the safety registries.
- `backend/internal/server/server.go`: where routes are mounted.
- `backend/migrations/`: numbered SQL, currently up to `089`.
- `mobile/lib/features/<area>/`: screens, widgets and repositories.
- `mobile/lib/core/`: theme, router, network client, models, providers.
- `mobile/lib/shared/widgets/`: reusable widgets.
- `mobile/test/`: app tests.

## 4. Rules that must not be broken

The full list is in `CLAUDE.md`. The ones most often at risk:

1. **Every new route** is registered in `docs/SECURITY_ROUTES.md` (regenerate with `UPDATE_SECURITY_ROUTES=1 go test ./internal/integration -run TestWriteSecurityRoutes`). A route with an id also needs an ownership rule in `security_routes_test.go` and a cross-user test: stranger gets 404, signed out gets 401.
2. **SQL only with parameters.** Never join strings into SQL, not even constants: a test fails the build.
3. **Every new text column** is added to the registry in `free_text_columns_test.go`. **Every new table** gets a retention rule in `retention_coverage_test.go`.
4. **Never edit or delete an existing migration.** Add a new one. Never drop or rewrite data.
5. **Never log** secrets, tokens, message bodies, coordinates, email addresses or phone numbers.
6. **Moderation and CSAM checks fail closed.**
7. **Never weaken a check to make a test pass.** No skipped tests, no `//nolint`, no loosened assertions.
8. **Every fix has a test that fails before the fix.** Write the test first.
9. **Never commit a secret** and never put a server key in the app.

## 5. How the owner wants you to work

- Act as an independent partner. Do obvious fixes without asking.
- **Commit and push only when asked.** Commit only when the checks are green.
- **Do not install anything on the owner's phone** unless asked.
- **Ask first** before: downloads (name, source, size), deleting data, changing billing or paid plan benefits, the free message limit, ID-check or face data, reading or sending any stored credential, and changing Windows or Docker settings.
- Product and legal questions are the owner's decision.
- Never print values from `.env`. Test credentials live in gitignored files (`ops/dev/test_account_2.txt`, `ops/dev/demo_data/.state/`); do not paste their contents into chats or commits.
- A "Thai-friendly pack" design reference exists outside the repository. Never commit or copy its branding, wording, colours or dark theme.
- Say plainly what was not tested.

## 6. UI rules (short form of `DESIGN.md`)

- Porcelain and ink neutrals, one coral accent (`ColorScheme.secondary`). Mode colours only where they carry meaning.
- No emoji, no exclamation marks, sentence case, no italics, no gradients on chrome.
- All colours, spacing (4-point scale), radii and motion come from `mobile/lib/core/theme/`.
- Lists load with skeletons, not spinners (a test enforces it).
- Every screen has loading, empty, error and content states. Check light and dark.
- **Trap:** the theme's `FilledButton` is full width. Inside a row, `Wrap` or list tile it needs `style: FilledButton.styleFrom(minimumSize: const Size(0, 48))`, or the text beside it is squeezed to one letter a line.

## 7. Setting up and running

### The owner's computer (Windows 11)

The shells may not have the tools on `PATH`. They are at:

- Go: `C:\Users\user\go-sdk\go\bin` (tools installed by Go: `C:\Users\user\go\bin`)
- Flutter: `C:\Users\user\flutter\bin`
- Python: 3.14 and 3.15 are installed; CI uses 3.12.
- No C compiler (so `go test -race` cannot run locally; CI runs it), no `make`, no `gh`.

Working copies use CRLF line endings.

### Local services

```bash
cp .env.example .env            # fill in passwords, JWT_SECRET (32+ bytes), AI_SERVICE_KEY
docker compose up -d            # PostGIS, Redis, MongoDB, AI service
cd backend  && go run ./cmd/server                 # API; applies migrations
cd realtime && npm ci && npm start                 # relay
cd mobile   && flutter build web --release --dart-define=DESIGN_GALLERY=true \
    --dart-define=API_BASE=http://127.0.0.1:8080 --dart-define=REALTIME_BASE=http://localhost:3001
# serve mobile/build/web on port 3000
```

The API and relay only accept browser origins listed in `APP_ALLOWED_ORIGINS`. Calls need a LiveKit server and `LIVEKIT_*` values.

**Warning (25 December 2026):** Docker Desktop is using a new, empty disk on C:. The previous disk, which holds the development database and test accounts, is at `D:\DockerData\DockerDesktopWSL\disk\docker_data.vhdx` (about 65 GB). Do not delete it, and do not "purge data" or "reset to factory defaults". Ask the owner before changing the disk location, and copy the file first.

## 8. Checking a change

Everything must pass before a change is called finished.

```bash
# Backend: throwaway databases, so real data is never touched
docker run -d --rm --name connectme-check-pg -e POSTGRES_USER=ci -e POSTGRES_PASSWORD=ci -e POSTGRES_DB=ci -p 127.0.0.1:55432:5432 postgis/postgis:16-3.4
docker run -d --rm --name connectme-check-redis -p 127.0.0.1:56379:6379 redis:7-alpine
docker run -d --rm --name connectme-check-mongo -p 127.0.0.1:57017:27017 mongo:7
export TEST_POSTGRES_URL="postgres://ci:ci@127.0.0.1:55432/ci?sslmode=disable"
export TEST_REDIS_URL="redis://127.0.0.1:56379/0"
export TEST_MONGO_URL="mongodb://127.0.0.1:57017/ci"
cd backend && go vet ./... && go test -p 1 ./... -count=1 && govulncheck ./...

cd mobile     && flutter analyze && flutter test
cd realtime   && npm test && npm audit --omit=dev
cd ai-service && pytest -q && pip-audit -r requirements.txt --ignore-vuln CVE-2026-137940
```

Without the three database variables most backend tests skip silently. Check that they really ran.

Last known results at `a31e667`: backend 32 packages passed, `govulncheck` clean, 1417 app tests passed, analyze clean, web build succeeded.

**CI** is GitHub Actions (`.github/workflows/ci.yml`), free because the repository is public. Run 60 passed every job. Run 61 (for `a31e667`) was still running when this was written: check it first.

The one ignored advisory is Pillow CVE-2026-137940 (no fixed release; the service never calls `ImageMath`; decision 286). Remove the flag when Pillow ships a fix.

## 9. How to add things

**A route:** add it in the module's `Routes`, with a rate limit and auth; explicit request struct with `DisallowUnknownFields`; regenerate the route map; add the cross-user test.

**A table:** new migration; retention rule; text column registry; consider the data export (`internal/privacy/export.go`) and account erasure (foreign key to `users` with `ON DELETE CASCADE`).

**An optional feature:** register it in `backend/internal/featureflags`, mount behind `flags.Gate`, hide app tiles with `features.allows('<key>')`. Core features (auth, chat, safety, payments) are never switchable.

**Anything that hides or shows a person:** all blocks live in the `blocks` table; use `users.NotBlockedSQL`. Outward profiles go through the one profile projection so anonymous cards never gain a name, photo, age or location.

**A rule about a chat type:** put it in `ConversationCapabilities`, not in `chat_screen.dart` (a test forbids that screen from branching on conversation facts).

## 10. Feature switches

Ship off: short videos, investor board, purchase analytics, daily picks, crossed paths, gentle nudge. Ship on: calls, posts, groups, forums, follows, group dates, random chat, games, quiz, profile stories, levels, sponsored cards. Live streams and audio rooms are removed from launch; production refuses `ENABLE_LIVE_STREAMS`.

## 11. Recent work (newest first)

- Gender and interest filters in the app; "active" line on swipe cards; VIP likes first in "Likes you"; shared-interest ordering among equally near people; blocked contacts by email or phone (migration 089, `/moderation/blocked-contacts`, screen under Safety). Decisions 287 to 289. **These screens are covered by automated tests only; they have not been tried signed in in a browser or on a phone.**
- Go 1.27.5, relay package updates, the Pillow exception.
- Group chat: warning and re-trust when a member reinstalls (285).
- Unread marks in the chat list, calmer chat screens (284); "Join" line for truth or dare.

## 12. Deliberately not built (do not add without the owner)

- Rewind stays pass-only (decision 156).
- Appearing in a city you are not in (277): it serves romance scammers. Browsing a city exists.
- Automated face matching (143): needs a vendor and is an owner decision. ID checks are reviewed by a person.
- Free-text profile search, a music-service anthem, importing the phone's address book.
- Religion, politics and health fields (150). Expiring matches, women-first chat.
- A security code for group chats (248).

## 13. Open items

**Owner only**
- Replace the old Firebase, LiveKit and email (SMTP) keys.
- Decide whether the GitHub repository stays public. It contains the security documents. The assistant recommended private; private brings back the CI billing block.
- Choose a server host and deploy. Unread marks, contact blocking and the new ordering need the updated server.
- Retention periods (with a lawyer); review of the privacy policy and terms in `docs/legal/`, which should mention blocked contacts and ranking by past likes.
- Real providers: CSAM scanning and reporting, ID liveness, video scanning, live payment keys. Production refuses to start with the stubs that are unsafe.
- Apple account and a Mac for iOS; decide Apple in-app purchase or Stripe.
- Native-speaker review of the Thai text.

**Engineering**
- Test calls, video, voice notes, camera and push on real phones. The phone has an old build.
- Restore or recreate the development database, then browser-check the screens in section 11.
- A camera refusal on a video call probably shows "Could not connect" (from reading the code, not tested).
- A blocked match disappearing can hint that the person is on ConnectMe.
- Messages sent to a group between a member's reinstall and their approval stay unreadable for that member.
- The unread mark has no count; a reaction also shows as "New activity".
- Unused old branches exist. Three local ones have unpushed commits (`chat-view-once`, `mvp-purge`, `security-hardening`); the owner chose not to push them. The full earlier app is kept at the tag `archive/full-scope`.

## 14. Before your first change

1. `git status`, `git log --oneline -10`, and check the latest CI run.
2. Run the checks in section 8 and confirm a green baseline.
3. Search `docs/DECISIONS.md` for the area you are about to touch.
4. Write the failing test, make it pass, run the checks, then report what you did and did not verify.
