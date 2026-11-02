---
name: connectme-screen
description: Use when asked to redesign, polish or add a Flutter screen in ConnectMe. The review-fix-test-commit loop that keeps every screen inside DESIGN.md.
---

# Redesign or add a screen

Read `DESIGN.md` first. Tokens come from `mobile/lib/core/theme/` (Palette, ModeLight, Radii, Space, Motion); nothing hard-coded in a screen.

1. **Look at it for real.** Build the web preview and open the screen at phone size (430x900), light and dark. List what is wrong before changing anything.
2. **Build from shared widgets** in `mobile/lib/shared/widgets/` (`LightWash`, `PillTabBar`, `Reveal`, `Skeleton*`, `EmptyState`, `AppButton`, `GlassPanel`). If you hand-build the same thing twice, add a shared widget and show it in the gallery (`/design`).
3. **Every screen has four states:** loading (skeleton when the shape is known), empty (says what to do and offers the action), error (says what went wrong and offers Retry), content.
4. **Keep the keys** existing tests rely on; add keys to new tappable things.
5. **Tests** in `mobile/test/<screen>_test.dart`: content, each tap target, loading, empty, and a render at 2.4x text in both themes with `expect(t.takeException(), isNull)`.
6. **Run** `flutter analyze` then `flutter test` to a log file and read the exit code before committing.
7. **Check the real screen again**, then commit.
8. If the app lists optional features, remember each sits behind an admin switch (`docs/FEATURE_SWITCHES.md`).

Never: new CDN fonts or icons, shadows where a hairline works, bounce or confetti, motion that ignores reduced-motion.
