#!/bin/bash
# Lightweight test suite for wallpaper-engine.sh's pure/mostly-pure helper
# functions — the ones a bug in silently breaks something security- or
# correctness-critical (path validation, slug/name sanitizing, schedule
# resolution, config reads) without ever showing an error, exactly the
# class of bug this plugin has actually had (see git log: the cfg() false/0
# bug, the index() scoping bug). No mocking framework, no dependency beyond
# what the plugin itself already requires (bash, jq, coreutils).
#
# Every test runs against a fresh, isolated $HOME (a fresh mktemp -d each
# time) — never the real one — via `call`, which sources
# wallpaper-engine.sh with its dispatch neutralized (positional params
# forced to --help, a harmless no-op branch, before sourcing) and then
# invokes exactly one function directly.
#
# Usage: bash tests/run.sh
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENGINE="$SCRIPT_DIR/wallpaper-engine.sh"
PASS=0
FAIL=0
CURRENT_TESTHOMES=()

cleanup() {
  local d
  for d in "${CURRENT_TESTHOMES[@]:-}"; do
    [[ -n $d && -d $d ]] && rm -rf "$d"
  done
}
trap cleanup EXIT

new_testhome() {
  local dir
  dir=$(mktemp -d) || exit 1
  mkdir -p "$dir/.config/omarchy" "$dir/.local/state/omarchy/current/theme/backgrounds" "$dir/.local/state/omarchy/current"
  CURRENT_TESTHOMES+=("$dir")
  printf '%s' "$dir"
}

call() {
  # call <testhome> <function> [args...] — stdout is the function's stdout.
  local testhome="$1" fn="$2"; shift 2
  env -i PATH="/usr/bin:/bin" HOME="$testhome" bash -c '
    scriptpath="$1"; fn="$2"; shift 2
    args=("$@")
    set -- --help
    source "$scriptpath" >/dev/null 2>&1
    "$fn" "${args[@]}"
  ' _ "$ENGINE" "$fn" "$@"
}

call_stdin() {
  # call_stdin <stdin_file> <testhome> <function> [args...] — like call,
  # but feeds <stdin_file> to the function's stdin (for stdin filters).
  local stdin_file="$1" testhome="$2" fn="$3"; shift 3
  env -i PATH="/usr/bin:/bin" HOME="$testhome" bash -c '
    scriptpath="$1"; fn="$2"; shift 2
    args=("$@")
    set -- --help
    source "$scriptpath" >/dev/null 2>&1
    "$fn" "${args[@]}"
  ' _ "$ENGINE" "$fn" "$@" <"$stdin_file"
}

call_rc() {
  # same as call, but prints nothing — just returns the function's exit code.
  call "$@" >/dev/null 2>&1
}

call_cli() {
  # call_cli <testhome> <engine-command> [args...] — run the real CLI
  # dispatch (profile-save, schedule-add, config-import, ...) in isolation.
  local testhome="$1"; shift
  env -i PATH="/usr/bin:/bin" HOME="$testhome" bash "$ENGINE" "$@" 2>/dev/null
}

call_cli_rc() {
  call_cli "$@" >/dev/null 2>&1
}

scall() {
  # scall <testhome> <function> [args...] — like call, but also sources
  # providers/steam.sh, whose functions the engine only loads from the real
  # plugin dir (absent in the isolated testhome).
  local testhome="$1" fn="$2"; shift 2
  env -i PATH="/usr/bin:/bin" HOME="$testhome" bash -c '
    scriptpath="$1"; provider="$2"; fn="$3"; shift 3
    args=("$@")
    set -- --help
    source "$scriptpath" >/dev/null 2>&1
    source "$provider" >/dev/null 2>&1
    "$fn" "${args[@]}"
  ' _ "$ENGINE" "$SCRIPT_DIR/providers/scenes.sh" "$fn" "$@"
}

scall_rc() {
  scall "$@" >/dev/null 2>&1
}

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [[ $expected == "$actual" ]]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL: %s\n  expected: %s\n  actual:   %s\n' "$desc" "$expected" "$actual" >&2
  fi
}

assert_rc() {
  local desc="$1" expected="$2" actual="$3"
  if [[ $expected -eq $actual ]]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL: %s\n  expected rc: %s\n  actual rc:   %s\n' "$desc" "$expected" "$actual" >&2
  fi
}

# ---- safe_slug ----
assert_eq "safe_slug: lowercases and hyphenates" \
  "hello-world" "$(call "$(new_testhome)" safe_slug "Hello World")"
assert_eq "safe_slug: strips punctuation" \
  "hello-world-test" "$(call "$(new_testhome)" safe_slug "Hello, World! -- Test")"
assert_eq "safe_slug: trims leading/trailing hyphens" \
  "abc" "$(call "$(new_testhome)" safe_slug "!!!abc!!!")"
long_slug="$(call "$(new_testhome)" safe_slug "$(printf 'a%.0s' {1..200})")"
assert_eq "safe_slug: truncates to 60 chars" "60" "${#long_slug}"

# ---- sanitize_theme_name ----
assert_eq "sanitize_theme_name: accepts plain name" \
  "catppuccin-dark" "$(call "$(new_testhome)" sanitize_theme_name "catppuccin-dark")"
assert_rc "sanitize_theme_name: rejects path traversal" \
  1 "$(call_rc "$(new_testhome)" sanitize_theme_name "../../etc"; echo $?)"
assert_rc "sanitize_theme_name: rejects embedded slash" \
  1 "$(call_rc "$(new_testhome)" sanitize_theme_name "foo/bar"; echo $?)"
assert_rc "sanitize_theme_name: rejects empty" \
  1 "$(call_rc "$(new_testhome)" sanitize_theme_name ""; echo $?)"

# ---- validate_wallpaper_path ----
th=$(new_testhome)
convert -size 8x8 xc:red "$th/.config/omarchy/backgrounds_test_img.png" 2>/dev/null || touch "$th/.config/omarchy/backgrounds_test_img.png"
mkdir -p "$th/.config/omarchy/backgrounds/sometheme"
convert -size 8x8 xc:red "$th/.config/omarchy/backgrounds/sometheme/ok.png" 2>/dev/null || touch "$th/.config/omarchy/backgrounds/sometheme/ok.png"
assert_rc "validate_wallpaper_path: accepts file under allowed backgrounds dir" \
  0 "$(call_rc "$th" validate_wallpaper_path "$th/.config/omarchy/backgrounds/sometheme/ok.png"; echo $?)"
assert_rc "validate_wallpaper_path: rejects file outside allowed prefixes" \
  1 "$(call_rc "$th" validate_wallpaper_path "$th/.config/omarchy/backgrounds_test_img.png"; echo $?)"
assert_rc "validate_wallpaper_path: rejects nonexistent file" \
  1 "$(call_rc "$th" validate_wallpaper_path "$th/.config/omarchy/backgrounds/sometheme/nope.png"; echo $?)"
assert_rc "validate_wallpaper_path: rejects relative path" \
  1 "$(call_rc "$th" validate_wallpaper_path "backgrounds/sometheme/ok.png"; echo $?)"
assert_rc "validate_wallpaper_path: rejects embedded newline" \
  1 "$(call_rc "$th" validate_wallpaper_path $'/tmp/x\ny'; echo $?)"
assert_rc "validate_wallpaper_path: rejects a directory (not a regular file)" \
  1 "$(call_rc "$th" validate_wallpaper_path "$th/.config/omarchy/backgrounds/sometheme"; echo $?)"

