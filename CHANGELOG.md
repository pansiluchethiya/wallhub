# Changelog

## 1.0.0 — 2026-12-25

First standalone WallHub release for Omarchy.

### Added

- Standalone GPL-3.0 plugin `io.github.pansiluchethiya.wallhub`, display name “WallHub for Omarchy”, author Pansilu Chethiya.
- English UI through Omarchy's `Commons.Translations` with a single `i18n/en.json` catalog; locale-aware numbers via `Commons.I18n`.
- Full two-pane Settings page: Library & folders, Rotation, Monitors, Playback & power, Online sources, Schedules, Scenes, Advanced & backup, Diagnostics, About; search, live status, effective-value hints, per-section/global resets, config import/export, collection export, masked keys with reveal.
- Named config profiles (Default plus save/apply/duplicate/rename/delete), stored under `~/.config/omarchy/wallhub-profiles` with `0600` files.
- Persistent online results cache with configurable worker pool (1–32), TTL (60–31536000 s) and total size limit; cached results restored on open.
- GitHub repo sources, custom JSON endpoints, Wallhaven configuration (categories/purity/sorting/resolution), and Unsplash/Pexels/Pixabay API-key-gated providers.
- Theme-color matching with ImageMagick and an ffmpeg fallback, used for rotation ordering and local/online sorting when enabled.
- Library aggregation of the current theme, all Omarchy themes, `online/`, bundled starters and custom `libraryDirs`, with fresh scans, file watcher, Refresh, pagination and lazy thumbnails.
- Per-playlist schedules, including `__next__` and playlist activation on fire.
- Hotkey management for panel toggle and next-wallpaper bindings, including appending a missing toggle binding.
- Starter wallpapers bundled in `starters/`.
- Documentation: `docs/CONFIG.md`, `docs/SOURCES.md`, `docs/TROUBLESHOOTING.md`; updated `README.md`, `PRODUCT.md`, `CHANGELOG.md`.
- Test coverage for config validation, migration, profiles, export/import, schedules, theme colors, results cache, scenes, hotkeys and provider removal.

### Removed

- Steam Workshop provider, provider UI, sign-in flow, keys, `providers/steam.sh` and `providers/workshop.sh`.
- Spanish UI strings/identifiers and the Spanish i18n catalog.

### Fixed

- Config normalization now preserves explicit `false`/`0` values and backfills missing keys without overwriting user values.
- `github.repos` updates `.github.repos` without wiping the GitHub token.
- `hotkey_set` appends a WallHub toggle binding when no plugin binding exists.
- Scene property parsing supports both the documented text format and linux-wallpaperengine r627 combo/color output.- Fixed panel opening/closing and settings rendering: QtQuick Controls text fields no longer receive unsupported grouped padding/border properties, ComboBoxes use writable indices, layout anchors are replaced with layout alignment, and the unavailable `Color.menu.scrim` is replaced with an opaque scrim.