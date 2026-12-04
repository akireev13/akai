# Building and shipping Akai

Akai ships through TestFlight only. Xcode Cloud builds it from `main` of `akireev13/akai`; nothing is built on the Linux server.

| | |
|---|---|
| App name on devices | Akai |
| Bundle ids | `dev.kireyeu.akai` (iPhone, iPad and Mac, one multiplatform target), `dev.kireyeu.akai.watchkitapp` (Apple Watch) |
| URL scheme | `akai://` (`akai://pair?link=<pairing link>` or `akai://pair?server=<url>&code=<code>`) |
| Minimum OS | iOS 17, macOS 14, watchOS 10 |
| Server | `https://ai.kireyeu.dev` by default; another one can be typed on the sign-in screen (“Server: …”) |

## One-time setup on the Mac

You need the paid Apple Developer membership and Xcode 16 or newer.

1. **Open the project.** Xcode → Settings → Accounts: add the Apple ID of the developer team and the GitHub account `akireev13`. Then File → Clone… → `https://github.com/akireev13/akai` → open `Akai.xcodeproj`.
2. **Signing.** The project already has the team `KMW2MBWU83` as one project-wide build setting (Development Team), which both targets inherit. Signing is automatic: on the first build Xcode registers both bundle ids by itself. Nothing to do here unless Xcode asks to sign in to the team.
3. **App record.** In [App Store Connect](https://appstoreconnect.apple.com) → Apps → “+” → New App:
   - Platforms: **iOS** and **macOS**;
   - Name: `Akai` (the name has to be unique in the store; if it is taken, use `Akai Chat` — the name under the icon stays “Akai”);
   - Primary language: Russian;
   - Bundle ID: `dev.kireyeu.akai`;
   - SKU: `akai`;
   - User access: Full access.
4. **Xcode Cloud workflow.** In Xcode: Integrate → Create Workflow… → product **Akai** → Next. Xcode asks for access to the GitHub repository; grant it, which installs the Xcode Cloud app on `akireev13/akai`. Edit the default workflow:
   - Start conditions: Branch Changes, branch `main`.
   - Actions: **Archive – iOS** with deployment preparation “TestFlight (Internal Testing Only)”; add **Archive – macOS** with the same deployment preparation. The watch app is embedded in the iOS archive automatically.
   - Post-Actions: **TestFlight Internal Testing** for the iOS archive and for the macOS archive, group: create one called “Me” and add yourself.
   - Save, then Start Build.
5. **Install.** TestFlight on the iPhone and on the Mac shows Akai once the build is processed (about 10–30 minutes after the build). The watch app installs from the iPhone's Watch app → Available Apps, or by itself if automatic app install is on.

Every push to `main` builds and uploads a new TestFlight build; Xcode Cloud numbers the builds itself.

## Signing in

- On a new device the app shows “Enter a code”, “Scan QR code” (iPhone) or “Paste a link” (Mac), and “Sign in with Google” once Google sign-in is configured.
- A code for the first device comes from the server: `sudo hub add-device <name>` prints a one-time link and an eight-character code.
- Every next device: Settings → Devices → Add a device on a device that is already signed in, then scan the QR code or type the code.
- The Apple Watch gets its own key from the iPhone automatically.

## Google sign-in

The app signs in with Google through the system browser sheet (no Google SDK), with PKCE. It uses the iOS OAuth client `542683373907-7krb7tp4i74hiftf4eda5be1cjv05sc1.apps.googleusercontent.com` (build setting `AKAI_GOOGLE_CLIENT_ID` of the Akai target); the native Mac app has the same bundle id and uses the same client. The id token's audience is that client id, which the server accepts, so no web client is needed: `AKAI_GOOGLE_SERVER_CLIENT_ID` stays empty. If it is ever set, the app asks Google for a token for that audience instead. While `AKAI_GOOGLE_CLIENT_ID` is empty the Google button is hidden.

## Package versions

Swift packages are pinned in `Akai.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`. `ci_scripts/ci_post_clone.sh` lets Xcode Cloud resolve them again if the file falls behind the project.