# path-traversal-via-symlink: a symlink inside an allowed dir pointing
# outside every allowed prefix must still be rejected (canonicalized
# check, not a textual one).
th2=$(new_testhome)
mkdir -p "$th2/.config/omarchy/backgrounds/sometheme" "$th2/outside"
convert -size 8x8 xc:blue "$th2/outside/secret.png" 2>/dev/null || touch "$th2/outside/secret.png"
ln -s "$th2/outside/secret.png" "$th2/.config/omarchy/backgrounds/sometheme/escape.png"
assert_rc "validate_wallpaper_path: rejects symlink escaping allowed prefixes" \
  1 "$(call_rc "$th2" validate_wallpaper_path "$th2/.config/omarchy/backgrounds/sometheme/escape.png"; echo $?)"

# ---- effective_max_video_bytes ----
th3=$(new_testhome)
echo '{"maxVideoBytes": 5}' >"$th3/.config/omarchy/wallhub.json"
assert_eq "effective_max_video_bytes: clamps tiny value to floor" \
  "10485760" "$(call "$th3" effective_max_video_bytes)"
echo '{"maxVideoBytes": 999999999999}' >"$th3/.config/omarchy/wallhub.json"
assert_eq "effective_max_video_bytes: clamps huge value to ceiling" \
  "4294967296" "$(call "$th3" effective_max_video_bytes)"
echo '{"maxVideoBytes": 2000000000}' >"$th3/.config/omarchy/wallhub.json"
assert_eq "effective_max_video_bytes: sane value passes through" \
  "2000000000" "$(call "$th3" effective_max_video_bytes)"
echo '{}' >"$th3/.config/omarchy/wallhub.json"
assert_eq "effective_max_video_bytes: missing key falls back to default" \
  "524288000" "$(call "$th3" effective_max_video_bytes)"

# ---- cfg (the false/0-vs-missing regression) ----
th4=$(new_testhome)
echo '{"enabled": false, "includeVideos": false, "transitionMs": 0}' >"$th4/.config/omarchy/wallhub.json"
assert_eq "cfg: explicit false is NOT replaced by the default" \
  "false" "$(call "$th4" cfg .enabled true)"
assert_eq "cfg: explicit false (second key) is NOT replaced by the default" \
  "false" "$(call "$th4" cfg .includeVideos true)"
assert_eq "cfg: explicit 0 is NOT replaced by the default" \
  "0" "$(call "$th4" cfg .transitionMs 420)"
echo '{}' >"$th4/.config/omarchy/wallhub.json"
assert_eq "cfg: missing key falls back to the default" \
  "true" "$(call "$th4" cfg .enabled true)"

# ---- resolve_schedule_pick ----
th5=$(new_testhome)
echo -n "sometheme" >"$th5/.local/state/omarchy/current/theme.name"
mkdir -p "$th5/.config/omarchy/backgrounds/sometheme"
convert -size 8x8 xc:red "$th5/.config/omarchy/backgrounds/sometheme/night.mp4" 2>/dev/null || touch "$th5/.config/omarchy/backgrounds/sometheme/night.mp4"
assert_eq "resolve_schedule_pick: finds a bare filename in the theme dir" \
  "$th5/.config/omarchy/backgrounds/sometheme/night.mp4" "$(call "$th5" resolve_schedule_pick "night.mp4")"
assert_rc "resolve_schedule_pick: fails for a nonexistent filename" \
  1 "$(call_rc "$th5" resolve_schedule_pick "nope.mp4"; echo $?)"
assert_rc "resolve_schedule_pick: rejects an absolute path outside allowed prefixes" \
  1 "$(call_rc "$th5" resolve_schedule_pick "/etc/passwd"; echo $?)"

# ---- favorite_toggle + grid_local_json's favorite field ----
# Regression test for a real bug: $favs | index(.[0]) evaluated .[0]
# against $favs (index/1's argument runs with "." = whatever it was
# piped, i.e. the favorites array itself), not the row being built, so
# every row's "favorite" flag came out identical — whatever
# favorites[0] happened to be. Fixed as
# (.[0] as $k | $favs | index($k)); this test exists so that fix can't
# silently regress.
th6=$(new_testhome)
echo -n "sometheme" >"$th6/.local/state/omarchy/current/theme.name"
mkdir -p "$th6/.config/omarchy/backgrounds/sometheme"
convert -size 8x8 xc:red "$th6/.config/omarchy/backgrounds/sometheme/a.png" 2>/dev/null || touch "$th6/.config/omarchy/backgrounds/sometheme/a.png"
convert -size 8x8 xc:blue "$th6/.config/omarchy/backgrounds/sometheme/b.png" 2>/dev/null || touch "$th6/.config/omarchy/backgrounds/sometheme/b.png"
echo '{"enabled":true,"intervalMinutes":10,"mode":"shuffle","includeImages":true,"includeVideos":true,"transitionMs":420,"schedules":[],"playlists":[],"activePlaylist":null}' >"$th6/.config/omarchy/wallhub.json"
call "$th6" favorite_toggle "$th6/.config/omarchy/backgrounds/sometheme/b.png" >/dev/null
grid_out=$(call "$th6" grid_local_json 10)
a_fav=$(printf '%s' "$grid_out" | jq -r '.[] | select(.key | endswith("/a.png")) | .favorite')
b_fav=$(printf '%s' "$grid_out" | jq -r '.[] | select(.key | endswith("/b.png")) | .favorite')
assert_eq "grid_local_json: non-favorited item reports favorite=false" "false" "$a_fav"
assert_eq "grid_local_json: favorited item reports favorite=true" "true" "$b_fav"

# ---- validate_jsonc / strip_jsonc_comments ----
# Must match the tolerance level omarchy's own menu.jsonc template
# actually ships with (// comments + a trailing comma before a closing
# brace once those comments are stripped), or every future menu edit
# would refuse to write against a completely untouched, valid file.
th7=$(new_testhome)
cat >"$th7/menu.jsonc" <<'JSONC'
{
  "style.background": {"icon":"","label":"Background"},
  // a trailing comment block, as omarchy's own template ships
  // more comments
}
JSONC
assert_rc "validate_jsonc: accepts comments + trailing comma (omarchy's own shape)" \
  0 "$(call_rc "$th7" validate_jsonc "$th7/menu.jsonc"; echo $?)"
printf '{\n  "a": 1\n  "b": 2\n}\n' >"$th7/broken.jsonc"
assert_rc "validate_jsonc: rejects genuinely invalid JSON (missing comma)" \
  1 "$(call_rc "$th7" validate_jsonc "$th7/broken.jsonc"; echo $?)"

# ---- ensure_menu_override never clobbers a user Background entry ----
# Marketplace rule: no overwriting user configuration without consent. A
# customized "style.background" row stays; the plugin's own gallery row is
# added, and a Background row that already points at the plugin refreshes.
th7m=$(new_testhome)
mkdir -p "$th7m/.config/omarchy/extensions"
cat >"$th7m/.config/omarchy/extensions/omarchy-menu.jsonc" <<'JSONC'
{
  "style.background": {"icon":"","label":"My background","action":"my-script"},
}
JSONC
call_rc "$th7m" ensure_menu_override
menu7m="$th7m/.config/omarchy/extensions/omarchy-menu.jsonc"
assert_eq "ensure_menu_override: keeps a user-customized Background row" \
  "1" "$(grep -c '"label":"My background","action":"my-script"' "$menu7m")"
