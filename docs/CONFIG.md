# Configuration reference

WallHub stores its configuration in `~/.config/omarchy/wallhub.json` with mode `0600`. The Settings panel writes through `wallpaper-engine.sh`, which validates each key and replaces the file atomically. Invalid values are rejected rather than silently coerced.

An existing `~/.config/omarchy/wallpaper-engine.json` is migrated once on first run. Steam/Workshop fields are dropped; the legacy file is left untouched. Missing keys are backfilled from `config.example.json` without overwriting values you already set.

## Rotation and playback

| Key | Type | Default | Notes |
| --- | --- | --- | --- |
| `enabled` | bool | `true` | Master switch for rotation. |
| `intervalMinutes` | int | `10` | Global interval, 1–1440 minutes. |
| `mode` | string | `shuffle` | `shuffle` avoids repeats; `sequential` walks the library. |
| `transitionMs` | int | `420` | Cross-fade, 0–4000 ms. |
| `includeImages` | bool | `true` | Include images in playlists/library. |
| `includeVideos` | bool | `true` | Include videos in playlists/library. |
| `maxVideoBytes` | int | `524288000` | Skip larger videos; `0` means no limit (CLI floor is 1 MiB). |
| `hoverPreviews` | bool | `true` | Play a short preview when the cursor rests on an animated item. |
| `preferThemeColors` | bool | `false` | Sort rotation/online results by theme color distance. |

## Monitors and playback

| Key | Type | Default | Notes |
| --- | --- | --- | --- |
| `monitors` | object | `{}` | Per-output pins: `{ "DP-1": { "file": "/abs/path", "fit": "crop" } }`. |
| `imageFit` | string | `crop` | Default fit for unpinned outputs: `crop`, `fit`, `stretch`. |
| `pauseOnBattery` | bool | `false` | Pause video on battery. |
| `pauseWhenIdle` | bool | `true` | Pause video after idle time. |
| `idlePauseSeconds` | int | `120` | Idle threshold, 10–3600 seconds. |
| `muteVideos` | bool | `true` | Mute video audio. |
| `pauseOnFullscreen` | bool | `true` | Pause while an app is fullscreen. |
| `fullscreenIgnore` | string[] | `[]` | Window class substrings that should not trigger fullscreen pause. |
| `sceneFps` | int | `30` | Scene/web render FPS, 5–240. |
| `lweBinary` | string | `""` | Optional path to `linux-wallpaperengine`; empty uses the default. |
| `lweAssetsDir` | string | `""` | Optional assets directory for scenes. |

## Library folders

`libraryDirs` is an array of existing absolute directories. CLI writes validate every entry and reject relative paths, symlinks, missing directories or `..` segments. The built-in library always includes:

- `~/.local/state/omarchy/current/theme/backgrounds`
- `~/.config/omarchy/backgrounds/<current theme>`
- `~/.config/omarchy/backgrounds` (other themes)
- `~/.cache/omarchy/wallhub/online`
- the plugin's bundled `starters/` folder

Library scanning is recursive to a bounded depth. The panel refreshes on open, watches the config and current theme folders, and has an explicit Refresh/Load more action.

## Online sources

### Wallhaven

`wallhaven` object:

- `categories`: three-character string such as `111` (general/anime/people); Wallhaven requires at least one.
- `purity`: `100` (SFW), `110` (SFW + sketchy), `111` (all).
- `sorting`: `random`, `toplist`, `date_added`, `relevance`, `views`, `favorites`.
- `atleast`: minimum resolution such as `1920x1080`, `2560x1440`, `3840x2160`, or empty for any.
- `ratios`: Wallhaven ratio filter, default `16x9`.
- `apiKey`: optional Wallhaven account key for higher limits.

### GitHub

`github` object:

- `token`: optional GitHub token for private repos/rate limits.
- `repos`: array of `{ "repo": "owner/name", "branch": "main", "path": "/" }`. `branch` and `path` default to `main`/`/`. Paths are repository-relative and validated.

### Unsplash / Pexels / Pixabay

