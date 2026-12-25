<div align="center">

# ☢️ DEPRECATED — ARCHIVED ☢️

**This project is no longer maintained and must not be used.**

WallHub for Omarchy was abandoned because of unresolved panel and wallpaper-loading issues. The repository is archived and read-only; the code remains only as a historical record.

Please use a maintained Omarchy wallpaper plugin or another wallpaper engine instead.

</div>

# WallHub for Omarchy

WallHub is a wallpaper engine for [Omarchy](https://omarchy.org) with rotating local images and videos, playlists, favorites, schedules, per-monitor pins, theme-color matching, GitHub and online sources, and a full settings panel.

Plugin id `io.github.pansiluchethiya.wallhub` · version `1.0.0` · GPL-3.0-only.

## Features

- **Mixed rotation** — local images and videos, shuffle without repeats or sequential order, timed intervals, per-playlist intervals and modes.
- **Per-monitor pins** — pin a different wallpaper (and fit mode: crop/fit/stretch) to each output; pins survive rotation and are shown in Monitors.
- **Playlists, favorites and schedules** — build playlists from the gallery, activate one, schedule wallpapers or `__next__` with a playlist, and remove entries with a two-click confirm.
- **Online sources** — Wallhaven, MoeWalls, GitHub repositories, Unsplash, Pexels, Pixabay and custom JSON endpoints. Results are cached persistently (`results_cache_dir`, LRU size/TTL) and restored when you reopen a source. Providers are disabled until their API key or repository is configured.
- **Theme-color matching** — optionally sort local and online results by the colors of the active Omarchy theme (ImageMagick, with an ffmpeg fallback for video).
- **Scenes** — local Wallpaper Engine projects (`project.json`) and web backgrounds rendered by `linux-wallpaperengine`, with property overrides. No Steam integration or login.
- **Library aggregation** — current theme, all Omarchy theme folders, `online/`, bundled starters, and every `libraryDirs` entry, recursively, with lazy thumbnails, pagination and a file watcher plus Refresh.
- **Full settings panel** — two-pane categories with search, live status, effective values, resets per section or globally, JSON import/export, named profiles (save/apply/duplicate/rename/delete), masked API keys with reveal, hotkey editing, worker pool/cache settings, diagnostics and collection export.
- **Bar widget** — right-click menu for open gallery, settings, next/previous, pause/resume and the settings file.
- **CLI and doctor** — everything the panel does is available from `wallpaper-engine.sh`; `doctor` checks dependencies, config, library, scenes and the running service.

## Install

```sh
# from a clone or release tarball
omarchy plugin add /path/to/wallhub --enable
```

The plugin installs to `~/.config/omarchy/plugins/io.github.pansiluchethiya.wallhub`. Open it with the Super+Shift+W binding (or `omarchy-shell shell summon io.github.pansiluchethiya.wallhub "{}"`).

Local install alongside upstream WallHub: add this plugin, then edit `~/.config/hypr/bindings.lua`:

- replace the `SUPER + SHIFT + W` Wallarchy binding with `omarchy-shell shell toggle io.github.pansiluchethiya.wallhub "{}"`,
- point `SUPER + ALT + W` at this plugin's picker/summon command if you want it,
- add `SUPER + ALT + N` for next wallpaper (or use Settings → Advanced → Hotkeys).

The panel always opens on the Library. Use the bar widget or Settings to reach online sources and configuration.

## Configuration

Config: `~/.config/omarchy/wallhub.json` (mode `0600`). State: `~/.local/state/omarchy/wallhub`; cache: `~/.cache/omarchy/wallhub`. On first run, an existing `~/.config/omarchy/wallpaper-engine.json` is migrated once; the old file is left untouched. The Settings panel has **Open config** for direct editing.

Key options:

- `intervalMinutes`, `mode` (`shuffle`/`sequential`), `transitionMs`, `imageFit`, `enabled`
- `includeImages`, `includeVideos`, `maxVideoBytes`, `libraryDirs`, `hoverPreviews`, `preferThemeColors`
- `pauseOnBattery`, `pauseWhenIdle`, `idlePauseSeconds`, `muteVideos`, `pauseOnFullscreen`, `fullscreenIgnore`
- `onlineWorkers` (1–32), `onlineCacheMaxBytes`, `onlineCacheTtlSeconds`, `wallhaven` (categories/purity/sorting/atleast/ratios/apiKey), `github` (token/repos), `unsplash`/`pexels`/`pixabay` (`apiKey`), `endpoints` URL overrides, `customEndpoints` (`{name,url}` plus optional field/query options)
- `hotkeys.open` / `hotkeys.next` (e.g. `SUPER + SHIFT + W`, `SUPER + ALT + N`)
- `schedules`: `{time, pick, playlist?}`; `pick: "__next__"` requires a playlist and advances that playlist when it fires
- `playlists`: named lists with `intervalMinutes`, `mode`, `items`
- `monitors`: per-output `{file, fit}`

`config-set` validates every key and writes atomically; invalid values (including relative or missing library directories, malformed JSON arrays and out-of-range numbers) are rejected.

## CLI

```sh
wallpaper-engine.sh status
wallpaper-engine.sh next
wallpaper-engine.sh set <path>
wallpaper-engine.sh grid-local 150            # local/playlist/favorites JSON
wallpaper-engine.sh grid-search wallhaven "mountains"
wallpaper-engine.sh results-cache wallhaven   # cached page-1 envelope or null
wallpaper-engine.sh playlist-create Work
wallpaper-engine.sh playlist-add Work <file>...
wallpaper-engine.sh schedule-add 06:30 __next__ Work
wallpaper-engine.sh schedule-add 12:00 /path/to/wall.jpg
wallpaper-engine.sh profiles-list
wallpaper-engine.sh profile-save WorkProfile
wallpaper-engine.sh profile-load WorkProfile
wallpaper-engine.sh profile-duplicate WorkProfile Copy
wallpaper-engine.sh export md > collection.md
wallpaper-engine.sh config-export ~/wallhub-backup.json
wallpaper-engine.sh config-import ~/wallhub-backup.json
wallpaper-engine.sh config-reset rotation
wallpaper-engine.sh theme-colors
wallpaper-engine.sh doctor --json
wallpaper-engine.sh online-status
wallpaper-engine.sh online-clear --all
wallpaper-engine.sh hotkey-set open "SUPER + SHIFT + W"
```

`grid-local` accepts a limit and optionally `__favorites__`, a playlist name or `__all__`. It prints a raw JSON array and reports truncation on stderr as `TRUNCATED total=<n> shown=<m>`. `grid-search` prints `{items,total,page,pageSize,hasMore}`.

## Testing and development

```sh
bash tests/run.sh        # 200+ isolated CLI/function tests
qmllint Panel.qml Service.qml BarWidget.qml
omarchy plugin validate .
```

The test suite uses temporary `$HOME` directories and covers config validation, migration, profiles, export/import, schedules, theme colors, the results cache, scene parsing, hotkey rewriting and the absence of Steam/Workshop providers.

## Documentation

- `docs/CONFIG.md` — full key reference
- `docs/SOURCES.md` — provider and endpoint behavior
- `docs/TROUBLESHOOTING.md` — common failures and diagnostics

## License

GPL-3.0-only. Kode Mono is licensed under the SIL Open Font License 1.1; icons are Lucide-shaped paths. See `LICENSE` and `icons/THIRD_PARTY_NOTICES.md`.