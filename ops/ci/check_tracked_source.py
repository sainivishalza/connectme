#!/usr/bin/env python3
"""Fail when source the app depends on is not in git.

A broad .gitignore rule (`data/`) once kept a whole folder of Flutter source
(`mobile/lib/features/chat/data`) out of git for weeks. Everything worked on the
machine that had the files, and a fresh clone could not build. This check runs
in CI and can be run locally (`python3 ops/ci/check_tracked_source.py`):

1. each source folder has tracked files in it;
2. no source file on disk is ignored by .gitignore, except the exact paths in
   ops/ci/tracked_source_allowlist.txt (no patterns; the code owner reviews it);
3. no secret-looking file (an .env, a key, a service-account or Firebase file, a
   keystore) is tracked;
4. every Dart import, export and part in mobile/lib and mobile/test points at a
   file that git tracks.

It reads git's index, so it fails on a clone only when the files really are not
committed, not merely when they are missing from one machine.
"""
import os
import posixpath
import re
import subprocess
import sys


def git(*args):
    out = subprocess.run(["git", *args], capture_output=True, text=True, check=True).stdout
    return [line.rstrip("\r") for line in out.splitlines() if line.strip()]


tracked = set(git("ls-files"))
errors = []

# 1. The folders that make the product must not be empty in git.
REQUIRED = ["mobile/lib", "mobile/test", "backend/internal", "backend/cmd", "backend/pkg", "backend/migrations", "realtime/src", "ai-service", "docs"]
for folder in REQUIRED:
    if not any(f.startswith(folder + "/") for f in tracked):
        errors.append(f"no tracked files under {folder}/")

# 2. Source on disk that git is ignoring. The only exceptions are the exact
# paths in ops/ci/tracked_source_allowlist.txt (reviewed by the code owner).
SOURCE = re.compile(r"\.(dart|go|js|py|sql|kt|java|swift)$")
SKIP_DIRS = ("node_modules/", ".venv/", "__pycache__/", ".dart_tool/", "/build/", ".pytest_cache/")


def load_allowlist():
    exact, dirs = set(), []
    with open("ops/ci/tracked_source_allowlist.txt", encoding="utf-8") as fh:
        for raw in fh:
            entry = raw.split("#", 1)[0].strip()
            if not entry:
                continue
            if any(ch in entry for ch in "*?[]"):
                errors.append(f"tracked_source_allowlist.txt: patterns are not allowed, only exact paths: {entry}")
            elif entry.endswith("/"):
                dirs.append(entry)
            else:
                exact.add(entry)
    return exact, dirs


allow_exact, allow_dirs = load_allowlist()
for f in git("ls-files", "--others", "--ignored", "--exclude-standard"):
    if not SOURCE.search(f) or any(sd in f for sd in SKIP_DIRS) or f.startswith("build/"):
        continue
    if f in allow_exact or any(f.startswith(d) for d in allow_dirs):
        continue
    errors.append(f"source file is ignored by .gitignore and so not in git: {f}")

# 3. Nothing secret-looking is tracked. This is a deny list of file names, so
# it can be a pattern: a real credential file in git is never right, and the
# only template allowed is .env.example. (google-services.ci.json is a
# placeholder with no key and is not matched.)
SECRET_NAMES = [
    r"(^|/)\.env$",
    r"(^|/)\.env\.(?!example$)[^/]+$",
    r"(^|/)firebase-key[^/]*\.json$",
    r"(^|/)serviceAccount[^/]*\.json$",
    r"(^|/)google-services\.json$",
    r"(^|/)GoogleService-Info\.plist$",
    r"(^|/)key\.properties$",
    r"\.(pem|key|p12|pfx|jks|keystore)$",
]
for path in sorted(tracked):
    if any(re.search(pat, path) for pat in SECRET_NAMES):
        errors.append(f"a secret-looking file is tracked by git: {path}")

# 4. Dart imports that point at nothing git knows about.
DIRECTIVE = re.compile(r"""^\s*(?:import|export|part)\s+['"]([^'"]+)['"]""", re.MULTILINE)


def resolve(importing, target):
    if target.startswith("dart:"):
        return None
    if target.startswith("package:connectme/"):
        return "mobile/lib/" + target[len("package:connectme/"):]
    if target.startswith("package:"):
        return None
    return posixpath.normpath(posixpath.join(posixpath.dirname(importing), target))


for path in sorted(tracked):
    if not path.endswith(".dart") or not path.startswith(("mobile/lib/", "mobile/test/", "mobile/tool/")):
        continue
    try:
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
    except OSError:
        continue
    for target in DIRECTIVE.findall(text):
        want = resolve(path, target)
        if want and want not in tracked:
            errors.append(f"{path} imports {target}, which git does not track ({want})")

if errors:
    print("tracked-source check FAILED:", file=sys.stderr)
    for e in errors[:60]:
        print("  - " + e, file=sys.stderr)
    if len(errors) > 60:
        print(f"  ... and {len(errors) - 60} more", file=sys.stderr)
    sys.exit(1)
print(f"tracked-source check passed ({len(tracked)} tracked files)")
