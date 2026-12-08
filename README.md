<p align="center">
  <img src="docs/images/satsuma-banner.png" alt="Satsuma Player: playlist-first music for Navidrome" />
</p>

<p align="center">
  <a href="https://github.com/CameronStorer/satsuma-player/releases"><b>Download</b></a> ·
  <a href="server/README.md">Satsuma server</a> ·
  <a href="docs/finsuma/backlog.md">Roadmap</a>
</p>

## Why Satsuma Player

I loved [Feishin](https://github.com/jeffvli/feishin), especially its song queuing and Auto DJ,
but I wanted a mobile version of it also. Satsuma Player is a
playlist-ephasized multi-platform music player supporting the subsonic API, server-syncing, and in-app music downloads. It has one codebase for desktop and mobile written in dart.

Previously this project was titled Finsuma and was two apps: an Electron desktop app built on Feishin and an Android
app built on [Tempus](https://github.com/eddyizm/tempus). Those live on the
[`legacy`](https://github.com/CameronStorer/satsuma-player/tree/legacy)
branch. From here on it is a single [Flutter](https://flutter.dev) app for easier readability and future developments.

<p align="center">
  <img src="docs/images/flutter-desktop.png" width="80%" alt="Satsuma Player on desktop" />
</p>

<p align="center">
  <img src="docs/images/legacy/1_home.png" width="24%" />
  <img src="docs/images/legacy/2_playlists.png" width="24%" />
  <img src="docs/images/legacy/5_player.png" width="24%" />
  <img src="docs/images/legacy/4_library.png" width="24%" />
</p>

## Features

- **Playlists first:** ratings and pins for playlists, shown first everywhere.
- **Auto DJ:** keeps the queue going with similar songs, then the same genre, then anything.
- **Gapless or crossfade**, ReplayGain, and separate streaming quality for Wi-Fi and mobile data.
- **Your devices:** the music follows you. Start playing on one device and the others pause and
  hold your place.
- **Made for you:** daily mixes and play history from the Satsuma server.

## Get it

Test builds for Android and Windows are on the
[Flutter preview](https://github.com/CameronStorer/satsuma-player/releases/tag/satsuma-flutter-preview)
release. Sign in with your Navidrome (or other Subsonic) server.

**Optional:** run the [Satsuma server](server/README.md) next to Navidrome (`docker compose up -d`)
for downloads, synced playlist ratings and pins, device sync and daily mixes. Satsuma Player finds
it at `<your server>/finsuma`, or set its address in Settings.

## Build from source

| Part | Folder | Command |
| --- | --- | --- |
| App (Flutter) | `flutter/` | `flutter run` (add `-d windows`, `-d linux` or a phone) |
| Server (Python) | `server/` | see [server/README.md](server/README.md) |

## Credits

Satsuma Player's design follows [Feishin](https://github.com/jeffvli/feishin) by jeffvli and
[Tempus](https://github.com/eddyizm/tempus) by eddyizm (originally
[Tempo](https://github.com/CappielloAntonio/tempo)), with their contributors. See [NOTICE](NOTICE).
Playback uses [media_kit](https://github.com/media-kit/media-kit) (libmpv). Downloads use
[yt-dlp](https://github.com/yt-dlp/yt-dlp) and [FFmpeg](https://ffmpeg.org/).

## License

[GPL-3.0](LICENSE).
