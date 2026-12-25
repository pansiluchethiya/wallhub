#!/bin/bash
# Scene support for WallHub for Omarchy: local projects with a project.json
# (type scene|web, rendered by linux-wallpaperengine) or a video file, found
# in the library folders — no Steam integration and no login. Sourced by
# wallpaper-engine.sh, which provides cfg, library_search_dirs, apply_file,
# atomic_write, ensure_secure_dir, write_attribution_sidecar, ...

SCENE_ID_RE='^[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}$'

# scene_roots — canonical folders searched for scene projects (the library
# folders, deduped, without symlinks).
scene_roots() {
  local dir
  while IFS= read -r dir; do
    [[ -n $dir && $dir == /* && -d $dir && ! -L $dir ]] || continue
    dir=$(readlink -f "$dir" 2>/dev/null) || continue
    [[ $dir != *$'\t'* && $dir != *$'\n'* ]] && printf '%s\n' "$dir"
  done < <(library_search_dirs) | awk '!seen[$0]++'
}

# scene_item_dir <id> — folder of a scene project by its id (folder name).
scene_item_dir() {
  local id="$1" root d
  [[ $id =~ $SCENE_ID_RE && $id != *".."* ]] || return 1
  while IFS= read -r root; do
    while IFS= read -r d; do
      [[ -n $d ]] || continue
      if [[ $(basename "$d") == "$id" && -f $d/project.json ]]; then printf '%s' "$d"; return 0; fi
    done < <(find -L "$root" -maxdepth 4 -type f -name project.json -printf '%h\n' 2>/dev/null | head -n 400)
  done < <(scene_roots)
  return 1
}

# scene_is_item_dir <path> — true for a canonical scene project dir inside
# a library root (used to validate scene paths coming back from state files).
scene_is_item_dir() {
  local p="$1" root canon
  [[ $p == /* && $p != *..* && $p != *$'\n'* ]] || return 1
  [[ -d $p && ! -L $p && -f $p/project.json ]] || return 1
  canon=$(readlink -f "$p" 2>/dev/null) || return 1
  [[ $canon == "$p" ]] || return 1
  while IFS= read -r root; do
    [[ $p == "$root/"* ]] && return 0
  done < <(scene_roots)
  return 1
}

# lwe_bin — path of linux-wallpaperengine (config .lweBinary wins), or rc 1.
lwe_bin() {
  local b
  b=$(cfg '.lweBinary' '')
  if [[ -n $b ]]; then
    [[ $b == /* && -x $b && ! -d $b ]] && { printf '%s' "$b"; return 0; }
    return 1
  fi
  b=$(command -v linux-wallpaperengine 2>/dev/null) || return 1
  printf '%s' "$b"
}

# scene_item_json <dir> — one panel item from a scene dir's project.json.
# Paths are resolved inside the item dir only (basename of .file/.preview),
# so a crafted project.json cannot point the panel elsewhere.
scene_item_json() {
  local dir="$1" id has_lwe=false cur=""
  id=$(basename "$dir")
  lwe_bin >/dev/null 2>&1 && has_lwe=true
  [[ -s $scene_state ]] && cur=$(<"$scene_state")
  [[ -s $current_state && -z $cur ]] && cur=$(<"$current_state")
  head -c 262144 "$dir/project.json" | jq -c --arg dir "$dir" --arg id "$id" \
    --argjson lwe "$has_lwe" --arg cur "$cur" '
    def base: tostring | split("/") | last;
    ((.type // "scene") | ascii_downcase) as $type
    | ((.file // "") | base) as $file
    | ((.preview // "") | base) as $preview
    | {
        key: ("scene:" + $id),
        sceneId: $id,
        title: ((.title // $id) | tostring | .[0:200]),
        kind: (if $type == "video" then "video" elif $type == "web" then "web" else "scene" end),
        dir: $dir,
        file: (if $file != "" then ($dir + "/" + $file) else null end),
        thumb: (if $preview != "" then ($dir + "/" + $preview) else null end),
        source: "scene",
        attribution: {provider: "scene", title: ((.title // $id) | tostring), sourceUrl: null}
      }
    | .playable = (if .kind == "video" then (.file != null)
                   else $lwe end)
    | .reason = (if .playable then null
                 elif .kind == "scene" or .kind == "web" then "needs-lwe"
                 else "unsupported" end)
    | .current = ($cur == $dir or ($cur | endswith("/sc-" + $id + "." + (($file | split(".") | last) // ""))))
  ' 2>/dev/null
}

# scene_list_json — every scene project in the library as a JSON array.
scene_list_json() {
  local root d
  {
    while IFS= read -r root; do
      while IFS= read -r d; do
        d=${d%/}
        [[ -d $d && ! -L $d && -f $d/project.json ]] || continue
        [[ $(basename "$d") =~ $SCENE_ID_RE ]] || continue
        scene_item_json "$d"
      done < <(find -L "$root" -maxdepth 4 -type f -name project.json -printf '%h\n' 2>/dev/null | head -n 400)
    done < <(scene_roots)
  } | jq -s 'unique_by(.sceneId) | sort_by(.title | ascii_downcase)'
}

# scene_import_video <dir> <file> <id> <title> — links (or copies) the
# project's video into the theme's backgrounds/scenes/ folder so it
# rotates, gets favorited and validated like any other wallpaper.
scene_import_video() {
  local dir="$1" src="$2" id="$3" title="$4" udir sdir ext dest
  [[ -f $src && ! -L $src && $src == "$dir/"* ]] || return 1
  ext="${src##*.}"; ext="${ext,,}"
  [[ $ext =~ ^(mp4|mkv|webm|mov|m4v)$ ]] || return 1
  mapfile -t _dirs < <(theme_dirs)
  udir="${_dirs[1]}"; sdir="$udir/scenes"
  ensure_secure_dir "$sdir" || return 1
  dest="$sdir/sc-$id.$ext"
  if [[ ! -f $dest ]]; then
    ln "$src" "$dest" 2>/dev/null || cp --reflink=auto "$src" "$dest" || return 1
  fi
  write_attribution_sidecar "$dest" "scene" "" "$title" || true
  printf '%s' "$dest"
}

# scene_apply <id> — video projects are imported then applied as files;
# scene and web projects go to linux-wallpaperengine through the service.
scene_apply() {
  local id="$1" dir item kind title file dest poster
  dir=$(scene_item_dir "$id") || { omarchy-notification-send "Scene not found" -t 2000; return 1; }
  item=$(scene_item_json "$dir") || return 1
  kind=$(jq -r '.kind' <<<"$item"); title=$(jq -r '.title' <<<"$item")
  case $kind in
    video)
      file=$(jq -r '.file // empty' <<<"$item")
      dest=$(scene_import_video "$dir" "$file" "$id" "$title") || {
        omarchy-notification-send "Could not import scene video" -t 2500; return 1; }
      apply_file "$dest"
      ;;
    scene|web)
      lwe_bin >/dev/null 2>&1 || {
        omarchy-notification-send "Scenes need linux-wallpaperengine (see WallHub doctor)" -t 3500; return 1; }
      poster=$(jq -r '.thumb // empty' <<<"$item")
      [[ -n $poster ]] && poster=$(picker_thumbnail_for_image "$poster" 2>/dev/null) || poster=""
      apply_scene "$dir" "$poster"
      ;;
    *)
      omarchy-notification-send "Unsupported scene type" -t 2500; return 1 ;;
  esac
}

# apply_scene <dir> [poster] — records the scene and hands it to the
# service; the poster becomes the static background underneath.
apply_scene() {
  local dir="$1" poster="${2:-}" prev
  scene_is_item_dir "$dir" || return 1
  [[ -L "$state_dir" ]] && return 1
  exec 9>"$transition_lock"
  flock -n 9 2>/dev/null || flock 9
  [[ -s $current_state ]] && prev=$(<"$current_state") || prev=""
  [[ -n $prev && -f $prev ]] && push_history "$prev"
  stop_video_ipc
  rm -f "$video_state" "$poster_state"
  atomic_write "$scene_state" "$dir"
  atomic_write "$current_state" "$dir"
  date +%s >"$lastchange_state"
  if [[ -n $poster && -f $poster ]]; then
    atomic_write "$expected_state" "$poster"
    timeout 15 omarchy theme bg set "$poster" || true
  else
    rm -f "$expected_state"
  fi
  play_scene_ipc "$dir" || { clear_scene_state; omarchy-notification-send "Could not start the scene" -t 2500; return 1; }
}

play_scene_ipc() {
  local dir="$1" i
  for i in {1..10}; do
    omarchy-shell -q "$plugin_id" playScene "$dir" >/dev/null 2>&1 && return 0
    sleep 0.05
  done
  return 1
}

# ---- scene properties (linux-wallpaperengine --list-properties) ----

# parse_lwe_properties — stdin: --list-properties text; stdout: JSON array
# of {name, type, label, value, min, max, step, options[{label,value}], color}.
parse_lwe_properties() {
  awk '
    function flush() {
      if (name == "") return
      printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", name, type, label, value, min, max, step, opts, color
      name = ""; type = ""; label = ""; value = ""; min = ""; max = ""; step = ""; opts = ""; color = ""
    }
    function rest(line, prefix) { sub(prefix, "", line); return line }
    /^[A-Za-z0-9_]+ - [a-z]+[[:space:]]*$/ {
      flush(); split($0, p, " - "); name = p[1]; type = p[2]; sub(/[[:space:]]+$/, "", type); inopts = 0; next
    }
    name == "" { next }
    /^[[:space:]]+(Description|Text):/ { label = rest($0, "^[[:space:]]+(Description|Text):[[:space:]]*"); next }
    /^[[:space:]]+Value:/ { value = rest($0, "^[[:space:]]+Value:[[:space:]]*"); sub(/[[:space:]]+$/, "", value); next }
    /^[[:space:]]+(Minimum value|Min):/ { min = rest($0, "^[[:space:]]+(Minimum value|Min):[[:space:]]*"); next }
    /^[[:space:]]+(Maximum value|Max):/ { max = rest($0, "^[[:space:]]+(Maximum value|Max):[[:space:]]*"); next }
    /^[[:space:]]+Step:/ { step = rest($0, "^[[:space:]]+Step:[[:space:]]*"); next }
    /^[[:space:]]*(Pos+ible values|Values):/ { inopts = 1; next }
    /^[[:space:]]+R: / { color = rest($0, "^[[:space:]]+"); next }
    inopts && / -> / { o = rest($0, "^[[:space:]]+"); split(o, q, " -> "); opts = opts (opts == "" ? "" : "|") q[1] "\034" q[2]; next }
    inopts && / = / { o = rest($0, "^[[:space:]]+"); i = index(o, " = "); opts = opts (opts == "" ? "" : "|") substr(o, i + 3) "\034" substr(o, 1, i - 1); next }
    END { flush() }
  ' | jq -R -s '
    def human: gsub("<[^>]*>"; "") | sub("^ui_(editor|browse)_properties_"; "") | gsub("_"; " ")
      | if length > 0 then (.[0:1] | ascii_upcase) + .[1:] else . end;
    [split("\n")[] | select(length > 0) | split("\t") | {
      name: .[0],
      type: (if .[1] == "combo" then "combolist" else .[1] end),
      label: (.[2] | human | if . == "" then null else . end),
      value: (.[3] | if . == "" then null else . end),
      min: (.[4] | tonumber? // null), max: (.[5] | tonumber? // null), step: (.[6] | tonumber? // null),
      options: (.[7] | if . == "" then [] else (split("|") | map(split("\u001c") | {label: .[0], value: .[1]})) end),
      color: (if .[8] != "" then .[8]
              elif .[1] == "color" and .[3] != "" then (.[3] | split(",") | map(gsub(" "; "")) | "R: \(.[0]) G: \(.[1]) B: \(.[2])")
              else null end)
    }]
    | map(if .type == "color" then .value = null else . end)'
}

# scene_properties <id> — scene properties merged with saved overrides.
scene_properties() {
  local id="$1" dir bin out saved
  dir=$(scene_item_dir "$id") || return 1
  bin=$(lwe_bin) || return 1
  out=$(timeout 20 "$bin" --list-properties "$dir" 2>/dev/null) || true
  saved=$(jq -c --arg id "$id" '.sceneProperties[$id] // {}' "$user_config" 2>/dev/null) || saved='{}'
  printf '%s\n' "$out" | parse_lwe_properties \
    | jq -c --argjson saved "$saved" 'map(. + {override: ($saved[.name] // null)})'
}

# scene_prop_set <id> <name> <value> / scene_prop_reset <id> — overrides
# passed as --set-property; values limited to plain numbers/words/colors.
scene_prop_set() {
  local id="$1" name="$2" value="$3"
  [[ $id =~ $SCENE_ID_RE && $name =~ ^[A-Za-z0-9_]{1,64}$ ]] || return 1
  [[ $value =~ ^[A-Za-z0-9_.,\ -]{1,64}$ ]] || return 1
  save_config_filtered '.sceneProperties[$id][$n] = $v' --arg id "$id" --arg n "$name" --arg v "$value"
}

scene_prop_reset() {
  local id="$1"
  [[ $id =~ $SCENE_ID_RE ]] || return 1
  save_config_filtered 'del(.sceneProperties[$id])' --arg id "$id"
}

# ---- doctor ----

# doctor_json — environment checks as [{id, label, status, detail}]
# (status: ok | warn | fail | info).
doctor_json() {
  local rows=() bin assets n scenes svc tool
  add() { rows+=("$(jq -cn --arg id "$1" --arg label "$2" --arg status "$3" --arg detail "$4" \
    '{id:$id, label:$label, status:$status, detail:$detail}')"); }
  for tool in jq curl ffmpeg; do
    if command -v "$tool" >/dev/null 2>&1; then add "dep-$tool" "$tool" ok "$(command -v "$tool")"
    else add "dep-$tool" "$tool" fail "missing — install it with pacman"; fi
  done
  if command -v magick >/dev/null 2>&1; then add dep-magick ImageMagick ok "$(command -v magick)"
  elif command -v convert >/dev/null 2>&1; then add dep-magick ImageMagick ok "$(command -v convert) (legacy)"
  else add dep-magick ImageMagick warn "missing — theme-color matching falls back to ffmpeg"; fi
  if command -v vipsthumbnail >/dev/null 2>&1; then add dep-vips libvips ok "$(command -v vipsthumbnail)"
  else add dep-vips libvips info "optional — thumbnails use ffmpeg/ImageMagick instead"; fi
  if jq empty "$user_config" >/dev/null 2>&1; then add config "Config" ok "$user_config"
  elif [[ -e $user_config ]]; then add config "Config" fail "invalid JSON: $user_config"
  else add config "Config" info "not created yet (defaults in use)"; fi
  svc=$(timeout 5 omarchy-shell "$plugin_id" status 2>/dev/null) || svc=""
  if [[ $svc == \{* ]]; then add service "Service" ok "player running ($(jq -r '.screens | length' <<<"$svc" 2>/dev/null) screens)"
  else add service "Service" fail "not responding — run: omarchy plugin enable $plugin_id"; fi
  n=$(build_playlist 2>/dev/null | wc -l)
  if (( n > 0 )); then add library "Library" ok "$n wallpapers"
  else add library "Library" warn "no wallpapers in ~/.config/omarchy/backgrounds/<theme>/"; fi
  scenes=$(scene_list_json 2>/dev/null | jq '[.[] | select(.kind == "scene" or .kind == "web")] | length' 2>/dev/null || echo 0)
  add scenes "Scene projects" info "$scenes scene/web project(s) in the library folders"
  if bin=$(lwe_bin 2>/dev/null); then
    add lwe "linux-wallpaperengine" ok "$bin"
    assets=$(cfg '.lweAssetsDir' '')
    if [[ -n $assets && -d $assets ]]; then
      add lwe-assets "Wallpaper Engine assets" ok "$assets"
    else
      add lwe-assets "Wallpaper Engine assets" info "optional — set lweAssetsDir if scenes render without assets"
    fi
  elif (( scenes > 0 )); then
    add lwe "linux-wallpaperengine" warn "$scenes scene(s) need it — AUR: linux-wallpaperengine-git"
  else
    add lwe "linux-wallpaperengine" info "optional — only needed for scene and web wallpapers"
  fi
  if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] || pgrep -x Hyprland >/dev/null 2>&1; then add hyprland "Hyprland" ok "running (fullscreen pause available)"
  else add hyprland "Hyprland" info "not detected — fullscreen pause disabled"; fi
  printf '%s\n' "${rows[@]}" | jq -s '.'
}

doctor_text() {
  doctor_json | jq -r '.[] | "\(if .status == "ok" then "✓" elif .status == "fail" then "✗" elif .status == "warn" then "!" else "·" end) \(.label): \(.detail)"'
}
