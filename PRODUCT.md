# Product

<!-- impeccable:product-schema 1 -->

## Platform

Linux desktop (Omarchy / Hyprland / Quickshell).

## Users

People on Omarchy desktops who want to explore, apply, and organize image and video wallpapers without leaving the environment.

## Product Purpose

WallHub for Omarchy gathers local wallpapers, favorites, playlists, and online sources in one gallery. The main job is to find and apply a wallpaper quickly — and to keep the library visible whenever the panel opens.

## Positioning

The same panel integrates online search (Wallhaven, MoeWalls, GitHub repositories, Unsplash, Pexels, Pixabay, and custom JSON endpoints) with the local library, playback, rotation, per-monitor assignment, schedules, and a complete settings panel.

## Operating Context

Quickshell / QML shell plugin. Opened from the bar widget, with `SUPER + SHIFT + W`, or with `omarchy-shell shell summon io.github.pansiluchethiya.wallhub "{}"`. It shares the desktop and is operated with keyboard and mouse.

## Capabilities and Constraints

- Local library of images and videos aggregated from every Omarchy theme folder, the current theme, and custom folders; favorites, playlists, filters, and multi-select.
- Online search with download-on-apply; some results offer a hover video preview.
- Rotation, schedules (global and per-playlist), battery/idle/fullscreen-aware playback, theme-color matching, and per-monitor pins.
- A two-pane Settings page covering every configuration key, with profiles, import/export, and diagnostics.
- The interface must work at different desktop resolutions and with compositor scaling.
- English UI served through Omarchy's i18n catalogs; animated branding and plain-text safety follow the Omarchy shell plugin guidelines.

## Evidence on Hand

- Code: `Panel.qml`, `Service.qml`, `BarWidget.qml`, `wallpaper-engine.sh`, `providers/`.
- Local test suite: `tests/run.sh`.

## Product Principles

- The image is the main content; controls appear when they help a decision.
- Applying the selected wallpaper must be immediate and clear.
- Advanced features stay available without crowding the exploration view.
- Rendering cost grows with what is visible, not with the whole library.
- The grid always loads the wallpapers: fresh scan on open, cached paint, and background refresh.

## Brand Commitments

- Combine Omarchy's integration and restraint with the AniDev visual language: geometric display type, mono labels, hairline borders, near-black surfaces, and one accent signal; keep the active Omarchy theme colors where appropriate.
- Keep each wallpaper image as the protagonist. New branding: the WallHub monogram/wave mark and a live panel screenshot for `preview.png`.
- Keep Kode Mono (OFL) bundled in `fonts/` for display type.

## Credits

Original WallHub by Sebas200702 (MIT, `Sebas200702/omarchy-wallpaper-engine`), forked and relicensed as GPL-3.0 for this project. Inspired by `tenzin.live-wallpaper` and Omarchy's built-in plugins.
