---
name: connectme-release
description: Use when asked to check everything, build the Android app, or install it on the phone. Runs the checks, builds the APK against the local servers, and installs it only when the phone is connected.
---

# Check, build and install

1. **Checks** (CLAUDE.md rule 13): `make check` where it works. Otherwise run each part and say plainly which could not run (for example `go test -race` needs a C compiler):
   - `cd backend && go build ./... && go vet ./... && go test ./...` (database tests need `TEST_POSTGRES_URL`, `TEST_REDIS_URL`, `TEST_MONGO_URL`; use the `connectme_test` database)
   - `cd mobile && flutter analyze && flutter test`
   - `cd realtime && npm test`, `cd ai-service && pytest`
2. **Never commit after a piped test.** Write output to a file, read the exit code, then commit.
3. **Build the APK** (debug, against the LAN servers):
   `JAVA_HOME=C:/Users/user/dev/jdk17/jdk-17.0.20.1+1 flutter build apk --debug --dart-define=API_BASE=http://192.168.0.103:8080 --dart-define=REALTIME_BASE=http://192.168.0.103:3001`
4. **Install:** `adb devices` must list the phone (`7QQ0220714001165`, Huawei) and the screen must be on and unlocked. If it is not listed, stop and say so; do not claim it was installed. After installing, confirm the package's last update time is newer than the APK build.
5. **The API and relay must be running** (API from `backend/` with `.env` sourced, relay in `realtime/`), or the phone shows connection errors.
6. **Pushing to GitHub waits for the owner's say-so.**
