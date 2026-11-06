# ConnectMe: notes for anyone (human or AI) changing this repository

Go API in `backend/`, Flutter app in `mobile/`, Python FastAPI in `ai-service/`, Node realtime relay in `realtime/`. Postgres/PostGIS, Redis, MongoDB.
Tests that touch the databases need the compose stack and these variables (otherwise they skip silently, except `backend/internal/integration/free_text_columns_test.go`, which fails: a silent skip on a safety gate is worse than no test): `TEST_POSTGRES_URL`, `TEST_REDIS_URL`, `TEST_MONGO_URL`.

## Commands

- Everything: `make check` (build, vet, `go test -race`, `flutter analyze`, `flutter test`, `pytest`, realtime tests, `govulncheck`).
- Backend: `cd backend && go test ./...` (run the API from `backend/` with `.env` sourced).
- App: `cd mobile && flutter analyze && flutter test`.
- Web preview: `flutter build web --release --dart-define=DESIGN_GALLERY=true --dart-define=API_BASE=http://127.0.0.1:8080 --dart-define=REALTIME_BASE=http://localhost:3001` (without the relay address the web app tries the page server for its socket), serve `mobile/build/web` on port 3000 (the only origin the API allows).

## Claude Code setup

`.claude/settings.json` denies reading or editing secrets and force-pushing, and `.claude/hooks/guard.py` hard-blocks `rm -rf`, force-push, `reset --hard`, skipping git hooks, secret files and edits to existing migrations. Test it with `python .claude/hooks/guard.py --selftest`. Project skills: `connectme-debug`, `connectme-screen`, `connectme-release` (`.claude/skills/`). The official Dart MCP server (`dart mcp-server`) is registered locally (`claude mcp add dart -- dart mcp-server`); it runs on this machine only.

Deep links are `connectme://app/<screen>` and only the screens listed in `mobile/lib/core/router/deep_links.dart` open from outside. Add a screen there (with a test) before linking to it, and never put a token or other secret in a link.

## Security rules for every change

These are rules, not suggestions. Each one exists because of a real finding in `docs/SECURITY_AUDIT.md`.

1. **Register every new route and WebSocket event.** Add it to `docs/SECURITY_ROUTES.md` (regenerate with `UPDATE_SECURITY_ROUTES=1 go test ./internal/integration -run TestWriteSecurityRoutes`) with its auth, ownership check, rate limit and role. The route-registry test fails if you do not.
2. **Every route that takes an id uses the shared authorization helper** and has a cross-user test in `backend/internal/integration`: a stranger gets **404** (not 403), an unauthenticated caller 401, a blocked user 404.
3. **SQL only through parameters.** Dynamic identifiers (column or sort names) come from an allowlist in code, never from the request.
4. **Never log** secrets, tokens, passwords, Authorization headers, message bodies, ciphertext, coordinates, request bodies, email addresses or phone numbers. Use `utils.MaskEmail` / `utils.MaskPhone` if you must mention one. The log tests will fail if you do.
5. **Outbound fetches go through the safe-fetch client** (`pkg/safefetch`) whenever any part of the URL or host can be influenced by a user. **Uploads go through the shared upload validator** (`pkg/uploadcheck`). Do not write a second one.
6. **Request structs are explicit.** List the fields, decode with `DisallowUnknownFields`, never bind a request straight into a database model (`role`, `is_verified`, `tier`, `coins` must be impossible to send).
7. **Never commit a secret and never put a server key in the Flutter app.** The app may only read `API_BASE` and `REALTIME_BASE` from `--dart-define`. If you find a secret, report `file:line` and a redacted prefix only, and say it must be rotated.
8. **New dependencies need a reason** in the pull request and must pass `govulncheck`, `pip-audit` and `npm audit`.
9. **Moderation and CSAM checks fail closed.** If screening cannot run, refuse the request (`503 moderation_unavailable`); never let content through unchecked.
10. **Session checks fail closed for staff and for writes** when Redis is unavailable.
11. **Never edit or delete an existing migration.** New migrations only; never drop or rewrite data.
12. **Never weaken a control to make a test pass.** No skipped tests, no `//nolint`, no loosened assertions, no commented-out code. Every fix gets a test that fails before the fix and passes after.
13. **Before you say a task is finished**, run `make check` (build, vet, `go test -race`, `flutter analyze`, `flutter test`, `pytest`, realtime tests, `govulncheck`) and state the results. If a check cannot run on your machine (for example `-race` needs a C compiler), say so plainly and do not claim it passed.
14. **Security events leave a trail.** A new sign-in, password, session or account-erasure path records its outcome with `authaudit.Record` (`backend/internal/authaudit`): who (user id), what (a fixed event name and reason), and from where (a coarse network, never the full address). The record has no free-text field on purpose; never add one, and never put a password, token, email address or message in it. Staff actions go to `staff_audit_log` instead. Both tables are append-only.

## UI rules

Read `DESIGN.md` before any UI change. In short:

- All colours, type, radii, spacing and motion come from `mobile/lib/core/theme/` (`Palette`, `ModeLight`, `Radii`, `Space`, `Motion`, `AppTheme`). No hard-coded values in screens.
- Build from the shared widgets (`mobile/lib/shared/widgets/`); add a new shared widget before hand-building the same thing twice, and show it in the component gallery (`/design`).
- Every screen has loading, empty, error and content states. Prefer `Skeleton` to a spinner when the shape is known.
- Motion is calm and always stops for reduced motion. No bounce, no confetti.
- Fonts are bundled. Never add `google_fonts` or any CDN font/icon/image for chrome (privacy).
- Check a UI change in the gallery and on the real screen, light and dark, before calling it done.

## Working rules

- Install the git hooks once: `make hooks` (secret scan, gofmt, go vet before every commit).
- Do not delete working features without asking first; the full app is kept at the tag `archive/full-scope`.
- Every optional feature is behind an admin switch (`docs/FEATURE_SWITCHES.md`). New optional features register in `backend/internal/featureflags` and mount behind `flags.Gate`; core features (auth, chat, safety, payments) never do.
- Product or legal questions are decided by the owner, not guessed. Ask.
