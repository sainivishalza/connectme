# Feature audit against the 13 features other dating apps are known for

Written 2026-11-14 from the code and `docs/FEATURES.md`. Source of the list: the
"Most Popular Dating Apps by Country" brief (F1 to F13). The brief's own caveat applies:
some of its "why famous" notes are unverified, so nothing below relies on them.

## Executive summary

ConnectMe already has nine of the thirteen features and is ahead of most of the apps in
the brief on privacy. What it lacks is not another copy of what others do. The five
things to do, in order:

1. **Crossed paths (F5): build now.** The only distinctive idea in the list that is
   missing, and it fits the product: it can be built *more* privately than the app it
   comes from (only while the app is open, nothing in the background, opt-in, 48 hours).
2. **Like a specific prompt or photo (F2): build now.** Small, and it raises the
   match-to-conversation rate: the first message already has something to talk about.
3. **A gentle "say hello" nudge after a match goes quiet (F3, lighter form).** No expiry
   and no pressure, which the brief calls manipulative.
4. **Skip:** women-first chat, religion/caste/horoscope filters, couple profiles, gated
   sign-up. Each fails on product fit or legal weight (reasons below).
5. **Later, needs outside parties:** a real photo-liveness vendor (the check is built,
   the vendor is a launch blocker) and the Apple payment rule (docs/IOS.md).

## Inventory

| # | Feature | Status | Evidence |
|---|---|---|---|
| F1 | Swipe/cards with mutual-match chat | **Done** | swipe deck with gestures, match screen, end-to-end encrypted chat (`mobile/lib/features/discovery`, `backend/internal/matching`, `chat`) |
| F2 | Profile prompts people can react to | **Partial** | three prompts per profile (`users/prompts.go`), like-with-a-note (140 characters); a like cannot yet point at one prompt or photo |
| F3 | Women-first or time-limited chat | **Partial** | timers exist for anonymous matches (reveal timer, random chat expiry) and disappearing messages; none for ordinary matches |
| F4 | Verification and trust badges | **Partial** | ID check with liveness built and tested, badge on every card (`idcheck`); no real vendor yet, so it is a stub in production |
| F5 | Crossed paths | **Missing** | closest is "missed connections", which only works inside a hotel or event check-in |
| F6 | Nearby grid or radar | **Done** | Nearby with 1, 2 or 3 columns, distance in rough steps, Explore a city |
| F7 | Gated or screened onboarding | **Missing** | email verification and optional ID check; no invite or waitlist |
| F8 | Long compatibility questionnaire | **Done** | compatibility quiz with a match percentage on cards (`quiz`) |
| F9 | Cultural or religious controls | **Partial, on purpose** | goal, kids, languages; religion, politics and health are deliberately not collected (decision 150) |
| F10 | Privacy controls | **Done** | Open / Incognito / Hotel, Invisible, anonymous cards, view-once media, app lock, hide "active", hide join month |
| F11 | Detailed filters | **Done** | goal, kids, drinking, smoking, exercise, language, verified-only, age, radius |
| F12 | Regional language and city search | **Done** | English, Hindi, Spanish, Thai; Explore a city (30 cities, Thai ones first) |
| F13 | Couple profiles and open preferences | **Partial** | double dates and group dates exist (`groups`); no couple profile |

## Scorecard for the gaps

Scores are 1 to 5. Effort: S is days, M is two to three weeks.

