# Satsuma Player app

One Dart/Flutter app for Android, Windows, Linux and macOS. It replaces the 1.2 Electron and
Android apps (on the `archive/electron-android` branch).

- `lib/core/subsonic.dart`: Navidrome/Subsonic client (token auth; the password is never stored).
- `lib/core/player.dart`: playback on libmpv via media_kit: gapless or crossfade, ReplayGain,
  queue editing, scrobbling, Auto DJ.
- `lib/core/hub.dart`, `lib/core/sync.dart`: Satsuma server hub: play history, shared Auto DJ
  settings, daily mixes, live device sync (same rules as the other apps).
- `lib/core/media_controls.dart`: Android notification/lock screen and background playback.
- `lib/ui/`: screens. `shell.dart` picks the desktop layout (sidebar, player bar, queue panel)
  or the phone layout (bottom bar, mini player) by window width; `theme.dart` holds colors and sizes.

Builds: `.github/workflows/flutter-preview.yml` publishes the APK and Windows zip to the
`satsuma-flutter-preview` pre-release on every push touching `flutter/`.
The Android app ID is `com.finsuma.preview`, so it installs next to the current app.
