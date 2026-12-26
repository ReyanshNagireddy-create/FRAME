# Architecture

FRAME is one iOS app target, one test target and a small Supabase backend. This page explains how the
pieces fit. Three parts have their own pages: [recommendations](RECOMMENDATIONS.md),
[the 3D cinema](CINEMA.md) and [FRILLION Daily](FRILLION.md).

## Source layout

| Folder | Contents |
|---|---|
| `FRAME/App` | Entry point, `AppFeature` (the root reducer), tab shell, orientation control |
| `FRAME/Features` | Reducers: state, actions and logic for each screen |
| `FRAME/Views`, `FRAME/Components` | Screens and shared views |
| `FRAME/Core` | Design system (color, type, spacing, motion) and utilities |
| `FRAME/Models` | Plain value types: titles, people, releases, seats, predictions |
| `FRAME/Services` | Everything outside the reducers: catalog, trailers, playback, intelligence, accounts |
| `FRAME/Frillion` | FRILLION Daily, self-contained: game, Metal stage, sound, bundled films |
| `FRAME/PreviewFixtures` | Sample data for previews and tests. Release builds don't compile it |
| `FRAMETests`, `TestSnapshots` | Tests and their reference images |
| `supabase` | Edge Functions, database migrations, function settings |
| `tools` | Scripts that generated bundled assets and test media |

## State

`AppFeature` composes five tabs: Discover, Upcoming, Search, Frillion and Profile. Each screen is a reducer
built with [The Composable Architecture](https://github.com/pointfreeco/swift-composable-architecture)
(TCA). Views send actions, reducers change state and return effects, and nothing else mutates state.

Anything a reducer can't compute by itself is a dependency with a live and a test implementation: the
catalog, trailer look-ups, playback checks, notifications, the clock, the calendar. `TestStore` tests
replace them and assert every state change.

## Data on the device

| Data | Where | Notes |
|---|---|---|
| Watchlist, favorites, ratings, history, followed people, taste | JSON files through TCA's `@Shared(.fileStorage)` | Written whenever they change |
| FRAME Intelligence records | JSON, per profile | Traits, feedback, predictions, Aftertaste |
| FRILLION reels | JSON, one file per profile | Saved after every move, so a game resumes exactly |
| Catalog responses | `ResponseCache`, on disk | 40 MB, at most 14 days |
| Artwork | Kingfisher | 150 MB in memory, 500 MB on disk, 30 days |
| Trailer look-ups | Small JSON cache | 3 days |

Recent searches are held in memory only, and search responses are never written to disk.

## Networking

```mermaid
sequenceDiagram
    participant R as Reducer
    participant C as CatalogClient
    participant K as ResponseCache
    participant E as Edge Function
    participant T as TMDB
    R->>C: details(movie)
    C->>K: data(for: key)
    alt fresh copy
        K-->>C: saved response
    else out of date or missing
        K->>E: GET /catalog/movie/15 (publishable key)
        E->>E: check key, rate limit, route, parameters
        E->>T: GET /3/movie/15 (server-side token)
        T-->>E: JSON
        E-->>K: JSON
        K-->>C: new response
    end
    C-->>R: Title and details
```

**Client.** `CatalogTransport` sends requests through the Supabase SDK. `ResponseCache` is an actor that shares
one request between identical callers, reuses responses until their time-to-live passes (10 minutes for
search, 30 for trending, 1 hour for lists, 6 hours for details), and falls back to a saved copy when the
catalog can't be reached. `TMDBMapper` turns the provider's JSON into FRAME's own models, so nothing else in
the app depends on TMDB's format.

**Edge Function `catalog`.** The only route from the app to TMDB. It:

- accepts `GET` with the project's publishable key;
- forwards only listed paths, and rejects any parameter that isn't listed or doesn't match its expected shape;
- limits each caller to 240 requests a minute per function instance;
- always excludes adult content from search and discovery;
- adds the TMDB token on the server, and never logs or returns it.

**Direct requests.** Artwork comes from TMDB's image CDN. Trailer look-ups go to the public Wikidata and
Wikimedia Commons APIs. YouTube trailers load YouTube's embedded player in a web view.

## Accounts

Version 1.0 uses local profiles, set by `FRAMEAccountProvider = local` in `Config/Info.plist`. No sign-in is
needed and nothing is uploaded.

The code for email accounts and sync is in the repository but switched off: `SupabaseAccounts`,
`LibrarySyncClient`, the `delete-account` function and three migrations. In that design the backend stores
only TMDB ids, ratings and preferences. Every table has row level security, so a signed-in viewer can reach
only their own rows. This path hasn't been released and should be tested before it is turned on.

## Loading, empty and failed states

Every catalog screen has a skeleton while loading, an empty state, and an error state with a retry. When a
saved copy stands in for a live response, the screen says so. On Discover, one failed row is left out
instead of failing the page.

## Accessibility

Screens support Dynamic Type, with snapshots at accessibility sizes for the title page. Controls carry VoiceOver
labels, and custom-drawn views such as the seat map and the 3D cinema expose their own elements. With Reduce
Motion on, parallax, reactive cinema lighting and FRILLION's larger movements are reduced.
