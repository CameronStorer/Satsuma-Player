## General guidelines

- Never use the em dash "—". Use plain dash "-" instead.
- Before committing Dart changes, run `flutter analyze` in `flutter/` (CI runs it too).

## Satsuma Player

One Flutter app for Android, Windows, Linux and macOS, plus the Satsuma server.
The Electron (Feishin-based) and Android (Tempus-based) apps up to 1.2 live on the
`archive/electron-android` branch.

Layout:

- `flutter/`: the app. `lib/core/` is the logic with no widgets (Subsonic client, playback engine,
  hub client, device sync, app state); `lib/ui/` is the screens. Keep logic out of widgets.
- `server/`: Satsuma server (Python, `server/yt-download/server.py`). YouTube/SoundCloud downloads
  via yt-dlp, playlist ratings/pins (`/prefs`, because Navidrome cannot store them), and the hub
  (`hub.py`): devices, shared settings, play history, daily mixes.
- `docs/`: roadmap (`docs/finsuma/backlog.md`), release notes, agent docs.

Rules:

- User-facing text says "Satsuma Player" (the server is "Satsuma server"). "Finsuma" stays as the
  internal code name (app IDs `com.finsuma.*`, storage keys, the `/finsuma` server path).
  Don't rename those: installed apps and servers depend on them.
- The desktop layout (sidebar, player bar, song tables) follows the 1.2 desktop app; the phone
  layout follows the 1.2 Android app. Colors and sizes are in `flutter/lib/ui/theme.dart`.
- Playback goes through `PlayerEngine` (`lib/core/player.dart`); mpv's playlist is the source of
  truth for the queue.
- Builds: `.github/workflows/flutter-preview.yml` builds the APK and Windows zip on each push that
  touches `flutter/` and publishes them to the `satsuma-flutter-preview` pre-release.
- Testing on Linux without sound: run the app with `SATSUMA_AO=null`.

## Agent skills

### Issue tracker

Issues live as markdown under `.scratch/<feature>/`. See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: root `CONTEXT.md` + `docs/adr/`. See `docs/agents/domain.md`.

### Commits

Conventional Commits + allowed scopes: read `docs/agents/commits.md` when writing a commit message. Enforced by commitlint in CI.

## Working mode

Ponytail (lazy senior / YAGNI ladder) on coding tasks. See the `ponytail` skill.
