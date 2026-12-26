<p align="center">
  <img src="docs/assets/banner.png" alt="FRAME: Personalized movie discovery, reimagined through interactive cinema." width="100%">
</p>

<p align="center">
  iPhone &nbsp;·&nbsp; iOS 18 or later &nbsp;·&nbsp; Swift 6 &nbsp;·&nbsp; SwiftUI &nbsp;·&nbsp; RealityKit &nbsp;·&nbsp; Metal &nbsp;·&nbsp; Supabase
</p>

<p align="center">
  <a href="#about">About</a> &nbsp;·&nbsp;
  <a href="#screenshots">Screenshots</a> &nbsp;·&nbsp;
  <a href="#features">Features</a> &nbsp;·&nbsp;
  <a href="#architecture">Architecture</a> &nbsp;·&nbsp;
  <a href="#engineering-challenges">Challenges</a> &nbsp;·&nbsp;
  <a href="#getting-started">Getting started</a> &nbsp;·&nbsp;
  <a href="#roadmap">Roadmap</a>
</p>

<br>

<p align="center">
  <img src="docs/assets/screenshots/cinema-wide.jpg" alt="A public-domain Citizen Kane trailer playing on the screen of FRAME's 3D cinema, seen from row G" width="100%">
</p>
<p align="center"><sub>The 3D cinema, seen from row G, showing the public-domain trailer for <em>Citizen Kane</em>.</sub></p>

## About

FRAME is an iPhone app for deciding what to watch. It joins a full movie and TV catalog with
recommendations that explain themselves, a daily film game, and a 3D cinema where you choose a seat
and watch a trailer from it.

> I frequently experienced situations where my family spent close to 45 minutes browsing different
> movies before deciding what to watch. I wanted to create a better experience for people facing the
> same frustration.

Longer lists don't fix that; they are part of the problem. FRAME tries to make choosing easier, and
more enjoyable, in a few specific ways:

- Every personal row says why it's there, so a suggestion can be judged at a glance.
- Blind Premiere hides the title, cast and poster, so the story decides.
- FRILLION Daily turns film knowledge into a short game with an end.
- The 3D cinema lets a trailer feel like an occasion instead of another thumbnail.

## Screenshots

<table>
  <tr>
    <td width="25%"><img src="docs/assets/screenshots/discover.jpg" alt="Discover, with a featured carousel and today's top ten"></td>
    <td width="25%"><img src="docs/assets/screenshots/recommendations.jpg" alt="Rows titled Because You Like Vertigo and More from Alfred Hitchcock"></td>
    <td width="25%"><img src="docs/assets/screenshots/details.jpg" alt="The page for Citizen Kane"></td>
    <td width="25%"><img src="docs/assets/screenshots/search.jpg" alt="Search results for Night of the Living Dead"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Discover</b></sub></td>
    <td align="center"><sub><b>Personal rows</b></sub></td>
    <td align="center"><sub><b>Movie details</b></sub></td>
    <td align="center"><sub><b>Search</b></sub></td>
  </tr>
  <tr>
    <td><img src="docs/assets/screenshots/blind-premiere.jpg" alt="Blind Premiere showing a film's story without its title"></td>
    <td><img src="docs/assets/screenshots/seat-map.jpg" alt="The cinema's seat map with row G, seat 10 chosen"></td>
    <td><img src="docs/assets/screenshots/cinema.jpg" alt="The 3D cinema with its playback controls"></td>
    <td><img src="docs/assets/screenshots/upcoming.jpg" alt="The release calendar"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Blind Premiere</b></sub></td>
    <td align="center"><sub><b>Choosing a seat</b></sub></td>
    <td align="center"><sub><b>3D cinema</b></sub></td>
    <td align="center"><sub><b>Release calendar</b></sub></td>
  </tr>
  <tr>
    <td><img src="docs/assets/screenshots/frillion-play.jpg" alt="A clue in FRILLION Daily"></td>
    <td><img src="docs/assets/screenshots/frillion-results.jpg" alt="FRILLION Daily results, 635 of 700"></td>
    <td><img src="docs/assets/screenshots/profile.jpg" alt="A demo profile"></td>
    <td><img src="docs/assets/screenshots/watchlist.jpg" alt="A watchlist of five classic films"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>FRILLION gameplay</b></sub></td>
    <td align="center"><sub><b>FRILLION results</b></sub></td>
    <td align="center"><sub><b>Profile</b></sub></td>
    <td align="center"><sub><b>Watchlist</b></sub></td>
  </tr>
