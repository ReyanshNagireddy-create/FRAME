// FRAME catalog proxy.
//
// The iOS app never holds the TMDB credential. It calls this function with the project's
// publishable key in the `apikey` header (checked below; platform JWT verification is off so the
// catalog works before a viewer has a session). The function forwards an allow-listed subset of
// TMDB API requests with the server-side token, rate-limits each caller, and passes responses
// through unchanged — TMDB stays the source of truth. Responses are cached briefly in memory,
// well inside TMDB's six-month limit.
//
// Request shape: GET /functions/v1/catalog/<tmdb path>?<allow-listed params>
//   e.g. /functions/v1/catalog/search/multi?query=heat&page=1

import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const TMDB_BASE = "https://api.themoviedb.org/3";
const UPSTREAM_TIMEOUT_MS = 8_000;
const MAX_CACHE_ENTRIES = 500;

type Validator = (value: string) => boolean;

const pattern = (regex: RegExp): Validator => (value) => regex.test(value);
const intRange = (min: number, max: number): Validator => (value) => {
  if (!/^\d{1,6}$/.test(value)) return false;
  const n = Number(value);
  return n >= min && n <= max;
};
const decimal: Validator = pattern(/^\d{1,5}(\.\d{1,2})?$/);
const isoDate: Validator = pattern(/^\d{4}-\d{2}-\d{2}$/);
const idList: Validator = pattern(/^[0-9]+([,|][0-9]+){0,19}$/);

const APPENDABLE = new Set([
  "credits", "aggregate_credits", "videos", "similar", "recommendations",
  "release_dates", "content_ratings", "external_ids", "combined_credits",
]);

const SORTS = new Set([
  "popularity.desc", "popularity.asc", "vote_average.desc", "vote_count.desc",
  "primary_release_date.desc", "primary_release_date.asc", "first_air_date.desc",
  "first_air_date.asc", "revenue.desc",
]);

/** Every query parameter the app may send, with the shape its value must have. */
const PARAMS: Record<string, Validator> = {
  query: (v) => v.trim().length > 0 && v.length <= 120,
  page: intRange(1, 500),
  language: pattern(/^[a-z]{2}(-[A-Z]{2})?$/),
  region: pattern(/^[A-Z]{2}$/),
  watch_region: pattern(/^[A-Z]{2}$/),
  year: intRange(1870, 2100),
  primary_release_year: intRange(1870, 2100),
  first_air_date_year: intRange(1870, 2100),
  append_to_response: (v) => v.split(",").every((part) => APPENDABLE.has(part)),
  sort_by: (v) => SORTS.has(v),
  with_genres: idList,
  without_genres: idList,
  with_people: idList,
  with_cast: idList,
  with_crew: idList,
  with_original_language: pattern(/^[a-z]{2}(\|[a-z]{2}){0,9}$/),
  with_release_type: pattern(/^[1-6]([|,][1-6]){0,5}$/),
  "vote_count.gte": intRange(0, 10_000_000),
  "vote_count.lte": intRange(0, 10_000_000),
  "vote_average.gte": decimal,
  "vote_average.lte": decimal,
  "with_runtime.gte": intRange(0, 1000),
  "primary_release_date.gte": isoDate,
  "primary_release_date.lte": isoDate,
  "release_date.gte": isoDate,
  "release_date.lte": isoDate,
  "first_air_date.gte": isoDate,
  "first_air_date.lte": isoDate,
};

interface Route {
  path: RegExp;
  /** Seconds a response may be reused. */
  ttl: number;
  params: string[];
  /** Adult content is always excluded. */
  forcesSafeSearch?: boolean;
}

const LIST = ["page", "language", "region"];
const DISCOVER = [
  ...LIST, "sort_by", "with_genres", "without_genres", "with_people", "with_cast", "with_crew",
  "with_original_language", "with_release_type", "vote_count.gte", "vote_count.lte",
  "vote_average.gte", "vote_average.lte", "with_runtime.gte", "primary_release_date.gte",
  "primary_release_date.lte", "release_date.gte", "release_date.lte", "first_air_date.gte",
  "first_air_date.lte", "watch_region",
];

