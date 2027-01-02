# Earmark for iOS

A native SwiftUI version of Earmark, the Audiobookshelf player. It talks straight to the ABS server (default `http://100.96.209.127:13378` over Tailscale), using the same API as the web app.

What it adds over the PWA:
- **Volume:** the system volume slider in the player (`MPVolumeView`), plus an AirPlay and Bluetooth output picker.
- **Playback:** background audio, plus lock-screen and Control Center controls with skip intervals.
- **Player features:** speed per book, sleep timer (minutes or end of chapter), a chapter list (on the book page and in the player), a slider for the current chapter and a whole-book bar with chapter marks.
- **iPhone Duo:** unfolded, the player covers the screen, and the chapter list stays next to the player (under it when held upright) and next to the book's details when held sideways. `WideLayout.swift` decides from the size of the window, and keeps the gap between the player and its chapters on the crease.
- **Haptics:** on player controls, chapter jumps and chapter marks while scrubbing (`Haptics.swift`). Only for touches in the app, never for lock-screen controls.
- **Progress:** synced to ABS every 15 seconds and on pause or background.
- **Interruptions:** when a notification, a call or a network drop breaks the stream, `Player` loads the file again at the position it remembers. Only a seek by the user moves the position back.

## Build
There's no checked-in .xcodeproj. `project.yml` is an [XcodeGen](https://github.com/yonaskolb/XcodeGen) spec:

```bash
cd ios && xcodegen generate && open Earmark.xcodeproj
```

## CI and TestFlight
`.github/workflows/ios.yml` runs on changes under `ios/` only:
1. **Build and test:** builds and runs the unit tests on a simulator, with no signing.
2. **TestFlight:** on pushes to main, archives, signs and uploads to TestFlight. It's skipped until these repo secrets exist:
   - `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`: an App Store Connect team key with the App Manager role. `ASC_KEY_P8` holds the .p8 contents.
   - `APPLE_TEAM_ID`

Signing is automatic. Xcode creates the certificate and profile through the API key. The app record (bundle ID `com.bitbyteco.earmark`) has to be created once in App Store Connect by hand.

Unit tests cover `WideLayout` (which layout fits which screen) and `BookMath`, the global-position math across audio files and chapters, a port of `src/lib/audio.ts`. `PlayerTests` runs `Player` against a stubbed ABS API (resume, open at a chapter, switch books). `PlaybackRecoveryTests` runs it on a fake `AudioEngine` (the protocol around `AVPlayer`) to break streams, interrupt playback and change files.
