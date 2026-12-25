# Online sources

WallHub's online gallery uses the same item shape as the local library: `key`, `title`, `thumb`, `kind`, `attribution`, `favorite`, `playable` and provider-specific fields. Applying an online result downloads the full file (or resolves the scene) and writes a `.attribution.json` sidecar next to it.

## Wallhaven

- Search by text, with configurable categories, purity, sorting, minimum resolution and aspect ratio.
- Results are paged 20 at a time; the panel reports totals and supports Load more.
- Wallhaven's API key is optional; without one the public API is used.
- Attribution sidecar includes the provider, page URL and source id.

## MoeWalls

- Live video wallpapers; hover previews fetch a small cached clip, and Apply downloads the full source.
- Supports the provider's preview token/page URL fields and validates generated local paths.
- Results are cached like other online sources.

## GitHub repositories

Each configured repo/branch/path is scanned for image and video files. A GitHub token is optional but enables private repositories and higher API rate limits. `endpoints.githubApi` and `endpoints.githubRaw` can override the API/raw bases. Results carry attribution with the repository, branch and blob URL.

## Unsplash, Pexels, Pixabay

Require the corresponding API key in Settings → Online sources. URL overrides can be set under `endpoints`. Thumbnails are downloaded through the shared worker pool; the full image is downloaded on Apply. These providers are disabled in the UI until a key is present.

## Custom JSON endpoints

A custom endpoint is a JSON object with a URL and optional normalization fields. The panel searches it with the current query and page. Responses must be HTTPS. Common options:

- `itemsPath`: dot path to the array (default `.items`).
- `idField`, `titleField`, `imageField`, `thumbField`, `pageUrlField`: fields inside each item.
- `queryParam`, `pageParam`: query strings appended to the URL.
- `apiKey`, `apiKeyHeader`, `apiKeyPrefix`: optional bearer-style auth.
- `itemsPath`/field names are restricted to safe identifier characters.

Custom endpoints appear as chips named after their `name` and are included in the online provider list. A malformed or unreachable endpoint produces an inline error, not a silently empty gallery.

## Caching and restore

Every successful page-1 search is saved to the results cache under a sanitized provider name. The cache stores the query, timestamp and full envelope. On opening a configured provider, WallHub tries the cache first and shows a “Showing cached results from …” notice; a live search replaces it. TTL and total-size limits are configured under `onlineCacheTtlSeconds` and `onlineCacheMaxBytes`. `online-clear --all` wipes the cache; `online-clear` alone prunes when over budget.

## Attribution and licenses

Online items keep attribution metadata locally. Wallhaven, MoeWalls, GitHub, Unsplash, Pexels and Pixabay content remains subject to their respective terms and licenses. Custom endpoints are responsible for the rights of the content they serve.