const ROUTES: Route[] = [
  {
    path: /^\/search\/(multi|movie|tv|person)$/,
    ttl: 600,
    params: ["query", "page", "language", "region", "year", "primary_release_year", "first_air_date_year"],
    forcesSafeSearch: true,
  },
  { path: /^\/trending\/(all|movie|tv|person)\/(day|week)$/, ttl: 1_800, params: ["page", "language"] },
  { path: /^\/movie\/(popular|top_rated|now_playing|upcoming)$/, ttl: 3_600, params: LIST },
  { path: /^\/tv\/(popular|top_rated|on_the_air|airing_today)$/, ttl: 3_600, params: LIST },
  { path: /^\/discover\/(movie|tv)$/, ttl: 3_600, params: DISCOVER, forcesSafeSearch: true },
  { path: /^\/(movie|tv)\/\d{1,10}$/, ttl: 21_600, params: ["language", "append_to_response"] },
  { path: /^\/(movie|tv)\/\d{1,10}\/(recommendations|similar)$/, ttl: 21_600, params: ["page", "language"] },
  { path: /^\/tv\/\d{1,10}\/season\/\d{1,4}$/, ttl: 21_600, params: ["language", "append_to_response"] },
  { path: /^\/person\/\d{1,10}$/, ttl: 21_600, params: ["language", "append_to_response"] },
  { path: /^\/person\/\d{1,10}\/(movie_credits|tv_credits|combined_credits)$/, ttl: 21_600, params: ["language"] },
  { path: /^\/genre\/(movie|tv)\/list$/, ttl: 86_400, params: ["language"] },
];

const cache = new Map<string, { expires: number; status: number; body: string }>();

// ---------------------------------------------------------------------------------------------
// Caller checks

/** Publishable keys of this project. Both the new and legacy forms are accepted. */
function allowedKeys(): Set<string> {
  const keys = new Set<string>();
  const raw = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  if (raw) {
    try {
      const parsed = JSON.parse(raw);
      for (const value of Object.values(parsed)) {
        if (typeof value === "string" && value.length > 0) keys.add(value);
      }
    } catch (_error) {
      // Ignore a malformed value; the legacy key below still applies.
    }
  }
  const legacy = Deno.env.get("SUPABASE_ANON_KEY");
  if (legacy) keys.add(legacy);
  return keys;
}

const ALLOWED_KEYS = allowedKeys();

const RATE_WINDOW_MS = 60_000;
const RATE_LIMIT = 240;
const rateBuckets = new Map<string, { windowStart: number; count: number }>();

/** A simple per-caller limit (per function instance) that stops runaway clients. */
function isRateLimited(caller: string): boolean {
  const now = Date.now();
  const bucket = rateBuckets.get(caller);
  if (!bucket || now - bucket.windowStart > RATE_WINDOW_MS) {
    if (rateBuckets.size > 5_000) rateBuckets.clear();
    rateBuckets.set(caller, { windowStart: now, count: 1 });
    return false;
  }
  bucket.count += 1;
  return bucket.count > RATE_LIMIT;
}

function json(status: number, body: unknown, extraHeaders: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", ...extraHeaders },
  });
}

function remember(key: string, status: number, body: string, ttl: number) {
  if (cache.size >= MAX_CACHE_ENTRIES) {
    const oldest = cache.keys().next().value;
    if (oldest !== undefined) cache.delete(oldest);
  }
  cache.set(key, { expires: Date.now() + ttl * 1000, status, body });
}

/**
 * The TMDB credential from the function's secrets. `TMDB_ACCESS_TOKEN` (the "API Read Access
 * Token", sent as a bearer token) is the name in use; `TMDB_READ_ACCESS_TOKEN` and `TMDB_API_KEY`
 * are also accepted. A 32-character v3 "API Key" is sent as the `api_key` parameter instead.
 * Surrounding quotes, whitespace and a pasted "Bearer " prefix are ignored. The value itself is
 * never logged or returned.
 */