</table>

<sub>Taken in the iOS Simulator with a demo profile and live catalog data. Posters, stills and titles
belong to their respective owners and are shown to illustrate the app.</sub>

## Features

### Discover and recommendations

Discover mixes what everyone is watching (today's top ten, popular, now playing, top rated) with rows
built from your favorites, directors, actors, genres and languages. Each pick carries a reason, such as
"Directed by Alfred Hitchcock, one of your favorite directors."

The engine is a set of readable rules, not a trained model. It orders rows from real catalog queries
by how well they fit your choices, and never shows a made-up match percentage.
[How it works](docs/RECOMMENDATIONS.md)

### Search and release calendar

Search covers movies, TV shows and people, with type filters and browsing by genre. Upcoming lists
theatrical releases for your region, series premieres and new episodes of shows you saved, with dates
exactly as the catalog reports them.

### 3D virtual cinema

A 3D auditorium built in RealityKit. Pick any seat on the map, see its distance and viewing angle, then
sit down: the screen appears in true perspective for that seat, and you can look around or change seats
without interrupting the trailer.

**It isn't available for every film.** Projecting a video onto a 3D screen needs a file the app may play
directly, so the cinema is offered only for films with a public-domain or Creative Commons trailer on
Wikimedia Commons, and only after the trailer has been opened successfully. In a check of 72 films on
December 20, 2026, that was 12, mostly classics. Other films with a trailer use YouTube's own player inside
the app. [How it works](docs/CINEMA.md)

### Blind Premiere

Five films, described only by their story. You answer "Not for me", "Curious" or "I'd watch it" before
the title, cast and poster are revealed. After five answers FRAME points out patterns, such as genres
outside your favorites that you keep choosing. A film's own title is removed from its story, but an
unusually specific plot can still give it away.

### FRILLION Daily

Seven films a day, five clues each, from oblique to obvious. Fewer clues means a higher score, up to 700.
Answers are forgiving about spelling, but never accept the wrong sequel. The game's 57 films and all of
its clues are bundled, so it works offline. Someone who plays every day will start to see films again
after about eight days. [How it works](docs/FRILLION.md)

### FRAME Intelligence

- **Taste model**: what FRAME has learned from your favorites, ratings, watchlist and viewing, shown with
  the titles behind each conclusion. You can reset it at any time.
- **Prediction Lab**: once you've rated three titles, FRAME predicts your rating for others and seals the
  prediction until you rate them. Misses are reported alongside hits, and you can tell it when a reason was
  wrong.
- **Aftertaste**: a few questions after a film and again a week later, because first impressions change.

All of it runs on the iPhone. There is no language model, and nothing is sent to an AI service.

### Profiles and library

Watchlist, favorites, ratings and taste for each person on the device. Version 1.0 keeps everything local;
it doesn't sync between devices.

## Architecture

```mermaid
flowchart TB
    subgraph app["FRAME for iPhone"]
        ui["<b>UI</b><br/>SwiftUI views, design system"]
        state["<b>App state</b><br/>TCA reducers: AppFeature, five tabs"]
        rec["<b>Recommendations</b><br/>Discover rows, taste model, predictions"]
        three["<b>3D rendering</b><br/>RealityKit cinema, Metal game stage"]
        net["<b>Networking</b><br/>catalog client, trailer resolver, response cache"]
        store[("<b>Local storage</b><br/>library, game progress, saved responses")]
    end

    subgraph supabase["Supabase"]
        edge["<b>Edge Function: catalog</b><br/>allow-list, rate limit, server-side token"]
        db[("<b>Postgres</b><br/>accounts and sync, off in 1.0")]
    end

    tmdb["TMDB API"]
    images["TMDB image CDN"]
    wiki["Wikidata and<br/>Wikimedia Commons"]
    yt["YouTube player"]

    ui <--> state
    ui --> three
    ui -->|images| images
    ui -->|embedded trailers| yt
    state --> rec
    state --> net
    state <--> store
    rec --> net
    net <--> store
    net -->|publishable key| edge
    net -->|licensed trailers| wiki
    wiki -->|video file| three
    edge -->|access token| tmdb
    state -.->|not used in 1.0| db
```

State lives in reducers built with [The Composable Architecture](https://github.com/pointfreeco/swift-composable-architecture),
and everything outside the app (catalog, trailers, storage, notifications, time) is a dependency that
tests can replace. The app never holds the TMDB credential: it calls one small Edge Function, which does.
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) covers the details.

## Technology

| Area | What FRAME uses |
|---|---|
| Language and UI | Swift 6 with strict concurrency, SwiftUI |
| State | The Composable Architecture, Swift Sharing |
| 3D cinema | RealityKit, AVFoundation, procedural geometry |
| FRILLION stage | Metal, Core Haptics, AVAudioEngine synthesis |
| Text analysis | Apple's NaturalLanguage framework, on device |
| Images | Kingfisher |
| Backend | Supabase Edge Functions (Deno, TypeScript), Postgres with row level security |
| Data | TMDB, Wikidata, Wikimedia Commons |
| Tests | XCTest, TCA `TestStore`, SnapshotTesting |

## Engineering challenges

**A believable room without 3D assets.** The auditorium is generated in code from stated dimensions: a
13-meter screen, 12 rows, stadium risers. Architecture is merged into one mesh per material and seats are
instanced at two levels of detail, so the room draws in a few dozen calls. Light from the screen follows
the film's own color and brightness, smoothed so that cuts don't flash.

**The right view from every seat.** The camera sits at the real eye position of the chosen seat and every
seat shares one field of view, so the screen's size can be compared between them. The video is a texture on
a curved panel in the room rather than a player laid over it, which is why it stays in place when you look
away.

**Changing seats without restarting the film.** One playback service owns the video. The seat, the camera
and even the 3D view can be replaced while it keeps playing.

**Finding trailers that may be projected.** Most trailers exist only on YouTube, and extracting those
streams would break its terms. FRAME matches films to Wikimedia Commons through Wikidata, reads each file's
license, then opens the file before offering the cinema.

**When something is missing.** Removed videos, blocked embeds, films without a trailer and lost connections
each have a plain explanation and a way forward. Catalog responses seen in the last two weeks still open
offline, marked as saved copies.

**Personal, and able to explain itself.** Favorites, ratings and viewing feed a taste model that keeps the
evidence for every conclusion. Ratings are read against your own average, older signals fade, and telling
FRAME a reason was wrong halves its influence.

**Fewer requests.** Identical requests in flight are shared, responses are reused for between ten minutes
and six hours depending on what they hold, and typing in search is debounced and cancels what it replaces.

**Animation that can be tested.** FRILLION's stage is a pure function of game state and time. The same
moment always draws the same picture, and the counter, film, sound and haptics all read one clock.

**Long, image-heavy lists.** Posters are decoded at the size they're shown, cached within fixed limits, and
loaded page by page as a row scrolls.

## Getting started

You need **Xcode 26** (developed with 26.2), an iPhone or simulator with **iOS 18 or later**, and, for live
data, a free [Supabase](https://supabase.com) project and a free
[TMDB](https://www.themoviedb.org/settings/api) API account.

```bash
git clone https://github.com/ReyanshNagireddy-create/FRAME.git
cd FRAME
cp Config/Local.example.xcconfig Config/Local.xcconfig
open FRAME.xcodeproj
```

FRAME builds and runs without a backend. FRILLION Daily is fully playable; screens that need the catalog say
that it isn't connected.

For the catalog, deploy the Edge Function to your own Supabase project, then put the project's host and
**publishable** key in `Config/Local.xcconfig`, which git ignores:

```bash
supabase login
supabase link --project-ref <your-project-ref>
supabase secrets set TMDB_ACCESS_TOKEN=<your-tmdb-read-access-token>
supabase functions deploy catalog
```

[docs/SETUP.md](docs/SETUP.md) has the full walkthrough: device signing, migrations, simulators and
troubleshooting.

## Testing

```bash
xcodebuild test \
  -project FRAME.xcodeproj -scheme FRAME \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -skipMacroValidation
```

The suite covers reducers, catalog mapping, caching and offline behavior, recommendation rules, the taste
model and predictions, seat geometry, trailer matching, answer checking, scoring, and snapshots of the main
screens.

- Snapshots were recorded on an iPhone 17 Pro simulator with iOS 26.2 and will differ elsewhere.
- Tests that call a live backend are skipped until one is set up.
- Code coverage isn't measured, and there are no automated UI tests yet.

## Roadmap

**In 1.0**

- [x] Catalog, search, release calendar, title and person pages
- [x] Explained recommendations and Discover filters
- [x] 3D cinema with seat selection, and in-app YouTube trailers
- [x] Blind Premiere, Prediction Lab and Aftertaste
- [x] FRILLION Daily
- [x] Local profiles, watchlist, favorites and ratings
- [x] Offline reuse of recently seen pages

**Being considered**

- [ ] Accounts and sync between devices. The code and database migrations exist, but are switched off in 1.0
- [ ] Performance measured on a wider range of iPhones
- [ ] More sources of licensed trailers for the 3D cinema
- [ ] More films in FRILLION Daily
- [ ] Automated UI tests and continuous integration
- [ ] iPad layout and languages other than English

## Privacy and security

- Profiles, ratings, watchlists, game progress and everything FRAME Intelligence learns stay on the iPhone.
- There are no ads, analytics or tracking.
- Searches and title pages are requested through your own backend, which forwards them to TMDB. Trailer
  look-ups go to Wikidata and Wikimedia Commons, images come from TMDB, and YouTube trailers load YouTube's
  player.
- The TMDB token exists only as a server-side secret. The app contains only a publishable key, and database
  tables are protected by row level security.

To report a vulnerability, see [SECURITY.md](SECURITY.md).

## Author

Developed by **Reyansh Nagireddy** ([@ReyanshNagireddy-create](https://github.com/ReyanshNagireddy-create)).

## Acknowledgments

- Movie and TV data and images come from [TMDB](https://www.themoviedb.org). This application uses TMDB and
  the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.
- Trailers in the 3D cinema come from [Wikimedia Commons](https://commons.wikimedia.org), matched through
  [Wikidata](https://www.wikidata.org). Each shows its source and license in the app.
- FRAME is built with [The Composable Architecture](https://github.com/pointfreeco/swift-composable-architecture),
  [Kingfisher](https://github.com/onevcat/Kingfisher), [supabase-swift](https://github.com/supabase/supabase-swift)
  and [SnapshotTesting](https://github.com/pointfreeco/swift-snapshot-testing).
- FRILLION is set in Share Tech Mono by Carrois Type Design, under the SIL Open Font License.

Full credits and licenses are in [docs/ATTRIBUTIONS.md](docs/ATTRIBUTIONS.md).

## License

Copyright © 2026 Reyansh Nagireddy. No open-source license has been chosen, so the source is published for
reading and reference, and all rights are reserved. Third-party components keep their own licenses.