assert_eq "ensure_menu_override: adds the WallHub gallery row" \
  "1" "$(grep -c '"style.wallpaper-engine".*"label":"WallHub"' "$menu7m")"
cat >"$menu7m" <<JSONC
{
  "style.background": {"icon":"","label":"Background","action":"$th7m/.config/omarchy/plugins/sebas.wallpaper-engine/wallpaper-engine.sh --old"},
}
JSONC
call_rc "$th7m" ensure_menu_override
assert_eq "ensure_menu_override: refreshes a Background row from the legacy id" \
  "0" "$(grep -c -- '--old' "$menu7m")"
assert_eq "ensure_menu_override: Background row now points at the current id" \
  "1" "$(grep -c 'plugins/io.github.pansiluchethiya.wallhub/wallpaper-engine.sh' "$menu7m")"
call_rc "$th7m" unwire_menu_override
assert_eq "unwire_menu_override: removes both plugin rows" \
  "0" "$(grep -c 'wallpaper-engine' "$menu7m")"

# ---- slice_lines ----
th8=$(new_testhome)
seq -f 'r%.0f' 1 50 >"$th8/ranks.txt"
slice_out=$(call_stdin "$th8/ranks.txt" "$th8" slice_lines 21 20)
assert_eq "slice_lines: window starts at rank 21" \
  "r21" "$(printf '%s' "$slice_out" | head -n1)"
assert_eq "slice_lines: window ends at rank 40" \
  "r40" "$(printf '%s' "$slice_out" | tail -n1)"
assert_eq "slice_lines: window holds 20 lines" \
  "20" "$(printf '%s' "$slice_out" | grep -c '')"
assert_eq "slice_lines: start past EOF yields empty output" \
  "" "$(call_stdin "$th8/ranks.txt" "$th8" slice_lines 100 20)"
short_out=$(call_stdin "$th8/ranks.txt" "$th8" slice_lines 46 20)
assert_eq "slice_lines: short tail is not padded" \
  "5" "$(printf '%s' "$short_out" | grep -c '')"

# ---- wh_api_pages (20-item UI pages over fixed 24-item API pages) ----
th9=$(new_testhome)
assert_eq "wh_api_pages: UI page 1 fits in API page 1" \
  "1 1 1 20" "$(call "$th9" wh_api_pages 1 20 24)"
assert_eq "wh_api_pages: UI page 2 straddles API pages 1-2" \
  "1 2 21 40" "$(call "$th9" wh_api_pages 2 20 24)"
assert_eq "wh_api_pages: UI page 3 straddles API pages 2-3" \
  "2 3 41 60" "$(call "$th9" wh_api_pages 3 20 24)"
assert_eq "wh_api_pages: UI page 6 aligns exactly with API page 5" \
  "5 5 101 120" "$(call "$th9" wh_api_pages 6 20 24)"
assert_eq "wh_api_pages: invalid page falls back to page 1" \
  "1 1 1 20" "$(call "$th9" wh_api_pages 0 20 24)"

# ---- meta_total ----
th10=$(new_testhome)
printf 'curl: noise on stderr\nMETA total=137 pages=6\nMETA total=137 pages=6\n' >"$th10/meta.txt"
assert_eq "meta_total: first META total wins" \
  "137" "$(call "$th10" meta_total "$th10/meta.txt")"
printf 'no meta here\n' >"$th10/empty-meta.txt"
assert_eq "meta_total: missing META yields empty" \
  "" "$(call "$th10" meta_total "$th10/empty-meta.txt")"

# ---- moe_detail_valid ----
th11=$(new_testhome)
assert_rc "moe_detail_valid: well-formed detail line passes" \
  0 "$(call_rc "$th11" moe_detail_valid "$(printf 't\tp\tabcXYZ_123.-=\ttitle')"; echo $?)"
assert_rc "moe_detail_valid: hostile token chars fail" \
  1 "$(call_rc "$th11" moe_detail_valid "$(printf 't\tp\ta&b?c\ttitle')"; echo $?)"
assert_rc "moe_detail_valid: empty token fails" \
  1 "$(call_rc "$th11" moe_detail_valid "$(printf 't\tp\t\ttitle')"; echo $?)"
# Regression: with an empty leading field (missing thumb), IFS-read shifts
# every field left and would validate the title as the token — cut-based
# parsing must read the real third field instead.
assert_rc "moe_detail_valid: empty thumb still validates the real token" \
  0 "$(call_rc "$th11" moe_detail_valid "$(printf '\tpreview\ttok-1.2=x\ttitle here')"; echo $?)"
# MoeWalls now emits URL-encoded tokens (e.g. %2F) that must travel
# verbatim — % passes, but anything that could break out of the download
# URL's query value still fails.
assert_rc "moe_detail_valid: URL-encoded token passes" \
  0 "$(call_rc "$th11" moe_detail_valid "$(printf 't\tp\tWTX7OeKp99iW1QDO9q%%2FyuLe%%2FqZ4g\ttitle')"; echo $?)"
for bad in 'a&b' 'a?b' 'a#b' 'a/b' 'a b' 'a+b'; do
  assert_rc "moe_detail_valid: token with '$bad' fails" \
    1 "$(call_rc "$th11" moe_detail_valid "$(printf 't\tp\t%s\ttitle' "$bad")"; echo $?)"
done

# ---- emit_search_envelope ----
th12=$(new_testhome)
python3 -c "import json; print(json.dumps([{'key': str(i)} for i in range(20)]))" >"$th12/full.json"
printf '[{"key":"a"},{"key":"b"}]' >"$th12/partial.json"
env_out=$(call "$th12" emit_search_envelope "$th12/full.json" 1 20 45)
assert_eq "emit_search_envelope: total passes through" \
  "45" "$(printf '%s' "$env_out" | jq -r .total)"
assert_eq "emit_search_envelope: full first page of 45 has more" \
  "true" "$(printf '%s' "$env_out" | jq -r .hasMore)"
assert_eq "emit_search_envelope: items preserved" \
  "20" "$(printf '%s' "$env_out" | jq -r '.items | length')"
assert_eq "emit_search_envelope: page/pageSize echoed" \
  "1 20" "$(printf '%s' "$env_out" | jq -r '"\(.page) \(.pageSize)"')"
env_last=$(call "$th12" emit_search_envelope "$th12/full.json" 3 20 45)
assert_eq "emit_search_envelope: page ending past total has no more" \
  "false" "$(printf '%s' "$env_last" | jq -r .hasMore)"
env_exact=$(call "$th12" emit_search_envelope "$th12/full.json" 1 20 20)
assert_eq "emit_search_envelope: page ending exactly at total has no more" \
  "false" "$(printf '%s' "$env_exact" | jq -r .hasMore)"
env_nototal_full=$(call "$th12" emit_search_envelope "$th12/full.json" 1 20 "")
assert_eq "emit_search_envelope: unknown total + full page assumes more" \
  "true" "$(printf '%s' "$env_nototal_full" | jq -r .hasMore)"
assert_eq "emit_search_envelope: unknown total encodes as null" \
  "null" "$(printf '%s' "$env_nototal_full" | jq -r .total)"
env_nototal_short=$(call "$th12" emit_search_envelope "$th12/partial.json" 1 20 "")
assert_eq "emit_search_envelope: unknown total + short page has no more" \
  "false" "$(printf '%s' "$env_nototal_short" | jq -r .hasMore)"