function tmdbCredential(): { format: "bearer" | "apiKey"; value: string } | null {
  const raw = Deno.env.get("TMDB_ACCESS_TOKEN") ?? Deno.env.get("TMDB_READ_ACCESS_TOKEN") ??
    Deno.env.get("TMDB_API_KEY");
  if (!raw) return null;
  const value = raw.trim().replace(/^["']+|["']+$/g, "").replace(/^Bearer\s+/i, "").trim();
  if (value.length === 0) return null;
  return /^[0-9a-f]{32}$/i.test(value) ? { format: "apiKey", value } : { format: "bearer", value };
}

Deno.serve(async (req: Request) => {
  if (req.method !== "GET") {
    return json(405, { error: "method_not_allowed" }, { Allow: "GET" });
  }

  const apiKey = req.headers.get("apikey") ?? "";
  if (ALLOWED_KEYS.size === 0 || !ALLOWED_KEYS.has(apiKey)) {
    return json(401, { error: "invalid_api_key" });
  }

  const caller = req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() || "unknown";
  if (isRateLimited(caller)) {
    return json(429, { error: "rate_limited" }, { "Retry-After": "30" });
  }

  const credential = tmdbCredential();
  if (!credential) {
    return json(503, { error: "catalog_not_configured", message: "The catalog provider credential is not set." });
  }

  const url = new URL(req.url);
  // The platform routes /functions/v1/catalog/<path> here; keep only <path>.
  const marker = url.pathname.indexOf("/catalog");
  const path = marker >= 0 ? url.pathname.slice(marker + "/catalog".length) : url.pathname;

  const route = ROUTES.find((candidate) => candidate.path.test(path));
  if (!route) {
    return json(404, { error: "unsupported_path" });
  }

  const upstreamQuery = new URLSearchParams();
  for (const [name, value] of url.searchParams) {
    const validate = PARAMS[name];
    if (!route.params.includes(name) || !validate || !validate(value)) {
      return json(400, { error: "invalid_parameter", parameter: name });
    }
    upstreamQuery.set(name, value);
  }
  if (route.forcesSafeSearch) upstreamQuery.set("include_adult", "false");
  upstreamQuery.sort();

  const cacheKey = `${path}?${upstreamQuery}`;
  const cached = cache.get(cacheKey);
  if (cached && cached.expires > Date.now()) {
    return new Response(cached.body, {
      status: cached.status,
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": `private, max-age=${route.ttl}`,
        "X-Frame-Cache": "hit",
      },
    });
  }

  // The credential never enters the cache key.
  const upstreamParams = new URLSearchParams(upstreamQuery);
  const headers: Record<string, string> = { Accept: "application/json" };
  if (credential.format === "apiKey") {
    upstreamParams.set("api_key", credential.value);
  } else {
    headers.Authorization = `Bearer ${credential.value}`;
  }

  let upstream: Response;
  try {
    upstream = await fetch(`${TMDB_BASE}${path}?${upstreamParams}`, {
      headers,
      signal: AbortSignal.timeout(UPSTREAM_TIMEOUT_MS),
    });
  } catch (_error) {
    return json(504, { error: "catalog_timeout" });
  }

  const body = await upstream.text();

  if (upstream.ok) {
    remember(cacheKey, upstream.status, body, route.ttl);
    return new Response(body, {
      status: 200,
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": `private, max-age=${route.ttl}`,
        "X-Frame-Cache": "miss",
      },
    });
  }

  switch (upstream.status) {
    case 404:
      return json(404, { error: "not_found" });
    case 401:
    case 403:
      // Only the credential's format and length are logged, never its value.
      console.error("TMDB rejected the server credential", upstream.status, credential.format, credential.value.length);
      return json(502, { error: "catalog_auth_failed" });
    case 429:
      return json(503, { error: "rate_limited" }, { "Retry-After": upstream.headers.get("Retry-After") ?? "2" });
    default:
      console.error("TMDB error", upstream.status);
      return json(502, { error: "catalog_unavailable", status: upstream.status });
  }
});
