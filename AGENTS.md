# Instructions for AI assistants and new developers

Read, in this order, before changing anything:

1. [docs/HANDOVER.md](docs/HANDOVER.md): what the project is, how to run and check it, what is open.
2. [CLAUDE.md](CLAUDE.md): security, UI and working rules. They apply to every assistant, not only Claude.
3. [CONTEXT.md](CONTEXT.md) and [DESIGN.md](DESIGN.md): the product's words and design system.

The short version: write the failing test first; never weaken a check; never edit an existing migration;
never commit or print secrets; commit and push only when the owner asks; say plainly what was not tested.
