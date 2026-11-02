---
name: connectme-debug
description: Use when something in ConnectMe is broken or a test fails. Finds the root cause first, then makes the smallest fix with a test that fails before and passes after.
---

# Debug a ConnectMe bug

1. **Reproduce.** Run the failing test or request. Write down the exact error and the file and line it points at. For a UI bug, look at the real screen (web preview, `docs/DESIGN_RESOURCES.md`), not only the code.
2. **Find the root cause. Change nothing yet.** Read the code on the failing path. Say in one or two sentences what is wrong and why, not what the symptom is. If you cannot say it, you do not have it yet.
3. **Write the test that fails.** Put it where the bug lives (`backend/internal/<area>`, `mobile/test`, `realtime/test`, `ai-service/tests`). Run it and see it fail for the reason you named.
4. **Make the smallest fix** that makes it pass. No refactors, no extra features, no loosened assertions, no skipped tests (CLAUDE.md rule 12).
5. **Run the whole suite for that part** (`go test ./...`, `flutter test`, and so on), not just the new test. Read the real exit code; never judge by the tail of a piped command.
6. **Say how to verify.** One line: the command or the screen to check.
7. **Commit** with the cause in the message, one bug per commit.

Flutter hints: overflow errors at large text size (2.4x) are real bugs, not test noise. A widget test that hangs usually has real async or an animation that never stops. Chat tests use the rig in `mobile/test/chat_rig.dart`.
