# Troubleshooting

Run `wallpaper-engine.sh doctor --json` first; it reports dependencies, config validity, library size, scene count, the service and Hyprland. The Settings → Diagnostics section shows the same rows.

## The panel does not open

- Check the plugin is enabled: `omarchy plugin list | grep wallhub`.
- Try the CLI: `omarchy-shell shell summon io.github.pansiluchethiya.wallhub "{}"`.
- If the binding still points upstream, edit `~/.config/hypr/bindings.lua` and reload Hyprland. Replace the old `io.github.sebas200702.wallhub` summon with `io.github.pansiluchethiya.wallhub`.
- Check `~/.local/state/omarchy/wallhub` and `~/.cache/omarchy/wallhub` are writable; remove stale locks/state only if the service is stopped.

## Nothing appears in the Library

- Confirm the current theme has backgrounds: `omarchy-theme` or check `~/.local/state/omarchy/current/theme/backgrounds`.
- Add folders in Settings → Library & folders; paths must be existing absolute directories.
- If the library is large, use Load more; the grid shows a truncation notice when the first page is capped.
- Videos require ffprobe/ffmpeg; images use ImageMagick or ffmpeg thumbnails. Doctor lists missing optional tools.

## Rotation pauses unexpectedly

- Check pauseOnBattery, pauseWhenIdle/idlePauseSeconds, pauseOnFullscreen and fullscreenIgnore.
- A per-monitor pin can make the global rotation appear to do nothing on that output; clear it in Monitors.
- Check `wallpaper-engine.sh status` for `paused`, `nextInSec` and the active playlist.

## Online search fails or is disabled

- Wallhaven/MoeWalls need no key. GitHub needs at least one repo; Unsplash/Pexels/Pixabay need an API key.
- Check `online-status` and `online-clear --all` if the cache looks stale; raise TTL if you intentionally want long-lived results.
- Custom endpoints must be HTTPS and return the expected JSON shape; check `endpoints` overrides and network access.
- A provider error can be rate limiting, a wrong base URL, or a private repo without a token.

## Scenes do not play

- Install `linux-wallpaperengine` (AUR: `linux-wallpaperengine-git`) and set `lweBinary` if it is not on PATH.
- Scenes need `project.json` with a valid `file` inside the project directory; `lweAssetsDir` can supply assets.
- `doctor` reports `lwe` as `warn` when scenes exist but the binary is missing, and `info` when there are no scenes.
- Web backgrounds render through the same engine; they are not Steam Workshop content.

## Profiles, imports and resets

- Profile names are limited to letters, digits, space, `.`, `_` and `-`, max 64 characters; `Default` is built-in and protected.
- `config-import` expects a JSON object; missing keys are filled from defaults. It replaces the active config and clears transient queue state.
- `config-reset` restores a section or all defaults; use `config-export` first if you want a backup.

## Hotkeys

- `hotkey_set open` updates `hotkeys.open` and rewrites/adds a binding in `~/.config/hypr/bindings.lua`. If you manually changed the file, re-run the command or edit the binding.
- The panel toggle command is `omarchy-shell shell toggle io.github.pansiluchethiya.wallhub "{}"`.
- After editing Hyprland config, reload the daemon (e.g. `omarchy` reload / Hyprland reload) and test the combo.

## Cache and permissions

- Config/profile files should be `0600`; API keys are masked in the UI but present in the JSON by design.
- If a cache write fails, check free space and `~/.cache/omarchy/wallhub` permissions.
- Results cache entries are keyed by provider and sanitized; deleting the cache directory is safe.