Each has `apiKey`. Providers are disabled in the panel until a key is set. Endpoint URL overrides live under `endpoints` (`unsplash`, `pexels`, `pixabay`, `wallhaven`, `moewalls`, `githubApi`, `githubRaw`).

### MoeWalls

No key required. `endpoints.moewalls` can override the API base URL.

### Custom endpoints

`customEndpoints` is an array of up to 20 objects:

```json
{
  "name": "My API",
  "url": "https://api.example.com/search",
  "itemsPath": ".items",
  "idField": "id",
  "titleField": "title",
  "imageField": "url",
  "thumbField": "thumb",
  "pageUrlField": "page_url",
  "queryParam": "q",
  "pageParam": "page",
  "apiKey": "",
  "apiKeyHeader": "Authorization",
  "apiKeyPrefix": "Bearer "
}
```

`itemsPath` is a dot path into the JSON response. Search requests append the query and page parameters; responses are normalized to the same item shape as built-in providers. Custom endpoints are listed as chips and shown by their configured name.

## Cache and workers

- `onlineWorkers`: 1–32 concurrent downloads per search (default 12).
- `onlineCacheMaxBytes`: maximum total cached result bytes, >= 1 MiB (default 536870912).
- `onlineCacheTtlSeconds`: cache lifetime, 60–31536000 seconds (default 86400).
- Cached page-1 envelopes are restored when you open a configured source; the panel shows when results came from cache. `online-clear --all` deletes the cache; plain `online-clear` prunes only when over budget.

## Schedules and playlists

`schedules` is an array of `{ "time": "HH:MM", "pick": "<absolute path or __next__>", "playlist": "<name>?" }`.

- `__next__` requires a playlist; when the schedule fires it advances that playlist (or the active playlist if no playlist is named? see below).
- A named playlist schedule switches the active playlist to that playlist when it fires.
- Direct picks must be existing wallpapers allowed by the engine (library, online cache/starters as applicable).

Playlists live in `playlists[]`:

```json
{ "name": "Work", "intervalMinutes": 30, "mode": "sequential", "items": ["/abs/one.jpg"] }
```

Commands: `playlist-create`, `playlist-add`, `playlist-remove`, `playlist-activate`, `playlist-interval`, `playlist-mode`, `schedule-add`, `schedule-remove`.

## Profiles

Profiles are full-config snapshots stored in `~/.config/omarchy/wallhub-profiles/<slug>.json`, mode `0600`, with meta keys `__profileName` and `__savedAt`.

- **Default** is built from `config.example.json`; it cannot be saved, renamed or deleted.
- Named profiles can be saved, applied, duplicated, renamed and deleted from Settings → Advanced & backup.
- Applying a profile replaces the active config and clears transient queue/video/poster state.

## Hotkeys

`hotkeys.open` and `hotkeys.next` are written into the config and used by `hotkey-set` to rewrite `~/.config/hypr/bindings.lua`. If no binding for this plugin exists, `hotkey_set open` appends a panel toggle binding. The panel's own command is `omarchy-shell shell toggle io.github.pansiluchethiya.wallhub "{}"`.

Example combos: `SUPER + SHIFT + W`, `SUPER + ALT + N`. Invalid combos are rejected.

## Backup and reset

- `config-export <path>` writes the current config as pretty JSON.
- `config-import <path>` validates a JSON object, fills missing keys from defaults, replaces the active config and clears transient state.
- `config-reset <section|all>` restores defaults for a section (`library`, `rotation`, `monitors`, `playback`, `online`, `schedules`, `scenes`, `advanced`) or everything.
- Collection export (`export md|json [path]`) lists library files with kind, favorite flag and source attribution.

## Security notes

- Config, profile and cache files are created with `0600` where they can contain tokens.
- API keys are masked in the panel; reveal is per-key and local.
- Paths used for wallpapers/scenes are validated and confined to allowed roots (library folders, online cache, plugin starters, Omarchy system folders).
- Custom endpoints must use `https://` and have safe field/query names.