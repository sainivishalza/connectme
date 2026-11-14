# ConnectMe on iPhone

The iPhone app is the same Flutter app as the Android one: one code base, one set
of tests. What differs is how it is built and shipped.

## Where things stand

| Item | State |
|---|---|
| Shared code (every screen, chat encryption, Thai/Hindi/Spanish/English) | Done, runs on iPhone |
| iPhone project (`mobile/ios`), bundle id `com.connectme.connectme`, icons | Done |
| Permission texts (camera, microphone, location, photos, Face ID, local network) | Done and tested (`mobile/test/ios_config_test.dart`) |
| Minimum iPhone software | iOS 15 (what the Firebase plugin needs), tested |
| Test builds may talk to a server on the Wi-Fi | Done: plain http is allowed on the local network only, never anywhere else |
| A cloud build that proves the project compiles | Written (`docs/ios-build.workflow.yml`); add it to GitHub once (step 1 below), then run it by hand |
| Push notifications on iPhone | Needs an Apple account, see below |
| Signing, TestFlight, App Store | Needs an Apple account |
| Building on a real iPhone | Nothing was run on an iPhone yet |

Nothing here has been built on a Mac or run on an iPhone. The cloud build is the
first real check; run it before anything else.

## What you need

1. **An Apple Developer Program account** ($99 a year, apple.com/developer). It is
   needed to run the app on an iPhone for more than 7 days, for TestFlight, for push
   notifications and for the App Store.
2. **A Mac**, or a cloud service that provides one. Apple only allows iPhone apps to
   be built on macOS. Options: rent a cloud Mac, or use a build service such as
   Codemagic, or GitHub's macOS machines (the `ios-build` workflow uses these).

## Steps, in order

1. Add the cloud build once. On github.com open the repository, **Add file > Create
   new file**, name it `.github/workflows/ios-build.yml`, paste in the contents of
   `docs/ios-build.workflow.yml`, and commit. (The push key cannot create workflow
   files on purpose, see docs/SECURITY_AUDIT.md.) Then run **Actions > ios-build >
   Run workflow**. It builds the iPhone app without signing and needs no account.
   If it fails, fix that first.
2. Create the Apple Developer account. In **Certificates, Identifiers & Profiles**,
   create an App ID with the id `com.connectme.connectme`.
3. **Push notifications.** In Firebase, add an iOS app with that id and download
   `GoogleService-Info.plist` (it goes into `mobile/ios/Runner/` when building; do
   not commit it). Create an APNs key in the Apple account and upload it to Firebase
   (Project settings > Cloud Messaging). In Xcode, Runner > Signing & Capabilities,
   add **Push Notifications** and **Background Modes > Remote notifications**. That
   adds `Runner.entitlements` and the background mode together; the test
   `ios_config_test.dart` fails if only one of them is added. Until this is done the
   app runs on iPhone with no push channel (it does not crash).
4. **Signing.** In Xcode, set the Team on the Runner target. For releases, use
   TestFlight (App Store Connect > Apps > New App > TestFlight).
5. **Check on a real iPhone**, light and dark: sign in, photos, camera, microphone and
   voice notes, location, Face ID unlock, a call, push, the connectme:// links.

## Decisions that are yours, before the App Store

- **Payments.** Apple requires its own in-app purchase for digital things bought in
  the app (coins, gifts, subscriptions). Today these are paid through Stripe, and
  Apple would reject that. Options: use Apple's in-app purchase on iPhone (Apple
  keeps 15-30%), or take payment outside the app (rules differ by country, and the
  app cannot link to it in most cases). Nothing was changed; this touches billing.
- **Live streams and audio rooms** are switched off for launch (decision 268).
- **Age rating**: 17+ (dating, user-generated content).
- **Privacy labels** in App Store Connect must match the privacy policy; the policy
  texts are still drafts.
- **Review notes** for Apple should point out what a dating app must have, all of
  which exist: report and block on every profile and chat, staff review of reports,
  and account deletion inside the app.
- **Sign in with Apple** is only required if the app offers other social sign-ins.
  It does not (email and password only).

## Preview without any of this

The web version of the app opens in Safari on an iPhone. It is only a preview: no
push, and fewer device features. See CLAUDE.md for the web build command.
