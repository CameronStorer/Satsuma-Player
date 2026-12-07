# Contributing to Satsuma Player

Thanks for your interest. Bug reports and ideas are welcome as
[issues](https://github.com/CameronStorer/satsuma-player/issues). For a bigger change, open an
issue first so we can agree on it before you build it.

## Where things live

| Part | Folder | Notes |
| --- | --- | --- |
| App (Flutter: Android, Windows, Linux, macOS) | `flutter/` | `flutter run`; logic in `lib/core/`, screens in `lib/ui/` |
| Satsuma server (Python) | `server/` | see [server/README.md](../server/README.md) |
| Docs, roadmap, release notes | `docs/` | |

Before a pull request, run `flutter analyze` in `flutter/`.

## Pull requests

- Commits follow [Conventional Commits](../docs/agents/commits.md); CI checks them.
- Describe the change in your own words, with screenshots for UI changes.
- "Finsuma" is the internal code name (app IDs, storage keys, the `/finsuma` server path).
  Don't rename those: installed apps and servers depend on them.
