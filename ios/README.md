# Earmark for iOS

A native SwiftUI version of Earmark, the Audiobookshelf player. It talks straight to the ABS server (default `http://100.96.209.127:13378` over Tailscale), using the same API as the web app.

What it adds over the PWA:
- **Volume:** the system volume slider in the player (`MPVolumeView`), plus an AirPlay and Bluetooth output picker.
- **Playback:** background audio, plus lock-screen and Control Center controls with skip intervals.
- **Player features:** speed per book, sleep timer (minutes or end of chapter), a chapter list and chapter-scoped scrubbing.
- **Progress:** synced to ABS every 15 seconds and on pause or background.

## Build
There's no checked-in .xcodeproj. `project.yml` is an [XcodeGen](https://github.com/yonaskolb/XcodeGen) spec:

```bash
cd ios && xcodegen generate && open Earmark.xcodeproj
```

To install on a phone straight from Xcode (like Salvo), pick the phone as the run destination and press Run. Signing uses the BitByteCo LLC paid team (`G4Z3D226FA`, set in `project.yml`), so installs last a year.

## CI and TestFlight
`.github/workflows/ios.yml` runs on changes under `ios/` only:
1. **Build and test:** builds and runs the unit tests on a simulator, with no signing.
2. **TestFlight:** on pushes to main, archives, signs and uploads to TestFlight. It's skipped until these repo secrets exist:
   - `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`: an App Store Connect team key with the Admin role (cloud signing with an API key fails with App Manager). `ASC_KEY_P8` holds the .p8 contents.
   - `APPLE_TEAM_ID`

Signing is automatic. Xcode creates the certificate and profile through the API key. The app record (bundle ID `com.bitbyteco.earmark`) has to be created once in App Store Connect by hand.

Unit tests cover `BookMath`, the global-position math across audio files and chapters, a port of `src/lib/audio.ts`.
