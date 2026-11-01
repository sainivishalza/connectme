# ConnectMe design system: "the hour you choose to be seen"

Read this before touching any UI. The values here are the ones in code
(`mobile/lib/core/theme/`); if they ever disagree, the code wins and this file
is wrong, so fix it.

## The idea

The interface is quiet and neutral: porcelain and ink, hairlines, one serif.
Colour with *meaning* belongs to the three **visibility modes**, each a time of
day with its own light. A mode's light appears where it carries information:
the mode panel, avatar rings, the glow behind anonymous people, your own chat
bubbles. Beyond that there is exactly one interface accent, the daylight coral
(`ColorScheme.secondary`), used for "on" and "selected": switch tracks, the tab
indicator, progress, selected chips, the navigation indicator. Do not add a
second accent. That restraint is what makes the app feel calm and expensive, and
it is why we do **not** use a black-and-gold "luxury" template: it would erase
the one idea that is ours.

| Mode | Light | Start | End | Ink on it |
|---|---|---|---|---|
| Open | daylight | `#FFA77F` | `#EC5E8E` | `#3A0F22` |
| Incognito | dusk | `#2E2A6E` | `#6A58E0` | `#FFFFFF` |
| Hotel | lamplight | `#F4D68A` | `#C9822B` | `#3A2400` |

## Neutrals

| Role | Light | Dark |
|---|---|---|
| Ink / primary action | midnight `#17172E` | nightText `#E9EAF3` |
| Surface | porcelain `#F4F5F8` (cool, not cream) | night `#101022` |
| Raised surface | paper `#FFFFFF` | nightRaised `#1B1B34` |
| Hairline / quiet fill | mist `#E6E8EF` | nightLine `#2C2C4A` |
| Secondary text | slate `#5E6075` | nightMuted `#A3A5BD` |
| Danger | `#C9304F` | `#FF6B88` |

Never pure white or pure black text on a surface. Secondary text must keep
WCAG AA contrast (4.5:1) on its surface in both themes.

## Type

Two bundled families (SIL OFL, see `assets/fonts/OFL-*.txt`). **Never load fonts
from a CDN** (`google_fonts` and similar): that tells a third party every time
someone opens the app, and this is a privacy-first product.

- **Gloock** (serif) for display: names, screen titles, the wordmark.
- **Figtree** for everything else.

| Style | Size | Use |
|---|---|---|
| displayLarge / Medium / Small | 52 / 44 / 36 | hero moments, a profile name |
| headlineLarge / Medium / Small | 32 / 28 / 24 | screen and section titles |
| titleLarge / Medium / Small | 21 / 17 / 15 | list titles, card titles |
| bodyLarge / Medium / Small | 16.5 / 15 / 13 | text, captions |
| labelLarge / Medium / Small | 15.5 / 13.5 / 12 | buttons, chips, small labels |

Labels are sentence case. Do not use ALL-CAPS tracked labels as decoration.
Line length under 80 characters. The member's text-size setting scales
everything (0.8x to 2.4x); layouts must survive it.

## Shape and depth

Radii follow importance, so shape tells you what you are touching:
hero 28, card 20, control 14, pill 999 (`Radii`). Depth comes from **hairlines**
(`outlineVariant`), not shadows. If a shadow is unavoidable it is soft, wide and
faint. Cards are flat with a hairline; buttons are pills.

## Spacing

4-point scale in `Space` (`x1`=4 ... `x12`=48). Screen padding `Space.screen`
(20). Tight inside a component, comfortable between components (16-24),
generous between sections (32-48). When in doubt, add space. Tap targets are at
least `Space.tap` (48).

## Motion

Calm and deliberate (`Motion`): 160 / 300 / 520 ms, ease-out, **no bounce, no
overshoot, no confetti**. Entrances use `Reveal` (a fade with a short rise,
staggered 70 ms per item, at most 8 steps). Loading uses `Skeleton` (a slow
light across a placeholder in the real shape), not a spinner, wherever the
content's shape is known. **Everything that moves must stop when the member has
reduced motion on** (`MediaQuery.disableAnimations`); `Reveal`, `Skeleton` and
the empty-state emblem already do.

## Components (use these; do not hand-build)

`shared/widgets/`: `AppButton` (primary, outlined, busy), `Avatar` (mode ring,
anonymous veil), `BrandMark` / `BrandHero`, `EmptyState`, `ErrorView`,
`AsyncListView` (loading, error, empty, data and pull-to-refresh in one),
`Loader` (only when the shape is unknown), `Skeleton` / `SkeletonRow` /
`SkeletonCard`, `Reveal`, `AmbientFrame`. Chat has its own set under
`features/chat/widgets/` (bubbles, cards, sheets). Theme-level styling (buttons,
inputs, chips, sheets, dialogs) lives in `app_theme.dart`; change it there, not
per screen.

Every screen shows four states: **loading, empty, error, content**.

## Photos

Photos are the hero: large, calm, never crowded by chrome. Profile cards are
4:5, full-bleed, with a dark scrim only behind text. Photos are never fetched by
a bare URL; they go through the authenticated client (`Avatar`,
`photoBytesProvider`).

## Voice

Plain, warm, specific. Say what will happen: "Send message", not "Submit".
Errors say what went wrong and what to do, and never apologise in a person's
voice. Keep one name for one action everywhere ("Unsend" stays "Unsent").
No emoji or exclamation marks in the interface's own text (people's messages are
theirs, and emoji there are welcome). The words *like*, *match* and *Hotel mode*
are product vocabulary; changing them is a product decision for the owner.

## Accessibility

48 px touch targets, visible keyboard focus, AA contrast, `Semantics` labels on
icon-only buttons (`tooltip:` is enough), reduced motion respected, content
reachable at 2.4x text size, both themes first-class (dark is not an
afterthought).

## How to review a UI change

1. Run the component gallery: build with `--dart-define=DESIGN_GALLERY=true`
   (it is also on in debug builds) and open `/design`. It shows every shared
   component and token in the current theme. Check light **and** dark.
2. Screenshot the real screen in both themes at phone width (about 390 px) and
   at 2x text size. Compare it with this file, find at least three things to
   improve, fix them.
3. `flutter analyze` clean, tests green. A visual change that breaks a test key
   is a bug in the change, not in the test.

## Don'ts

- No hard-coded colours, font names, radii or magic spacing in screens; use the
  tokens.
- No new accent colour. If something needs emphasis, use ink weight, size or
  space before reaching for colour.
- No default Material blue, no stock look: everything inherits `AppTheme`.
- No spinner where a skeleton would keep the screen's shape.
- No CDN fonts, remote icon sets or remote images for chrome.
- No decorative ALL-CAPS labels, numbered markers on non-sequences, or
  identical-card grids chosen for convenience.
