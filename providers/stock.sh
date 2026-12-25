#!/bin/bash
# Stock photo APIs for WallHub for Omarchy: Unsplash, Pexels, Pixabay.
# Each provider is disabled until its API key is saved in Settings
# (.unsplash.apiKey, .pexels.apiKey, .pixabay.apiKey). Base URLs can be
# overridden via .endpoints.<provider> (stock_base in the main script).
#
# stock_search <unsplash|pexels|pixabay> <query> <page> <per_page>
# stdout TSV: id \t title \t page_url \t thumb_url \t full_url
# stderr: "META total=<n> ..." when the API reports a total.
# Requires: curl, jq.

stock_api_key() {
  local name="$1"
  cfg ".${name}.apiKey" ''
}

# stock_key_configured <provider> — rc 0 when a non-empty API key is set.
stock_key_configured() {
  local name="$1" key
  key=$(stock_api_key "$name")
  [[ -n $key ]]
}

# stock_search_unsplash <query> <page> <per_page>
stock_search_unsplash() {
  local query="$1" page="${2:-1}" per_page="${3:-20}" key base resp
  key=$(stock_api_key unsplash); [[ -n $key ]] || { echo "unsplash: missing API key" >&2; return 1; }
  base=$(stock_base unsplash)
  resp=$(curl -sS --proto '=https' --max-redirs 2 -m 20 -A "omarchy-wallhub/1.0" \
    -H "Authorization: Client-ID $key" \
    "${base}/search/photos?query=$(printf '%s' "$query" | jq -sRr @uri)&page=${page}&per_page=${per_page}") || return 1
  printf '%s' "$resp" | jq -e '.results | type == "array"' >/dev/null 2>&1 || { echo "unsplash: unexpected API response" >&2; return 1; }
  local total
  total=$(printf '%s' "$resp" | jq -r '.total // empty' 2>/dev/null)
  [[ -n $total ]] && printf 'META total=%s\n' "$total" >&2
  printf '%s' "$resp" | jq -r '
    .results[]?
    | [ ((.id // "") | tostring),
        ((.alt_description // .description // "") | tostring | gsub("[\\t\\n\\r]"; " ")),
        (if .user.username then "https://unsplash.com/@" + (.user.username | tostring) else (.links.html // "https://unsplash.com") end),
        ((.urls.small // .urls.thumb // .urls.regular // "") | tostring),
        ((.urls.full // .urls.regular // "") | tostring)
      ] | @tsv' 2>/dev/null
}

# stock_search_pexels <query> <page> <per_page>
stock_search_pexels() {
  local query="$1" page="${2:-1}" per_page="${3:-20}" key base resp
  key=$(stock_api_key pexels); [[ -n $key ]] || { echo "pexels: missing API key" >&2; return 1; }
  base=$(stock_base pexels)
  resp=$(curl -sS --proto '=https' --max-redirs 2 -m 20 -A "omarchy-wallhub/1.0" \
    -H "Authorization: $key" \
    "${base}/v1/search?query=$(printf '%s' "$query" | jq -sRr @uri)&page=${page}&per_page=${per_page}") || return 1
  printf '%s' "$resp" | jq -e '.photos | type == "array"' >/dev/null 2>&1 || { echo "pexels: unexpected API response" >&2; return 1; }
  local total
  total=$(printf '%s' "$resp" | jq -r '.total_results // empty' 2>/dev/null)
  [[ -n $total ]] && printf 'META total=%s\n' "$total" >&2
  printf '%s' "$resp" | jq -r '
    .photos[]?
    | [ ((.id // "") | tostring),
        ((.alt // "") | tostring | gsub("[\\t\\n\\r]"; " ")),
        ((.url // "https://www.pexels.com") | tostring),
        ((.src.medium // .src.large // "") | tostring),
        ((.src.original // .src.large2x // .src.large // "") | tostring)
      ] | @tsv' 2>/dev/null
}

# stock_search_pixabay <query> <page> <per_page>
stock_search_pixabay() {
  local query="$1" page="${2:-1}" per_page="${3:-20}" key base resp
  key=$(stock_api_key pixabay); [[ -n $key ]] || { echo "pixabay: missing API key" >&2; return 1; }
  base=$(stock_base pixabay)
  resp=$(curl -sS --proto '=https' --max-redirs 2 -m 20 -A "omarchy-wallhub/1.0" \
    "${base}/api/?key=$(printf '%s' "$key" | jq -sRr @uri)&q=$(printf '%s' "$query" | jq -sRr @uri)&image_type=photo&safesearch=true&page=${page}&per_page=${per_page}") || return 1
  printf '%s' "$resp" | jq -e '.hits | type == "array"' >/dev/null 2>&1 || { echo "pixabay: unexpected API response" >&2; return 1; }
  local total
  total=$(printf '%s' "$resp" | jq -r '.totalHits // empty' 2>/dev/null)
  [[ -n $total ]] && printf 'META total=%s\n' "$total" >&2
  printf '%s' "$resp" | jq -r '
    .hits[]?
    | [ ((.id // "") | tostring),
        ((.tags // "") | tostring | gsub("[\\t\\n\\r]"; " ")),
        ((.pageURL // "https://pixabay.com") | tostring),
        ((.webformatURL // .previewURL // "") | tostring),
        ((.largeImageURL // .webformatURL // "") | tostring)
      ] | @tsv' 2>/dev/null
}

# stock_search <provider> <query> <page> <per_page>
stock_search() {
  local provider="$1"
  case "$provider" in
    unsplash) shift; stock_search_unsplash "$@" ;;
    pexels) shift; stock_search_pexels "$@" ;;
    pixabay) shift; stock_search_pixabay "$@" ;;
    *) return 1 ;;
  esac
}
