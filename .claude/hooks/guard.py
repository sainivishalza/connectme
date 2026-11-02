"""PreToolUse guard: a hard block (exit 2) for things CLAUDE.md says must never happen.

Reads the tool call as JSON on stdin. Blocks:
  - rm -rf, git push --force, git reset --hard, git clean -f, skipping git hooks
  - editing or writing secrets (.env, *.pem, *.key, firebase-key.json)
  - editing or deleting an existing migration (new migrations only)
Anything else passes. Test with: python .claude/hooks/guard.py --selftest
"""
import json
import os
import re
import sys

BASH_RULES = [
    (r"\brm\s+(-[a-zA-Z]*\s+)*-[a-zA-Z]*(rf|fr)\b|\brm\s+(-[a-zA-Z]*\s+)*-[a-zA-Z]*r[a-zA-Z]*\s+(-[a-zA-Z]*\s+)*-[a-zA-Z]*f", "rm -rf is blocked: delete specific files instead"),
    (r"\bgit\s+push\b[^|;&]*(--force\b|\s-f\b|--force-with-lease)", "force-pushing is blocked"),
    (r"\bgit\s+reset\s+--hard\b", "git reset --hard is blocked: it throws work away"),
    (r"\bgit\s+clean\b[^|;&]*\s-[a-zA-Z]*f", "git clean -f is blocked: it deletes untracked files"),
    (r"--no-verify\b|--no-gpg-sign\b", "skipping git hooks or signing is blocked (CLAUDE.md)"),
]

SECRET_PATH = re.compile(r"(^|/)(\.env(\.(?!example$)[^/]*)?|[^/]*\.pem|[^/]*\.key|firebase-key\.json)$")
MIGRATION = re.compile(r"(^|/)backend/migrations/[^/]+\.sql$")


def check(tool, inp, exists=os.path.exists):
    """Returns a reason to block, or None."""
    if tool == "Bash":
        cmd = inp.get("command", "")
        for pattern, why in BASH_RULES:
            if re.search(pattern, cmd):
                return why
        return None
    if tool in ("Edit", "Write", "NotebookEdit"):
        path = str(inp.get("file_path", inp.get("notebook_path", ""))).replace("\\", "/")
        if SECRET_PATH.search(path):
            return "secrets files are off limits (CLAUDE.md rule 7): " + os.path.basename(path)
        if MIGRATION.search(path) and exists(path):
            return "never edit an existing migration (CLAUDE.md rule 11): add a new one"
    return None


def selftest():
    cases = [
        ("Bash", {"command": "rm -rf build"}, True),
        ("Bash", {"command": "rm -fr build"}, True),
        ("Bash", {"command": "rm -r -f build"}, True),
        ("Bash", {"command": "rm build/app.apk"}, False),
        ("Bash", {"command": "git push --force origin main"}, True),
        ("Bash", {"command": "git push -f"}, True),
        ("Bash", {"command": "git push origin chat-view-once"}, False),
        ("Bash", {"command": "git reset --hard HEAD~1"}, True),
        ("Bash", {"command": "git commit --no-verify -m x"}, True),
        ("Bash", {"command": "git commit -m 'fix'"}, False),
        ("Bash", {"command": "flutter test"}, False),
        ("Write", {"file_path": "C:\\app\\.env"}, True),
        ("Edit", {"file_path": "/app/.env.example"}, False),
        ("Edit", {"file_path": "/app/certs/server.pem"}, True),
        ("Edit", {"file_path": "/app/backend/firebase-key.json"}, True),
        ("Edit", {"file_path": "/app/lib/main.dart"}, False),
    ]
    bad = 0
    for tool, inp, blocked in cases:
        got = check(tool, inp) is not None
        if got != blocked:
            bad += 1
            print("FAIL", tool, inp, "expected blocked =", blocked)
    # migrations: blocked when the file exists, allowed when it is new
    mig = {"file_path": "/app/backend/migrations/070_x.sql"}
    if check("Edit", mig, exists=lambda p: True) is None:
        bad += 1
        print("FAIL existing migration should be blocked")
    if check("Write", mig, exists=lambda p: False) is not None:
        bad += 1
        print("FAIL new migration should be allowed")
    print("guard self-test:", "ok" if bad == 0 else f"{bad} failed")
    return 1 if bad else 0


def main():
    if "--selftest" in sys.argv:
        sys.exit(selftest())
    try:
        call = json.load(sys.stdin)
    except Exception:
        sys.exit(0)  # not a tool call we understand: do not get in the way
    why = check(call.get("tool_name", ""), call.get("tool_input", {}) or {})
    if why:
        print("Blocked by .claude/hooks/guard.py: " + why, file=sys.stderr)
        sys.exit(2)
    sys.exit(0)


if __name__ == "__main__":
    main()