# ---- valid_monitor_fit ----
th13=$(new_testhome)
assert_rc "valid_monitor_fit: crop passes" \
  0 "$(call_rc "$th13" valid_monitor_fit crop; echo $?)"
assert_rc "valid_monitor_fit: fit passes" \
  0 "$(call_rc "$th13" valid_monitor_fit fit; echo $?)"
assert_rc "valid_monitor_fit: stretch passes" \
  0 "$(call_rc "$th13" valid_monitor_fit stretch; echo $?)"
assert_rc "valid_monitor_fit: zoom fails" \
  1 "$(call_rc "$th13" valid_monitor_fit zoom; echo $?)"
assert_rc "valid_monitor_fit: empty fails" \
  1 "$(call_rc "$th13" valid_monitor_fit ""; echo $?)"

# ---- monitor_set / monitor_fit / monitor_clear / monitors_json ----
th14=$(new_testhome)
mkdir -p "$th14/.config/omarchy/backgrounds/dark"
touch "$th14/.config/omarchy/backgrounds/dark/a.jpg" "$th14/.config/omarchy/backgrounds/dark/b.mp4"
mon_set=$(call "$th14" monitor_set "DP-1" "$th14/.config/omarchy/backgrounds/dark/a.jpg")
assert_eq "monitor_set: pin stored with default crop fit" \
  "crop" "$(printf '%s' "$mon_set" | jq -r '.stale[0].fit')"
assert_eq "monitor_set: unconnected output reported as stale" \
  "DP-1" "$(printf '%s' "$mon_set" | jq -r '.stale[0].name')"
assert_eq "monitor_set: stale pin keeps the file" \
  "$th14/.config/omarchy/backgrounds/dark/a.jpg" "$(printf '%s' "$mon_set" | jq -r '.stale[0].file')"
mon_fit=$(call "$th14" monitor_fit "DP-1" "fit")
assert_eq "monitor_fit: fit change sticks" \
  "fit" "$(printf '%s' "$mon_fit" | jq -r '.stale[0].fit')"
assert_rc "monitor_fit: invalid mode rejected" \
  1 "$(call_rc "$th14" monitor_fit "DP-1" "zoom"; echo $?)"
assert_rc "monitor_fit: pin required before fit" \
  1 "$(call_rc "$th14" monitor_fit "HDMI-1" "fit"; echo $?)"
assert_rc "monitor_set: hostile output name rejected" \
  1 "$(call_rc "$th14" monitor_set 'a;b' "$th14/.config/omarchy/backgrounds/dark/a.jpg"; echo $?)"
assert_rc "monitor_set: missing file rejected" \
  1 "$(call_rc "$th14" monitor_set "DP-1" "$th14/.config/omarchy/backgrounds/dark/nope.jpg"; echo $?)"
assert_rc "monitor_set: file outside allowed prefixes rejected" \
  1 "$(call_rc "$th14" monitor_set "DP-1" "/etc/hostname"; echo $?)"
mon_clear=$(call "$th14" monitor_clear "DP-1")
assert_eq "monitor_clear: stale pin removed" \
  "0" "$(printf '%s' "$mon_clear" | jq -r '.stale | length')"
# video pin keeps its fit across re-set
call "$th14" monitor_set "DP-1" "$th14/.config/omarchy/backgrounds/dark/b.mp4" >/dev/null
call "$th14" monitor_fit "DP-1" "stretch" >/dev/null
mon_reset=$(call "$th14" monitor_set "DP-1" "$th14/.config/omarchy/backgrounds/dark/a.jpg")
assert_eq "monitor_set: re-set preserves existing fit" \
  "stretch" "$(printf '%s' "$mon_reset" | jq -r '.stale[0].fit')"
# delete-file drops monitor pins pointing at the removed file
call "$th14" delete_wallpaper_file "$th14/.config/omarchy/backgrounds/dark/a.jpg" >/dev/null
mon_after_del=$(call "$th14" monitors_json)
assert_eq "delete-file: monitor pin for deleted file is gone" \
  "0" "$(printf '%s' "$mon_after_del" | jq -r '.stale | length')"
assert_eq "monitors_json: imageFit defaults to crop" \
  "crop" "$(printf '%s' "$mon_after_del" | jq -r '.imageFit')"

# ---- config_set_key imageFit ----
th15=$(new_testhome)
echo '{}' >"$th15/.config/omarchy/wallhub.json"
call "$th15" config_set_key imageFit fit >/dev/null
assert_eq "config_set_key: imageFit fit sticks" \
  "fit" "$(call "$th15" cfg .imageFit crop)"
assert_rc "config_set_key: imageFit zoom rejected" \
  1 "$(call_rc "$th15" config_set_key imageFit zoom; echo $?)"

# ---- download progress roundtrip ----
th16=$(new_testhome)
assert_eq "download_status: idle without progress file" \
  "false" "$(call "$th16" download_status | jq -r .active)"
call "$th16" write_download_progress 500 1000 "moewalls" >/dev/null
dl_mid=$(call "$th16" download_status)
assert_eq "download_status: active while downloading" \
  "true" "$(printf '%s' "$dl_mid" | jq -r .active)"
assert_eq "download_status: percent math (500/1000 -> 50)" \
  "50" "$(printf '%s' "$dl_mid" | jq -r .percent)"
assert_eq "download_status: downloaded bytes tracked" \
  "500" "$(printf '%s' "$dl_mid" | jq -r .downloaded)"
call "$th16" write_download_progress 250 "" "wallhaven" >/dev/null
dl_unknown=$(call "$th16" download_status)
assert_eq "download_status: unknown total encodes as null" \
  "null" "$(printf '%s' "$dl_unknown" | jq -r .total)"
call "$th16" finish_download_progress true >/dev/null
assert_eq "finish_download_progress: download marked done" \
  "true" "$(call "$th16" download_status | jq -r .ok)"

# ---- preview_fetch (offline paths) ----
th17=$(new_testhome)
assert_rc "preview_fetch: missing meta fails" \
  1 "$(call_rc "$th17" preview_fetch "/cache/moe-x.jpg"; echo $?)"
mkdir -p "$th17/.local/state/omarchy/wallhub"
printf 'stub\tmoewalls\ttok\tpage\ttitle\t\n' >"$th17/.local/state/omarchy/wallhub/online-meta.tsv"
assert_rc "preview_fetch: empty preview column fails" \
  1 "$(call_rc "$th17" preview_fetch "stub"; echo $?)"
printf 'stub2\tmoewalls\ttok\tpage\ttitle\thttps://evil.example/x.webm\n' >>"$th17/.local/state/omarchy/wallhub/online-meta.tsv"
assert_rc "preview_fetch: off-host preview rejected" \
  1 "$(call_rc "$th17" preview_fetch "stub2"; echo $?)"
# cache hit: pre-seeded preview is returned without network
mkdir -p "$th17/.cache/omarchy/wallhub/online/previews"
printf 'fake-webm-bytes' >"$th17/.cache/omarchy/wallhub/online/previews/moe-abc.webm"
printf '/c/moe-abc.jpg\tmoewalls\ttok\tpage\ttitle\thttps://moewalls.com/pv.webm\n' >>"$th17/.local/state/omarchy/wallhub/online-meta.tsv"
assert_eq "preview_fetch: cache hit returns the webm path" \
  "$th17/.cache/omarchy/wallhub/online/previews/moe-abc.webm" \
  "$(call "$th17" preview_fetch "/c/moe-abc.jpg")"

