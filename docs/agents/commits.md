# Commits

Conventional Commits for history that can feed release notes and scoped changelogs. Enforced by commitlint (`commitlint.config.mjs`) and the Commitlint workflow.

## Format

```
type(scope): subject

[optional body]

[optional footer]
```

Examples:

- `feat(player): add MPV reload control`
- `fix(window): restore minimized window`
- `chore(deps): bump electron`
- `feat!: drop legacy auth path` or footer `BREAKING CHANGE: …`

## Types

Use the conventional set (from `@commitlint/config-conventional`):

`feat` · `fix` · `perf` · `refactor` · `docs` · `style` · `test` · `build` · `ci` · `chore` · `revert`

Prefer `feat` / `fix` / `perf` for user-facing notes; keep chore/build/ci out of highlight sections when generating notes.

## Scopes

Scope = product area a release-note reader cares about. Scope is optional. When present, it must be
one of (see `commitlint.config.mjs`, the source of truth):

| Scope | Use for |
|-------|---------|
| `player` | Playback engine, queue, crossfade, ReplayGain, player bar, now playing |
| `library` | Albums, artists, songs, favorites, ratings, search, playlists |
| `servers` | Navidrome login and connection |
| `sync` | Device sync, continue on another device, shared settings |
| `settings` | The settings screen and stored preferences |
| `theme` | Colors, fonts, theming |
| `ui` | Layout, navigation and shared widgets with no single feature owner |
| `server` | The Satsuma server (`server/`) |
| `flutter` | App-wide Flutter changes (project setup, platform folders) |

### Meta

| Scope | Use for |
|-------|---------|
| `ci` | GitHub Actions / workflows |
| `deps` | Dependency bumps |
| `release` | Versioning, changelogs, publish / packaging config |
| `docs` | Documentation only |

Add a new scope in `commitlint.config.mjs` first, then document it here.

## Subject

- Imperative, present tense (“add”, not “added”)
- No trailing period
- Do not put agent attribution in the message (see `AGENTS.md`)

## Local check

```bash
echo "feat(player): your subject" | npx -p @commitlint/cli -p @commitlint/config-conventional commitlint
```

CI runs commitlint over each pull request (see `.github/workflows/commitlint.yml`).
