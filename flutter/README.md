# Satsuma Player (Flutter preview)

One Dart/Flutter app for Android, Windows, Linux and macOS, meant to replace `desktop/` and
`mobile/` over time. Core first, filler UI for now.

- `lib/core/subsonic.dart`: Navidrome/Subsonic client (token auth; the password is never stored).
- `lib/core/player.dart`: playback on libmpv via media_kit: gapless, queue, scrobbling, Auto DJ,
  smooth fades between Auto DJ songs.
- `lib/core/hub.dart`, `lib/core/sync.dart`: Satsuma server hub: play history, shared Auto DJ
  settings, daily mixes, live device sync (same rules as the other apps).
- `lib/core/media_controls.dart`: Android notification/lock screen and background playback.
- `lib/ui/`: placeholder screens.

Builds: `.github/workflows/flutter-preview.yml` publishes the APK and Windows zip to the
`satsuma-flutter-preview` pre-release on every push touching `flutter/`.
The Android app ID is `com.finsuma.preview`, so it installs next to the current app.
