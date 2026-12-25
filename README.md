# FRAME

A movie and TV companion for iPhone: a full catalog, recommendations that learn on the device, a
release calendar, a daily film game, and a 3D cinema that plays real trailers.

Built with SwiftUI and The Composable Architecture. iOS 18 or later, iPhone only.

<p>
  <img src="docs/screenshots/discover.png" width="24%" alt="Discover">
  <img src="docs/screenshots/title.png" width="24%" alt="A movie's page">
  <img src="docs/screenshots/cinema.png" width="24%" alt="The 3D cinema">
  <img src="docs/screenshots/frillion.png" width="24%" alt="FRILLION Daily">
</p>

## What it does

- **Discover**: personal rows built from what you save, rate and follow, next to trending, popular,
  top-rated and upcoming titles. Every row says why it's there.
- **Search**: movies, TV shows and people, by title, name or year. Filter by type, or browse by genre.
- **Upcoming**: theatrical releases in your region, series premieres, and new episodes of shows you
  saved.
- **Title and person pages**: cast, seasons and episodes, ratings, related titles, official trailers.
- **3D cinema**: a RealityKit auditorium with real sightlines from every seat. It's offered only when a
  film has a trailer the app may play directly (public domain and Creative Commons trailers from
  Wikimedia Commons), and only after that trailer has been checked. Every other title with a trailer
  gets the regular Watch Trailer button.
- **Blind Premiere**: pick films by their story alone, before you see title, cast or poster.
- **Aftertaste and Prediction Lab**: how a film sits with you a week later, and how well FRAME
  predicts your ratings. Predictions are sealed before you rate, and misses are shown too.
- **FRILLION Daily**: seven films a day to name from as few clues as possible.
- **Profiles**: a watchlist, favorites, ratings and taste for each person, stored on the device.

FRAME doesn't sell tickets, show showtimes or invent numbers. Ratings are TMDB's audience ratings.

## Run it

You need Xcode 26 and a Supabase project (the free plan is enough). The app never holds a TMDB
credential: it asks a small Supabase Edge Function, which does.

1. **Backend.** With the [Supabase CLI](https://supabase.com/docs/guides/local-development):

   ```bash
   supabase link --project-ref <your-project-ref>
   supabase secrets set TMDB_ACCESS_TOKEN=<your TMDB API read access token>
   supabase functions deploy catalog --no-verify-jwt
   ```

   The migrations in `supabase/migrations` and the `delete-account` function are only needed for
   signed-in accounts, which 1.0 doesn't use.

2. **App settings.** Copy the example and fill in your project's host and *publishable* key. Add your
   Apple team to run on a device.

   ```bash
   cp Config/Local.example.xcconfig Config/Local.xcconfig
   ```

   `Local.xcconfig` is ignored by git. Without it the app still builds, and says its catalog isn't
   set up.

3. Open `FRAME.xcodeproj` and run the **FRAME** scheme. The first build asks you to trust the Swift
   macros used by the packages.

## Tests

```bash
xcodebuild test -project FRAME.xcodeproj -scheme FRAME -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Snapshot references in `TestSnapshots` were recorded on an iPhone 17 Pro simulator with iOS 26.2;
other devices and versions will differ. `LiveCatalogTests` run against your backend and are skipped
unless it's set up.

## Layout

| Folder | What's in it |
|---|---|
| `FRAME/App` | App entry point, tab shell |
| `FRAME/Features` | Reducers: state, actions and logic for each screen |
| `FRAME/Views`, `FRAME/Components`, `FRAME/Core` | Screens, shared views, design system |
| `FRAME/Services` | Catalog, recommendations, trailers, cinema playback, on-device intelligence, accounts |
| `FRAME/Frillion` | FRILLION Daily: game, Metal stage, sound, 57 bundled films |
| `FRAME/PreviewFixtures` | Fixtures for previews and tests; not compiled into release builds |
| `FRAMETests`, `TestSnapshots` | Unit, reducer and snapshot tests |
| `supabase` | Edge Functions and database migrations |
| `tools` | Scripts that made bundled assets and test media |

## Privacy

Profiles, watchlists, ratings and everything FRAME Intelligence learns stay on the iPhone. The app
sends catalog requests (including what you search for) to your backend, which forwards them to TMDB,
and looks up trailers on Wikidata and Wikimedia Commons. Trailers on YouTube play in YouTube's own
player. There are no ads, analytics or tracking.

## Credits

- Film and series data and images from [TMDB](https://www.themoviedb.org). This product uses the TMDB
  API but is not endorsed or certified by TMDB.
- Trailers in the 3D cinema from [Wikimedia Commons](https://commons.wikimedia.org), matched through
  [Wikidata](https://www.wikidata.org); each shows its source and license.
- [The Composable Architecture](https://github.com/pointfreeco/swift-composable-architecture),
  [Kingfisher](https://github.com/onevcat/Kingfisher),
  [supabase-swift](https://github.com/supabase/supabase-swift) and
  [SnapshotTesting](https://github.com/pointfreeco/swift-snapshot-testing).
- Share Tech Mono by Carrois Type Design, under the SIL Open Font License.
