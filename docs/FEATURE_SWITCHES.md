# Feature switches

Every optional feature can be turned on or off from the admin dashboard (sign in as an **admin**, open the **Features** tab). A switch takes effect without restarting the server: within `FEATURE_CACHE_MS` (default 3 seconds) on every server, immediately on the one you used.

## What a switch does

- **Off**: the feature's API routes answer `404` for everyone, and the app (which asks `GET /features`) hides its tiles and buttons. Staff can still end streams, remove content and handle reports, because moderation routes are not behind the switch.
- **On**: routes and app entry points come back. Nothing is deleted either way; switching off never touches data.
- A feature the server cannot run (for example Calls without `LIVEKIT_URL`, videos without `ENABLE_VIDEO`) shows **Not available on this server** with the reason, cannot be switched on, and reports off to the app even if a stale switch says on.
- Switching on **Short videos** or the **Investor board** asks for confirmation first, because each needs moderators, a scanner or legal sign-off. The confirmation is enforced by the API (`confirm: true`), not only by the dashboard.
- Every change is written to the staff audit log (`feature_toggle`, who, which feature, on or off).

## Launch state

| Ships **off** | Ships **on** |
|---|---|
| Short videos, Investor board, Purchase analytics, Daily picks, Crossed paths, Gentle nudge | Calls, Moments / Little Universe / Missed connections, Nearby groups, Forums, Follows, Group dates, Random chat, Games, Compatibility quiz, Profile stories, Levels, Sponsored cards |

Defaults live in `backend/internal/featureflags/featureflags.go`. A row in `feature_flags` overrides the default; deleting the row goes back to it.

## Not switchable on purpose

Sign-in, profiles, matching, chat, hotel mode and location, safety tools, privacy and data export, payments, push notifications, ID checks, moderation. Nobody should be able to switch these off by accident. They are not in the registry, so `PUT /features/admin/chat` answers `404`.

## Adding an optional feature

1. Add it to `registry()` in `internal/featureflags/featureflags.go` with a title, description, group, default and (if it needs something from the server) a `needs` check. Give it a `Risk` text if switching it on needs a second thought.
2. Mount its routes behind `flags.Gate("<key>")` in `internal/server/server.go`.
3. In the Flutter app, tag the tile or button with the same key (`ref.features.allows('<key>')`) and add the key to `Features._launchDefaults` only if it ships on.
4. Add a test that the routes answer `404` while off, and regenerate `docs/SECURITY_ROUTES.md`.

## Purchase analytics (ships off)

Counts which paywall or offer was shown and which plan or coin pack was picked, so the offers can be improved. It is first-party (nothing leaves the server), and only fixed values can be stored: an event name, a screen name and a plan or pack id, never free text, so no message, profile detail or location can be recorded. The member id is dropped if the account is erased. Switch it on only after your privacy notice says it is collected. The funnel queries are in `docs/MONETIZATION_METRICS.md`.

- **Live streams and audio rooms have no switch.** They were removed from launch (decision 268). `ENABLE_LIVE_STREAMS` mounts `/live` and `/audio`; production refuses it (`config.Load` fails to start, and `server.New` panics if a Config built any other way reaches it); default off. `LIVEKIT_URL` alone does not turn them on: it carries calls.
