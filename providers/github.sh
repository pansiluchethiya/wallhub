#!/bin/bash
# GitHub repository image source for WallHub for Omarchy.
#
# Scans configured repositories (config: .github.repos[] = {repo, branch, path})
# with the Git Trees API, lists image files under each repo's path prefix
# (default "/" = whole repo), and serves them as online results. Applying a
# result downloads the raw file with attribution. Public repos need no token;
# .github.token enables private repos and higher rate limits.
# Requires: curl, jq, base64, md5sum.

github_token() {
  local t
  t=$(cfg '.github.token' '')
  [[ -n $t ]] || t="${GITHUB_TOKEN:-}"
  printf '%s' "$t"
}

# github_api_get <api-path-with-query> — GET https://api.github.com<path>.
github_api_get() {
  local path="$1" token base
  base=$(gh_api_base)
  token=$(github_token)
  if [[ -n $token ]]; then
    curl -sS --proto '=https' --max-redirs 2 -m 25 -A "omarchy-wallhub/1.0" \
      -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" \
      -H "X-GitHub-Api-Version: 2022-11-28" "${base}${path}"
  else
    curl -sS --proto '=https' --max-redirs 2 -m 25 -A "omarchy-wallhub/1.0" \
      -H "Accept: application/vnd.github+json" \
      -H "X-GitHub-Api-Version: 2022-11-28" "${base}${path}"
  fi
}

# github_repo_fields <repo-entry-json> — normalizes one configured repo entry
# to TSV: repo \t branch \t path. Only owner/repo shapes are accepted.
github_repo_fields() {
  printf '%s' "$1" | jq -r '
    (.repo // .url // "") as $r
    | ($r | sub("^https?://github\\.com/"; "") | sub("\\.git$"; "") | sub("/+$"; "")) as $repo
    | ($repo | test("^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$")) as $ok
    | select($ok)
    | [ $repo,
        ((.branch // "") | tostring | if test("^[A-Za-z0-9_./-]{1,100}$") then . else "-" end),
        ((.path // "/") | tostring | if test("^[A-Za-z0-9_./ -]{0,200}$") then (if . == "" then "/" else . end) else "/" end)
      ] | @tsv' 2>/dev/null
}

# github_is_image_path <path> — supported still-image extensions only
# (GitHub repos are scanned for images; videos are not part of this source).
github_is_image_path() {
  local ext="${1##*.}"
  ext="${ext,,}"
  case "$ext" in jpg|jpeg|png|gif|webp|bmp) return 0 ;; esac
  return 1
}

# github_tree_entries <repo> <branch> — prints one JSON blob per tree line:
# {path,size}. Fails when the API answers with an error object.
github_tree_entries() {
  local repo="$1" branch="$2" resp
  resp=$(github_api_get "/repos/${repo}/git/trees/${branch}?recursive=1") || return 1
  printf '%s' "$resp" | jq -e '.tree | type == "array"' >/dev/null 2>&1 || return 1
  printf '%s' "$resp" | jq -c '.tree[]? | select(.type == "blob") | {path: .path, size: (.size // 0)}'
}

# github_repo_default_branch <repo> — branch name or empty on failure.
github_repo_default_branch() {
  local repo="$1" resp
  resp=$(github_api_get "/repos/${repo}") || return 1
  printf '%s' "$resp" | jq -er '.default_branch | select(test("^[A-Za-z0-9_./-]{1,100}$"))' 2>/dev/null
}

# github_scan_rows <query> — scans every configured repo and writes candidate
# TSV rows to stdout: relpath \t repo \t branch \t path \t size. Only files
# under the repo's configured path prefix, matching the query words in the
# path, are emitted. Caps at 2000 entries per repo (warns on stderr).
github_scan_rows() {
  local query="${1:-}" tmp ql repo line branch path prefix entry
  ql=$(printf '%s' "$query" | tr '[:upper:]' '[:lower:]')
  tmp=$(mktemp) || return 1
  # shellcheck disable=SC2064
  trap "rm -f '$tmp'" RETURN
  # Resolve the configured entries first (tabs are whitespace for IFS, so
  # github_repo_fields uses "-" for an empty branch: never let an empty
  # field shift the following columns left).
  local -a fields=()
  while IFS= read -r entry; do
    line=$(github_repo_fields "$entry")
    [[ -n $line ]] && fields+=("$line")
  done < <(jq -c '.github.repos[]? // empty' "$user_config" 2>/dev/null)
  if (( ${#fields[@]} == 0 )); then
    echo "github: no repositories configured (Settings → Online sources → GitHub repos)" >&2
    return 0
  fi
  for line in "${fields[@]}"; do
    IFS=$'\t' read -r repo branch path <<<"$line"
    [[ -n $repo ]] || continue
    [[ $branch == "-" ]] && branch=""
    if [[ -z $branch ]]; then
      branch=$(github_repo_default_branch "$repo" 2>/dev/null) || { echo "github: cannot resolve $repo (check repo name/token)" >&2; continue; }
    fi
    prefix="${path#/}"; prefix="${prefix%/}"
    [[ $prefix == "/" ]] && prefix=""
    github_tree_entries "$repo" "$branch" >"$tmp" || { echo "github: could not list tree for $repo@$branch" >&2; continue; }
    jq -r --arg prefix "$prefix" --arg q "$ql" --arg repo "$repo" --arg branch "$branch" '
      ($q | split(" ") | map(select(length > 0))) as $words
      | select(
          ($prefix == "" or (.path | startswith($prefix + "/") or .path == $prefix))
          and (.path | test("\\.(jpg|jpeg|png|gif|webp|bmp)$"; "i"))
          and ((.size // 0) <= 15728640)
          and ((.path | ascii_downcase) as $p | all($words[]; . as $w | ($p | contains($w))))
        )
      | [.path, $repo, $branch, .path, (.size | tostring)] | @tsv' "$tmp" 2>/dev/null || true
  done | head -n 2000
  return 0
}

# github_raw_url <repo> <branch> <path> — raw file URL (path segments encoded).
github_raw_url() {
  local repo="$1" branch="$2" path="$3" enc
  enc=$(printf '%s' "$path" | jq -sRr '@uri' | sed 's/%2F/\//g')
  printf '%s/%s/%s/%s' "$(gh_raw_base)" "$repo" "$(printf '%s' "$branch" | jq -sRr @uri)" "$enc"
}

# github_blob_url <repo> <branch> <path> — human page URL for attribution.
github_blob_url() {
  local repo="$1" branch="$2" path="$3" enc
  enc=$(printf '%s' "$path" | jq -sRr '@uri' | sed 's/%2F/\//g')
  printf 'https://github.com/%s/blob/%s/%s' "$repo" "$(printf '%s' "$branch" | jq -sRr @uri)" "$enc"
}

# github_download <url> <dest> <max_bytes> — download raw image with size check.
github_download() {
  direct_download "$1" "$2" "${3:-52428800}" "github" && return 0
  return 1
}
