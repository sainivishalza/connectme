#!/bin/sh
# Tries the pre-push guard against a throwaway local remote. Run: sh .githooks/pre-push.test.sh
set -e
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git init -q --bare "$tmp/remote.git"
git init -q "$tmp/work" && cd "$tmp/work"
git config user.email t@example.com && git config user.name t
mkdir -p .git/hooks && cp "$here/pre-push" .git/hooks/pre-push && chmod +x .git/hooks/pre-push
git checkout -q -b main
echo 1 >f && git add f && git commit -q -m one
git remote add origin "$tmp/remote.git"
fail=0
expect_ok()   { if "$@" >/dev/null 2>&1; then echo "ok:   $*"; else echo "FAIL: should have been allowed: $*"; fail=1; fi; }
expect_deny() { if "$@" >/dev/null 2>&1; then echo "FAIL: should have been refused: $*"; fail=1; else echo "ok:   refused: $*"; fi; }
expect_ok   git push origin main
echo 2 >f && git commit -q -am two
expect_ok   git push origin main
git reset -q --hard HEAD~1 && echo x >f && git commit -q -am rewritten
expect_deny git push --force origin main
expect_deny git push origin :main
expect_ok   git push origin main:other
expect_ok   git push --force origin main:other
exit $fail