| Feature | Value | Distinct | Effort | Risk | Fits us? | Verdict |
|---|---|---|---|---|---|---|
| F5 Crossed paths | 4 | 5 | M | High if done carelessly: location history, stalking. Manageable with the design below | Yes: location-first, privacy-first | **Build now** |
| F2 Like a prompt or photo | 4 | 2 | S | Low | Yes | **Build now** |
| F3 Gentle nudge (no expiry) | 3 | 2 | S | Low if capped (one nudge, respects quiet hours) | Yes | **Next** |
| F3 Women-first | 2 | 3 | M | Excludes non-binary and gay members; the app is mode-based and anonymous-first, so a gender rule contradicts it | No | **Skip** |
| F3 Expiring matches | 2 | 1 | S | Dark pattern: loses matches to a clock | No | **Skip** |
| F4 Trust checklist ("email, ID checked") | 3 | 2 | S | Low | Yes | **Later**, after a liveness vendor |
| F4 Single trust score | 2 | 2 | S | Gamifies safety and hides what was checked | No | **Skip** |
| F7 Gated sign-up | 2 | 3 | M | Hurts growth while the member base is small | Not yet | **Skip** for now |
| F9 Religion, caste, horoscope filters | 3 | 2 | M | Special-category data, legal weight in most markets; decision 150 says no | No | **Skip** |
| F9 Family or chaperone in chat | 2 | 3 | L | Breaks end-to-end encryption and consent | No | **Skip** |
| F13 Couple profiles | 1 | 2 | M | Niche | No | **Skip** |

## Roadmap

- **Phase 1 (one to two weeks):** F5 crossed paths backend and app; F2 like a prompt.
- **Phase 2 (three to six weeks):** F3 nudge; F4 trust checklist; the iPhone launch
  work (docs/IOS.md).
- **Phase 3:** a photo-liveness vendor; invite-a-friend if the member base needs it.

## Technical design: Crossed paths (top feature)

**What the member sees.** A "Crossed paths" list on Discover: people who were near them
at about the same time in the last 48 hours, each with a phrase such as "Yesterday
afternoon, nearby". Never a map, a place name, an exact time or a count.

**What it stores, and for whom.** Only members who switched it on (off by default,
Profile > Privacy) and are in Open mode. A row says: this member, this grid cell
(the same 0.01 degree cells, about 1.1 km, that the app already never goes below), this
two-hour window. Rows are deleted after 48 hours by a retention subject, when the member
turns it off, when they go Incognito, Hotel or Invisible, and with the account.

**When it records.** Only when the app is open and already sends the member's location.
There is no background location and no new permission; the app says so on the switch.

**How two people cross.** Same cell (or a neighbouring one, so a street between cells
still counts) in the same two-hour window, both opted in, both in Open mode, not blocked
either way, not banned, not already swiped or matched. Shown through the same card
builder as everywhere else, so every visibility rule applies unchanged.

**What it deliberately does not do.** No push notification (a "someone was near you"
buzz teaches people to track others), no history beyond 48 hours, no repeat counts (how
often someone passes a place is the signal a stalker wants), and a switch that works both
ways: if you turn it off you stop appearing and stop seeing.

**Risks.** (1) Location is personal data: the switch text states exactly what is kept
and for how long, the export lists it, the retention registry deletes it, and a test
fails if a table is added without a rule. (2) Someone could send a made-up location to
see who is somewhere. That reveals no more than Nearby already does at the same
precision (Nearby shows Open members within a radius), and it only reveals members who
opted in. (3) Store policy: foreground-only location with a clear purpose is the
accepted case. The feature ships behind an admin switch, off.

## Technical design: Like a prompt (second)

A like may carry `target: {kind: "prompt"|"photo", slot}`. The server checks the slot
exists and is visible to the liker, stores it with the swipe, and the match's opening
card quotes that prompt answer or photo caption beside the note. Anonymous senders
cannot attach one (the quoted text could identify them, as with notes today).

## Technical design: nudge (third)

One reminder, 24 hours after a match with no message from either side, to both people,
using the existing push preferences and quiet hours, with one conversation starter from
the Wingman. Never a second nudge, never a countdown, and the match never expires.

## Risks and open questions

- Crossed paths ships off. Turning it on for everyone is an owner decision, because it
  is the feature with the most legal and store-review weight.
- Women-first chat is skipped. If a market (for example a women-led launch) needs it,
  it can be an optional mode later, not a rule.
- A marriage-market version (family involvement, religion filters) would need legal
  advice per country first; decision 150 stands until then.
- No real photo-liveness vendor is configured; the "verified" badge is only as strong
  as the vendor, and this is a launch blocker already listed in docs/DEPLOYMENT.md.
