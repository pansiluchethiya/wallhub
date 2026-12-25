#!/bin/bash
# Custom JSON endpoints for WallHub for Omarchy.
#
# Configure in Settings (.customEndpoints[]):
#   {
#     "name": "My source",
#     "url": "https://api.example.com/search?q={query}&page={page}",   (or omit query/page placeholders)
#     "apiKey": "", "apiKeyHeader": "Authorization", "apiKeyPrefix": "Bearer ",
#     "itemsPath": ".results", "idField": "id", "titleField": "title",
#     "imageField": "url", "thumbField": "thumb", "pageUrlField": "page_url",
#     "queryParam": "q", "pageParam": "page", "pageSize": 20
#   }
# "{query}" / "{page}" in the URL are replaced; when absent the query/page are
# appended as query parameters. itemsPath is a jq path (e.g. ".results" or
# ".data.items"). Field names are jq field names relative to each item.
# Requires: curl, jq.

# custom_endpoint_count — number of configured custom endpoints.
custom_endpoint_count() {
  jq '(.customEndpoints // []) | length' "$user_config" 2>/dev/null || printf '0'
}

# custom_endpoint_json <index> — validated endpoint object or empty.
custom_endpoint_json() {
  local idx="${1:-0}"
  [[ $idx =~ ^[0-9]+$ ]] || return 1
  jq -c --argjson i "$idx" '.customEndpoints[$i]? // empty | select(type == "object" and (.url | type) == "string")' "$user_config" 2>/dev/null
}

# custom_endpoint_names_json — [{index, name}] for the panel's source picker.
custom_endpoint_names_json() {
  jq -c '[(.customEndpoints // []) | to_entries[] | select(.value.url | type == "string") | {index: .key, name: (.value.name // ("Custom " + ((.key + 1) | tostring)))}]' "$user_config" 2>/dev/null || printf '[]'
}

# custom_url_encode <string>
custom_url_encode() { printf '%s' "$1" | jq -sRr @uri; }

# custom_build_url <endpoint-json> <query> <page> — resolves the request URL.
custom_build_url() {
  local ep="$1" query="$2" page="${3:-1}" url qparam pparam qenc
  url=$(printf '%s' "$ep" | jq -r '.url')
  qparam=$(printf '%s' "$ep" | jq -r '.queryParam // "q"')
  pparam=$(printf '%s' "$ep" | jq -r '.pageParam // "page"')
  qenc=$(custom_url_encode "$query")
  if [[ $url == *"{query}"* || $url == *"{page}"* ]]; then
    url="${url//\{query\}/$qenc}"
    url="${url//\{page\}/$page}"
  else
    if [[ $url == *\?* ]]; then url+="&"; else url+="?"; fi
    url+="${qparam}=${qenc}&${pparam}=${page}"
  fi
  printf '%s' "$url"
}

# custom_search <index> <query> <page> — TSV rows: id \t title \t page_url \t thumb \t full
custom_search() {
  local idx="$1" query="$2" page="${3:-1}" ep url key hdr prefix resp items_filter
  ep=$(custom_endpoint_json "$idx") || { echo "custom: endpoint $idx not configured" >&2; return 1; }
  url=$(custom_build_url "$ep" "$query" "$page")
  case "$url" in https://*) ;; *) echo "custom: endpoint URL must be https" >&2; return 1 ;; esac
  local -a hdrs=()
  key=$(printf '%s' "$ep" | jq -r '.apiKey // ""')
  if [[ -n $key ]]; then
    hdr=$(printf '%s' "$ep" | jq -r '.apiKeyHeader // "Authorization"')
    prefix=$(printf '%s' "$ep" | jq -r '.apiKeyPrefix // "Bearer "')
    case "$hdr" in *$'\n'*|*$'\r'*|"") hdr="Authorization" ;; esac
    key=${key//$'\n'/}; key=${key//$'\r'/}
    hdrs+=(-H "${hdr}: ${prefix}${key}")
  fi
  resp=$(curl -sS --proto '=https' --max-redirs 2 -m 25 -A "omarchy-wallhub/1.0" "${hdrs[@]}" "$url") || return 1
  local items_path
  items_path=$(printf '%s' "$ep" | jq -r '.itemsPath // ".items"')
  # Build a jq expression from the configured path — only simple .key paths
  # are accepted so no arbitrary code ever reaches jq.
  if [[ ! $items_path =~ ^\.[A-Za-z0-9_.-]+$ ]]; then
    echo "custom: itemsPath must look like .results or .data.items" >&2; return 1
  fi
  printf '%s' "$resp" | jq -e "${items_path} | type == \"array\"" >/dev/null 2>&1 \
    || { echo "custom: response has no array at $items_path" >&2; return 1; }
  local idf tf imf thf pf
  idf=$(printf '%s' "$ep" | jq -r '.idField // "id"')
  tf=$(printf '%s' "$ep" | jq -r '.titleField // "title"')
  imf=$(printf '%s' "$ep" | jq -r '.imageField // "url"')
  thf=$(printf '%s' "$ep" | jq -r '.thumbField // .imageField // "thumb"')
  pf=$(printf '%s' "$ep" | jq -r '.pageUrlField // "page_url"')
  local fields="$idf $tf $pf $thf $imf"
  local f
  for f in $fields; do
    [[ $f =~ ^[A-Za-z0-9_.-]+$ ]] || { echo "custom: invalid field name in endpoint config" >&2; return 1; }
  done
  printf '%s' "$resp" | jq -r --arg ip "$items_path" --arg idf "$idf" --arg tf "$tf" --arg imf "$imf" --arg thf "$thf" --arg pf "$pf" '
    def fld($n): if ($n | contains(".")) then ($n | split(".")) as $p | getpath($p | map(if test("^[0-9]+$") then tonumber else . end)) else .[$n] end;
    (getpath($ip | ltrimstr(".") | split(".")) // [])[]
    | [ ((fld($idf) // "") | tostring | gsub("[\\t\\n\\r]"; " ")),
        ((fld($tf) // "") | tostring | gsub("[\\t\\n\\r]"; " ")),
        ((fld($pf) // "") | tostring),
        ((fld($thf) // "") | tostring),
        ((fld($imf) // "") | tostring)
      ] | @tsv' 2>/dev/null
}