# ---- rank_moe_rows (the 2026-09-21 empty-MoeWalls regression) ----
# A bug here silently empties every online video page: the preview lookup
# indexed the already-built object instead of the row array ("Cannot index
# object with number") → `[]` for all results. These tests pin the fix.
th18=$(new_testhome)
rows18=$(mktemp); out18=$(mktemp)
printf 'stub-frieren\tvideo\thttps://moewalls.com/p1\tFrieren Snow Live Wallpaper\t1\thttps://moewalls.com/p1.webm\n' >"$rows18"
printf 'stub-other\tvideo\thttps://moewalls.com/p2\tSome Unrelated Sunset\t2\t\n' >>"$rows18"
printf 'short\tvideo\n' >>"$rows18"
call "$th18" rank_moe_rows "frieren" "$rows18" "$out18" >/dev/null
ranked=$(cat "$out18")
assert_eq "rank_moe_rows: keeps both valid rows, drops the short one" \
  "2" "$(printf '%s' "$ranked" | jq 'length')"
assert_eq "rank_moe_rows: exact title match ranks first" \
  "stub-frieren" "$(printf '%s' "$ranked" | jq -r '.[0].key')"
assert_eq "rank_moe_rows: strips the Live Wallpaper suffix" \
  "Frieren Snow" "$(printf '%s' "$ranked" | jq -r '.[0].title')"
assert_eq "rank_moe_rows: keeps the preview URL" \
  "https://moewalls.com/p1.webm" "$(printf '%s' "$ranked" | jq -r '.[0].preview')"
assert_eq "rank_moe_rows: empty preview encodes as null" \
  "null" "$(printf '%s' "$ranked" | jq -r '.[1].preview')"
assert_eq "rank_moe_rows: thumb mirrors key" \
  "stub-other" "$(printf '%s' "$ranked" | jq -r '.[1].thumb')"
rows_empty=$(mktemp); out_empty=$(mktemp)
: >"$rows_empty"
call "$th18" rank_moe_rows "frieren" "$rows_empty" "$out_empty" >/dev/null
assert_eq "rank_moe_rows: empty rows yield an empty array, not an error" \
  "0" "$(cat "$out_empty" | jq 'length')"
rm -f "$rows18" "$out18" "$rows_empty" "$out_empty"

# ---- local scene library (providers/scenes.sh, no Steam) ----
# scall now sources providers/scenes.sh, which provides parse_lwe_properties,
# scene_prop_set/reset, scene_list_json and doctor_json.
scene_home() {
  local th="$1" lib
  mkdir -p "$th/.config/omarchy/backgrounds/testtheme"/{beach,clip,evil,web}
  lib="$th/.config/omarchy/backgrounds/testtheme"
  printf '{"title":"Beach","type":"scene","file":"scene.json","preview":"preview.jpg"}\n' >"$lib/beach/project.json"
  printf '{"title":"Video One","type":"Video","file":"clip.mp4"}\n' >"$lib/clip/project.json"
  printf '{"title":"Evil","type":"video","file":"../../etc/passwd","preview":"../x.jpg"}\n' >"$lib/evil/project.json"
  printf '{"title":"Webby","type":"web","file":"index.html"}\n' >"$lib/web/project.json"
  printf '{"lweBinary":"/nonexistent/linux-wallpaperengine"}\n' >"$th/.config/omarchy/wallhub.json"
  printf 'testtheme' >"$th/.local/state/omarchy/current/theme.name"
  printf '%s' "$th"
}
ths=$(scene_home "$(new_testhome)")
wl=$(scall "$ths" scene_list_json)
assert_eq "scene_list_json: lists scene/video/web projects from library dirs" "4" "$(jq 'length' <<<"$wl")"
assert_eq "scene_list_json: maps types to kinds" "scene,video,video,web" \
  "$(jq -r '. as $all | ["beach","clip","evil","web"] | map(. as $i | $all[] | select(.sceneId == $i) | .kind) | join(",")' <<<"$wl")"
assert_eq "scene_list_json: scene without LWE is blocked" "needs-lwe" \
  "$(jq -r '.[] | select(.sceneId=="beach") | .reason' <<<"$wl")"
assert_eq "scene_list_json: video is playable" "true" "$(jq -r '.[] | select(.sceneId=="clip") | .playable' <<<"$wl")"
assert_eq "scene_list_json: hostile file path stays inside the item dir" \
  "$ths/.config/omarchy/backgrounds/testtheme/evil/passwd" \
  "$(jq -r '.[] | select(.sceneId=="evil") | .file' <<<"$wl")"
assert_eq "scene_list_json: hostile preview path stays inside the item dir" \
  "$ths/.config/omarchy/backgrounds/testtheme/evil/x.jpg" \
  "$(jq -r '.[] | select(.sceneId=="evil") | .thumb' <<<"$wl")"
assert_rc "scene_list_json: rejects a hostile item id" 1 "$(scall_rc "$ths" scene_item_dir '../beach'; echo $?)"

props_sample=$'barcount - slider\n\tDescription: Bar Count\n\tValue: 64\n\tMinimum value: 16\n\tMaximum value: 64\n\tStep: 1\n\nbloom - boolean\n\tDescription: Bloom\n\tValue: 0\nfrequency - combolist\n\tDescription: Frequency\n\tValue: 2\n\t\tPosible values:\n\t\t16 -> 1\n\t\t32 -> 2\n\t\t64 -> 3\n\nschemecolor - color\n\tDescription: ui_browse_properties_scheme_color\n\tR: 0.14902 G: 0.23137 B: 0.4 A: 1\nvisualizer - boolean\n\tDescription: <hr>Add Visualizer<hr>\n\tValue: 1'
pj=$(printf '%s\n' "$props_sample" | scall "$(new_testhome)" parse_lwe_properties)
assert_eq "parse_lwe_properties: one entry per property" "5" "$(jq 'length' <<<"$pj")"
assert_eq "parse_lwe_properties: slider range" "16 64 1" "$(jq -r '.[0] | "\(.min) \(.max) \(.step)"' <<<"$pj")"
assert_eq "parse_lwe_properties: combolist options" "32=2" "$(jq -r '.[2].options[1] | "\(.label)=\(.value)"' <<<"$pj")"
assert_eq "parse_lwe_properties: color components" "R: 0.14902 G: 0.23137 B: 0.4 A: 1" "$(jq -r '.[3].color' <<<"$pj")"
assert_eq "parse_lwe_properties: strips markup from labels" "Add Visualizer" "$(jq -r '.[4].label' <<<"$pj")"

props_real=$'dino - combo\n\tText: Dino\n\tValue: vita\nValues: \n\t\tdoux = Doux\n\t\tvita = Vita\n\nschemecolor - color\n\tText: ui_browse_properties_scheme_color\n\tValue: 0.282353, 0.501961, 0.094118, 1.000000\n\nui_editor_properties_speed - slider\n\tText: ui_editor_properties_speed\n\tMin: -1\n\tMax: 1\n\tStep: 0.1\n\tValue: 0.300000\n'
pr=$(printf '%s\n' "$props_real" | scall "$(new_testhome)" parse_lwe_properties)
assert_eq "parse_lwe_properties (r627): combo becomes combolist with value/label" "combolist vita Vita" \
  "$(jq -r '.[0] | "\(.type) \(.options[1].value) \(.options[1].label)"' <<<"$pr")"
