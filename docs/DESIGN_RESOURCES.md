# Design resources reviewed

Reviewed on 2 November 2026 by reading each repository's page and file tree (not
by installing). The question for each: does it make ConnectMe better looking,
at an acceptable risk? Third-party skills are instructions an AI follows with
the developer's permissions, and Flutter packages become code inside the app, so
each had to earn its place.

| Repository | What it is | Verdict |
|---|---|---|
| `wilwaldon/Claude-Code-Frontend-Design-Toolkit` | A curated list of links. No code of its own. | **Read, do not install.** Many of the tools it lists install with unpinned `npx ...@latest`. Use it as a reading list. |
| `dickwu/apple-design-skill` | Reviews UI against Apple's HIG. 124 copied Apple pages and an executable script. | **Skip.** No licence file, so it cannot be vendored, and it measures against Apple's look; the app is deliberately platform-neutral. |
| `joeseesun/qiaomu-design` | A design advisor plus 58 design systems distilled from real sites (MIT). | **Skip.** The anti-generic principles overlap with Anthropic's `frontend-design` skill (already in use). The 58 systems are other companies' looks; copying them risks resembling their brands. |
| `Ilm-Alan/frontend-design` | One text skill with 8 "aesthetic anchors" (MIT). | **Skip.** None of the eight is ours (Swiss, Industrial, Brutalist, Aurora, Chaotic, Retro-Futuristic, Organic, Lo-Fi), and there is no luxury anchor. It would pull against `DESIGN.md`. |
| `Manavarya09/design-extract` | Scrapes any website's design with a headless browser and can clone it. | **Do not use.** Its purpose is copying other brands' design systems (trade-dress and terms-of-service risk), it downloads a browser, runs an MCP server, and can send data to third-party models. We need our own identity, not someone else's tokens. |
| `mistyhx/frontend-design-audit` | A usability-heuristics audit plugin (MIT). Text only, no scripts. | **Optional, not installed.** Safe to read, but its `:quick` command edits code without discussion, and it audits HTML. Our own gallery plus browser review already does this job. If wanted, install it yourself with `/plugin marketplace add mistyhx/frontend-design-audit` and use `:evaluate` (report only). |
| `sdegenaar/liquid_glass_widgets` | iOS-26-style glass widgets for Flutter (MIT). | **Not adopted.** One maintainer, experimental adaptive quality on Android, the best mode falls back on web, and its own notes say it may not render in scrolling lists. A small frosted panel built on Flutter's own `BackdropFilter` gives the look we need (`shared/widgets/glass.dart`). |
| `bharat-1809/glass_kit` | A single `GlassContainer` widget (MIT). | **Not adopted.** It is a wrapper around the same `BackdropFilter`; a package for ~30 lines. |

## What was done instead

- The frosted tab bar uses `GlassPanel` (`shared/widgets/glass.dart`), solid when
  the phone's high-contrast setting is on.
- The profile header carries a wash of the member's visibility light.
- Principles from the anti-generic skills (one accent, real hierarchy, restraint,
  states for everything, motion that respects reduced motion) are written into
  `DESIGN.md` and checked in the component gallery.

## If you want more

Anthropic's own `frontend-design` skill is already available in your plugin
catalog, and the Figma plugin lets Claude read real designs. A Figma file or a
few screenshots of apps whose feel you want are worth more than any skill.

## Claude Code skills and tooling for Flutter (second batch)

| Repository | What it is | Verdict |
|---|---|---|
| `anthropics/claude-plugins-official` | Anthropic's own plugin directory (Apache-2.0, widely used). | **Already covered.** The `frontend-design` plugin comes from here and is in your catalog and in use. Install anything else through the catalog, and only check the plugin's own source and pin. |
| `hesreallyhim/awesome-claude-code` | A curated list, unaffiliated with Anthropic, promotional tone. | **Read only.** Nothing to install. |
| `Arcturus91/claude-flutter-skill` | A Flutter skill built on Cubit/BLoC and `flow_builder`. 1 star, 1 commit. | **Do not install.** It would steer Claude toward BLoC and flow_builder; the app uses Riverpod 3 and go_router, so it would mix two architectures. |
| `dariomatias-dev/agent-skills` | 22 Flutter skills: Riverpod, go_router, MVVM (MIT). 1 star, has git hooks and scripts. | **Reference only, not installed.** The stack matches, but it pushes a restructure into MVVM and typed routes that need code generation, which the app does not use. Read `flutter-state-riverpod` and `flutter-navigation` on GitHub if curious. |
| `z-chu/flutter-autonomous-skill` | Lets Claude drive a device and take screenshots. macOS and Linux only, installs with `curl \| bash`, writes an auto-approve allowlist and hooks. | **Do not install.** The problem it solves ("Claude cannot see its UI") is already solved here: the web build plus browser screenshots, and `adb` screenshots of a real phone when asked. It also loosens safeguards. |
| `dhruvanbhalara/flutter_agent_lens` | An MCP server that inspects a running Flutter app: widget tree, logs, network bodies, memory, evaluates Dart code. | **Not now.** It would expose private chat content, headers and cookies to the AI. If ever used for performance work: debug build, test accounts only, body capture off. |
| `boostvolt/claude-code-lsps` | Dart language-server plugin that auto-installs on first use. | **Skip.** `flutter analyze` already gives the same checks, and the plugin runs auto-install steps and a hook. |
| `multica-ai/andrej-karpathy-skills` | Four coding-care rules (think first, keep it simple, change only what is needed, verify). | **Already present** in this environment as the `karpathy-guidelines` skill. The project's own `CLAUDE.md` rules take precedence. Not added to `CLAUDE.md`: its "ask before implementing" bias would slow routine work, and the page's source owner differs from its install commands. |

Net result of both batches: nothing needed installing. The useful ideas are
already in the project, and the tooling that would help most (screenshots of
the real UI) is done with what is already there.