assert_eq "parse_lwe_properties (r627): comma color becomes a swatch" "R: 0.282353 G: 0.501961 B: 0.094118" "$(jq -r '.[1].color' <<<"$pr")"
assert_eq "parse_lwe_properties (r627): Min/Max/Step + humanized label" "-1 1 0.1 Speed" \
  "$(jq -r '.[2] | "\(.min) \(.max) \(.step) \(.label)"' <<<"$pr")"

thp=$(new_testhome)
assert_rc "scene_prop_set: stores a plain override" 0 "$(scall "$thp" scene_prop_set beach bloom 1; echo $?)"
assert_eq "scene_prop_set: override saved under the item id" "1" "$(jq -r '.sceneProperties["beach"].bloom' "$thp/.config/omarchy/wallhub.json")"
assert_rc "scene_prop_set: rejects shell metacharacters" 1 "$(scall_rc "$thp" scene_prop_set beach bloom '$(reboot)'; echo $?)"
assert_rc "scene_prop_set: rejects a hostile property name" 1 "$(scall_rc "$thp" scene_prop_set beach 'a=b' 1; echo $?)"
scall "$thp" scene_prop_reset beach >/dev/null 2>&1
assert_eq "scene_prop_reset: drops the item's overrides" "null" "$(jq -r '.sceneProperties["beach"]' "$thp/.config/omarchy/wallhub.json")"

# doctor warns when scenes exist and LWE is missing (info when there are none)
dj=$(scall "$ths" doctor_json 2>/dev/null)
assert_eq "doctor_json: reports every check with a known status" "true" \
  "$(jq '(length >= 8) and all(.[]; .status | IN("ok","warn","fail","info"))' <<<"$dj")"
assert_eq "doctor_json: warns that scenes need linux-wallpaperengine" "warn" "$(jq -r '.[] | select(.id=="lwe") | .status' <<<"$dj")"

# ---- fullscreen_outputs_from (Hyprland: mode 2 = fullscreen, 1 = maximize) ----
fs_mons='[{"name":"eDP-1","activeWorkspace":{"id":2},"specialWorkspace":{"id":0}},{"name":"HDMI-A-1","activeWorkspace":{"id":5},"specialWorkspace":{"id":-98}}]'
thf=$(new_testhome)
assert_eq "fullscreen_outputs_from: maximized windows do not pause" "[]" \
  "$(call "$thf" fullscreen_outputs_from "$fs_mons" '[{"class":"foot","workspace":{"id":2},"fullscreen":1}]' '[]')"
assert_eq "fullscreen_outputs_from: a fullscreen client pauses its output only" '["eDP-1"]' \
  "$(call "$thf" fullscreen_outputs_from "$fs_mons" '[{"class":"steam_app_1","workspace":{"id":2},"fullscreen":2}]' '[]')"
assert_eq "fullscreen_outputs_from: fullscreen on a hidden workspace is ignored" "[]" \
  "$(call "$thf" fullscreen_outputs_from "$fs_mons" '[{"class":"mpv","workspace":{"id":9},"fullscreen":2}]' '[]')"
assert_eq "fullscreen_outputs_from: special workspace counts" '["HDMI-A-1"]' \
  "$(call "$thf" fullscreen_outputs_from "$fs_mons" '[{"class":"mpv","workspace":{"id":-98},"fullscreen":2}]' '[]')"
assert_eq "fullscreen_outputs_from: ignore list matches class substrings" "[]" \
  "$(call "$thf" fullscreen_outputs_from "$fs_mons" '[{"class":"org.Chromium","initialClass":"chromium","workspace":{"id":2},"fullscreen":2}]' '["chromium"]')"

# ---- config_set_key: scene / fullscreen keys ----
thc=$(new_testhome)
call "$thc" config_set_key sceneFps 60 >/dev/null 2>&1
assert_eq "config_set_key sceneFps: stores a number" "60" "$(call "$thc" cfg .sceneFps "")"
assert_rc "config_set_key sceneFps: rejects out of range" 1 "$(call_rc "$thc" config_set_key sceneFps 1000; echo $?)"
call "$thc" config_set_key pauseOnFullscreen false >/dev/null 2>&1
assert_eq "config_set_key pauseOnFullscreen: stores false" "false" "$(jq -r '.pauseOnFullscreen' "$thc/.config/omarchy/wallhub.json")"
call "$thc" config_set_key fullscreenIgnore "mpv,chromium" >/dev/null 2>&1
assert_eq "config_set_key fullscreenIgnore: splits into a list" '["mpv","chromium"]' "$(jq -c '.fullscreenIgnore' "$thc/.config/omarchy/wallhub.json")"
assert_rc "config_set_key fullscreenIgnore: rejects shell metacharacters" 1 "$(call_rc "$thc" config_set_key fullscreenIgnore 'mpv;rm'; echo $?)"
assert_rc "config_set_key lweAssetsDir: rejects a missing dir" 1 "$(call_rc "$thc" config_set_key lweAssetsDir /nonexistent/assets; echo $?)"

# ---- no predictable siblings of mktemp files (shared /tmp) ----
# Marketplace review 2026-10-26: "$numbered_tmp.done" let another local
# account pre-create the file and inject rows. Every scratch file must
# come from mktemp itself, never "<mktemp path>.<suffix>".
sib=$(grep -nE '"\$\{?[A-Za-z_]*(tmp|rows|list)[A-Za-z_]*\}?\.[A-Za-z]+"' "$ENGINE" "$SCRIPT_DIR"/providers/*.sh \
  | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true)
assert_eq "no predictable siblings of mktemp scratch files" "" "$sib"


# ---- config key validation for new keys ----
thn=$(new_testhome)
mkdir -p "$thn/customdir"
call "$thn" config_set_key onlineWorkers 12 >/dev/null 2>&1
assert_eq "config_set_key onlineWorkers: stores 12" "12" "$(call "$thn" cfg .onlineWorkers "")"
assert_rc "config_set_key onlineWorkers: rejects 0" 1 "$(call_rc "$thn" config_set_key onlineWorkers 0; echo $?)"
assert_rc "config_set_key onlineWorkers: rejects 33" 1 "$(call_rc "$thn" config_set_key onlineWorkers 33; echo $?)"
call "$thn" config_set_key onlineCacheTtlSeconds 3600 >/dev/null 2>&1
assert_eq "config_set_key onlineCacheTtlSeconds: stores 3600" "3600" "$(call "$thn" cfg .onlineCacheTtlSeconds "")"
assert_rc "config_set_key onlineCacheTtlSeconds: rejects 30" 1 "$(call_rc "$thn" config_set_key onlineCacheTtlSeconds 30; echo $?)"
call "$thn" config_set_key onlineCacheMaxBytes 1048576 >/dev/null 2>&1
assert_eq "config_set_key onlineCacheMaxBytes: stores 1MiB" "1048576" "$(call "$thn" cfg .onlineCacheMaxBytes "")"
assert_rc "config_set_key onlineCacheMaxBytes: rejects below 1MiB" 1 "$(call_rc "$thn" config_set_key onlineCacheMaxBytes 1000; echo $?)"
call "$thn" config_set_key libraryDirs "$thn/customdir" >/dev/null 2>&1
assert_eq "config_set_key libraryDirs: stores an existing absolute dir" "[\"$thn/customdir\"]" "$(jq -c '.libraryDirs' "$thn/.config/omarchy/wallhub.json")"
assert_rc "config_set_key libraryDirs: rejects a missing directory" 1 "$(call_rc "$thn" config_set_key libraryDirs "$thn/customdir,/nonexistent"; echo $?)"
assert_rc "config_set_key libraryDirs: rejects a relative path" 1 "$(call_rc "$thn" config_set_key libraryDirs 'relative/path'; echo $?)"
call "$thn" config_set_key libraryDirs "$thn/customdir" >/dev/null 2>&1
call "$thn" config_set_key github.repos '[{"repo":"a/b","branch":"main","path":"/"}]' >/dev/null 2>&1
assert_eq "config_set_key github.repos: stores a JSON array" '["a/b"]' "$(jq -c '[.github.repos[].repo]' "$thn/.config/omarchy/wallhub.json")"
assert_rc "config_set_key github.repos: rejects a non-array" 1 "$(call_rc "$thn" config_set_key github.repos '{}'; echo $?)"
call "$thn" config_set_key customEndpoints '[{"name":"X","url":"https://example.test/search"}]' >/dev/null 2>&1
assert_eq "config_set_key customEndpoints: stores a JSON array" "X" "$(jq -r '.customEndpoints[0].name' "$thn/.config/omarchy/wallhub.json")"
assert_rc "config_set_key customEndpoints: rejects a non-array" 1 "$(call_rc "$thn" config_set_key customEndpoints 'null'; echo $?)"
call "$thn" config_set_key wallhaven.purity 110 >/dev/null 2>&1
assert_eq "config_set_key wallhaven.purity: stores 110" "110" "$(call "$thn" cfg .wallhaven.purity "")"
assert_rc "config_set_key wallhaven.purity: rejects 99" 1 "$(call_rc "$thn" config_set_key wallhaven.purity 99; echo $?)"
call "$thn" config_set_key hotkeys.open 'SUPER + SHIFT + W' >/dev/null 2>&1
assert_eq "config_set_key hotkeys.open: stores the combo" "SUPER + SHIFT + W" "$(call "$thn" cfg .hotkeys.open "")"
assert_rc "config_set_key hotkeys.open: rejects an empty combo" 1 "$(call_rc "$thn" config_set_key hotkeys.open ''; echo $?)"

# ---- migration from upstream wallpaper-engine.json ----
thm=$(new_testhome)
mkdir -p "$thm/.config/omarchy"
cat >"$thm/.config/omarchy/wallpaper-engine.json" <<'JSON'
{"intervalMinutes":45,"mode":"sequential","steamUser":"old","steamCmd":"/tmp/steamcmd","workshopDirs":["/tmp/wk"],"libraryDirs":["/tmp/opencode"],"hotkeys":{"open":"SUPER + ALT + W","next":"SUPER + ALT + N"}}
JSON
call "$thm" ensure_config >/dev/null 2>&1 || true
assert_eq "migration: creates wallhub.json from the legacy file" "45" "$(jq -r '.intervalMinutes' "$thm/.config/omarchy/wallhub.json")"
assert_eq "migration: drops Steam/Workshop credentials" "null" "$(jq -r '.steamUser' "$thm/.config/omarchy/wallhub.json")"
assert_eq "migration: keeps libraryDirs" '["/tmp/opencode"]' "$(jq -c '.libraryDirs' "$thm/.config/omarchy/wallhub.json")"
assert_eq "migration: backfills new keys from defaults" "12" "$(jq -r '.onlineWorkers' "$thm/.config/omarchy/wallhub.json")"
assert_eq "migration: leaves the legacy file untouched" "old" "$(jq -r '.steamUser' "$thm/.config/omarchy/wallpaper-engine.json")"

# ---- profiles: save / load / duplicate / rename / delete ----
thp2=$(new_testhome)
call "$thp2" config_set_key interval 37 >/dev/null 2>&1
call_cli "$thp2" profile-save MyProfile >/dev/null
assert_eq "profile-save: lists a named profile" "1" "$(call "$thp2" profiles_list_json | jq -r '[.[]|select(.name=="MyProfile")]|length')"
assert_rc "profile-save: refuses the built-in Default name" 1 "$(call_rc "$thp2" profile_save Default; echo $?)"
call "$thp2" config_set_key interval 11 >/dev/null 2>&1
call_cli "$thp2" profile-load MyProfile >/dev/null
assert_eq "profile-load: restores the saved interval" "37" "$(call "$thp2" cfg .intervalMinutes "")"
assert_eq "profile-load: marks the active profile" "MyProfile" "$(call "$thp2" profiles_list_json | jq -r '.[]|select(.active)|.name')"
call_cli "$thp2" profile-duplicate MyProfile CopyProfile >/dev/null
assert_eq "profile-duplicate: creates a copy" "1" "$(call "$thp2" profiles_list_json | jq -r '[.[]|select(.name=="CopyProfile")]|length')"
assert_eq "profile-duplicate: copies the values" "37" "$(call "$thp2" cfg .intervalMinutes "")"
call_cli "$thp2" profile-rename CopyProfile RenamedProfile >/dev/null
assert_eq "profile-rename: renames the profile" "1" "$(call "$thp2" profiles_list_json | jq -r '[.[]|select(.name=="RenamedProfile")]|length')"
assert_rc "profile-rename: refuses to rename Default" 1 "$(call_rc "$thp2" profile_rename Default Other; echo $?)"
call_cli "$thp2" profile-delete RenamedProfile >/dev/null
assert_eq "profile-delete: removes the profile" "false" "$(call "$thp2" profiles_list_json | jq -r '[.[]|select(.name=="RenamedProfile")]|length > 0')"
assert_rc "profile-delete: refuses to delete Default" 1 "$(call_rc "$thp2" profile_delete Default; echo $?)"

# ---- config normalization preserves false/0 and backfills keys ----
thz=$(new_testhome)
printf '{"enabled": false, "transitionMs": 0}\n' >"$thz/.config/omarchy/wallhub.json"
call "$thz" ensure_config >/dev/null 2>&1 || true
assert_eq "ensure_config: preserves explicit false" "false" "$(call "$thz" cfg .enabled true)"
assert_eq "ensure_config: preserves explicit zero" "0" "$(call "$thz" cfg .transitionMs 420)"
assert_eq "ensure_config: backfills missing onlineWorkers" "12" "$(call "$thz" cfg .onlineWorkers 0)"
assert_eq "ensure_config: backfills missing libraryDirs" "[]" "$(call "$thz" cfg .libraryDirs '[]')"

# ---- github.repos preserves the token ----
thg2=$(new_testhome)
call "$thg2" config_set_key github.token 'ghp_testtoken' >/dev/null 2>&1
call "$thg2" config_set_key github.repos '[{"repo":"a/b","branch":"main","path":"/"}]' >/dev/null 2>&1
assert_eq "config_set_key github.repos: preserves the token" "ghp_testtoken" "$(call "$thg2" cfg .github.token "")"
assert_eq "config_set_key github.repos: keeps the repo list" '["a/b"]' "$(jq -c '[.github.repos[].repo]' "$thg2/.config/omarchy/wallhub.json")"

# ---- grid-local aggregates custom library dirs and truncates on stderr ----
thl=$(new_testhome)
mkdir -p "$thl/custom"
convert -size 16x16 xc:red "$thl/custom/red.png" 2>/dev/null || printf 'png' >"$thl/custom/red.png"
call "$thl" config_set_key libraryDirs "$thl/custom" >/dev/null 2>&1
grid_out=$(call "$thl" grid_local_json 10 "")
assert_eq "grid_local_json: includes a custom library dir" "true" "$(jq -r --arg p "$thl/custom/red.png" 'any(.[]; .key == $p)' <<<"$grid_out")"
assert_eq "grid_local_json: returns a JSON array" "array" "$(jq -r 'type' <<<"$grid_out")"

# ---- results cache CLI round trip ----
thc3=$(new_testhome)
payload='{"items":[{"key":"/tmp/cache-test.jpg","title":"Cache Test"}],"total":1,"page":1,"pageSize":20,"hasMore":false,"query":"cli"}'
scall "$thc3" save_results_cache wallhaven "$payload" cli >/dev/null 2>&1
cached_cli=$(call_cli "$thc3" results-cache wallhaven)
assert_eq "results-cache CLI: restores the cached envelope" "cli" "$(jq -r '.query' <<<"$cached_cli")"
assert_eq "results-cache CLI: restores the item" "Cache Test" "$(jq -r '.items[0].title' <<<"$cached_cli")"

# ---- collection export: Markdown and JSON ----
thx=$(new_testhome)
mkdir -p "$thx/.config/omarchy/backgrounds/testtheme"
printf 'jpeg' >"$thx/.config/omarchy/backgrounds/testtheme/a.jpg"
printf 'mp4' >"$thx/.config/omarchy/backgrounds/testtheme/b.mp4"
call "$thx" config_set_key libraryDirs "$thx/.config/omarchy/backgrounds/testtheme" >/dev/null 2>&1
mdout=$(call "$thx" export_collection md)
assert_eq "export md: includes a heading and both files" "2" "$(printf '%s\n' "$mdout" | grep -c '^\- ')"
jsonout=$(call "$thx" export_collection json)
assert_eq "export json: reports the total and kinds" "2" "$(jq -r '.total' <<<"$jsonout")"
assert_eq "export json: contains both kinds" "true" "$(jq '[.items[].kind] | sort == ["image","video"]' <<<"$jsonout")"
cfgout=$(call "$thx" config_export_file "$thx/export.json")
assert_eq "config-export: writes a JSON file" "true" "$(jq -r '.exported' <<<"$cfgout")"
assert_eq "config-export: file contains intervalMinutes" "10" "$(jq -r '.intervalMinutes' "$thx/export.json")"
call "$thx" config_set_key interval 23 >/dev/null 2>&1
call_cli "$thx" config-import "$thx/export.json" >/dev/null
assert_eq "config-import: restores the exported config" "10" "$(call "$thx" cfg .intervalMinutes "")"
call_cli "$thx" config-reset rotation >/dev/null
assert_eq "config-reset rotation: resets interval/mode" "10" "$(call "$thx" cfg .intervalMinutes "")"

# ---- schedules and playlists ----
thsch=$(new_testhome)
call_cli "$thsch" playlist-create Work >/dev/null 2>&1
call_cli "$thsch" schedule-add 06:30 '__next__' Work >/dev/null 2>&1
assert_eq "schedule-add: stores time and playlist" "06:30" "$(call "$thsch" cfg '.schedules[0].time')"
assert_eq "schedule-add: references the playlist" "Work" "$(call "$thsch" cfg '.schedules[0].playlist')"
assert_eq "schedule-add: uses __next__ for the wallpaper pick" "__next__" "$(call "$thsch" cfg '.schedules[0].pick')"
mkdir -p "$thsch/.config/omarchy/backgrounds"
printf 'jpg' >"$thsch/.config/omarchy/backgrounds/wall.jpg"
call_cli "$thsch" schedule-add 12:00 "$thsch/.config/omarchy/backgrounds/wall.jpg" >/dev/null 2>&1
assert_eq "schedule-add: supports a direct wallpaper" "$thsch/.config/omarchy/backgrounds/wall.jpg" "$(call "$thsch" cfg '.schedules[1].pick')"
call_cli "$thsch" schedule-remove 06:30 '__next__' >/dev/null 2>&1
assert_eq "schedule-remove: removes one schedule" "1" "$(call "$thsch" cfg '.schedules | length')"
call_cli "$thsch" playlist-delete Work >/dev/null 2>&1
assert_eq "playlist-delete: removes the playlist" "0" "$(call "$thsch" cfg '.playlists | length')"

# ---- theme colors and distance ----
thc2=$(new_testhome)
mkdir -p "$thc2/.local/state/omarchy/current/theme"
cat >"$thc2/.local/state/omarchy/current/theme/colors.toml" <<'TOML'
accent = "#1D6CFF"
foreground = "#F6F6F6"
blue = "#1D6CFF"
TOML
assert_eq "theme-colors: returns lowercase hex values" "1d6cff,f6f6f6" "$(call "$thc2" theme_colors_json | jq -r 'join(",")')"
assert_eq "color-distance: identical colors are zero" "0" "$(call "$thc2" color_distance '#1D6CFF' '1d6cff')"
assert_eq "color-distance: red vs blue is positive" "true" "$(call "$thc2" color_distance '#ff0000' '#0000ff' | grep -q '^[1-9]' && echo true || echo false)"
assert_eq "color-distance: malformed hex returns the sentinel" "999999" "$(call "$thc2" color_distance 'zzz' '#ffffff')"

# ---- results cache save/clear ----
thcache=$(new_testhome)
env_payload='{"items":[{"key":"/tmp/x.jpg"}],"total":1,"page":1,"pageSize":50,"hasMore":false,"query":"mountains"}'
scall "$thcache" save_results_cache wallhaven "$env_payload" mountains >/dev/null 2>&1
assert_eq "save_results_cache: stores the query" "mountains" "$(scall "$thcache" cached_results_json wallhaven | jq -r '.query')"
assert_eq "save_results_cache: returns the envelope total" "1" "$(scall "$thcache" cached_results_json wallhaven | jq -r '.total')"

# ---- hotkey rewriting ----
thk=$(new_testhome)
mkdir -p "$thk/.config/hypr"
cat >"$thk/.config/hypr/bindings.lua" <<'LUA'
o.bind("SUPER + SHIFT + W", "Wallarchy", "omarchy-shell shell toggle co.klair.wallarchy '{}'")
o.bind("SUPER + ALT + W", "Wallpaper Picker", "omarchy-shell shell summon io.github.sebas200702.wallhub \"{}\"")
LUA
call "$thk" hotkey_set open 'SUPER + SHIFT + W' >/dev/null 2>&1
assert_eq "hotkey_set open: adds a WallHub toggle binding" "true" "$(grep -q 'io.github.pansiluchethiya.wallhub.*SUPER + SHIFT + W\|SUPER + SHIFT + W.*io.github.pansiluchethiya.wallhub' "$thk/.config/hypr/bindings.lua" && echo true || echo false)"
assert_rc "hotkey_set: rejects an invalid combo" 1 "$(call_rc "$thk" hotkey_set open 'not a combo'; echo $?)"

# ---- removed Steam/Workshop providers ----
assert_eq "providers/steam.sh and providers/workshop.sh are gone" "" "$(ls "$SCRIPT_DIR/providers"/steam.sh "$SCRIPT_DIR/providers/workshop.sh" 2>/dev/null || true)"
assert_eq "README does not advertise Steam Workshop" "" "$(grep -ri 'steam workshop' "$SCRIPT_DIR/README.md" "$SCRIPT_DIR/PRODUCT.md" 2>/dev/null || true)"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
