# The 3D virtual cinema

The cinema puts a film's trailer on the screen of a 3D auditorium and lets you watch it from the seat you
choose. It is FRAME's own room, not a model of a real theater, and the app says so.

## What to expect

**Most films don't have it.** A video can be drawn onto a 3D surface only when the app can play the file itself.
Trailers for current films are published on YouTube, whose terms require its own player, so they can't be
projected. FRAME offers the cinema only when all of these are true:

1. the film has a trailer on Wikimedia Commons;
2. its license is public domain, CC0, CC BY or CC BY-SA;
3. AVPlayer has just opened it successfully.

Otherwise the film's page shows the regular **Watch Trailer** button, which plays the official trailer in
YouTube's embedded player inside the app.

In a live check of 72 films on December 20, 2026, twelve could be projected: eleven classics with public-domain
trailers, and the Creative Commons film *Sintel*. The film-by-film result is in
[trailer-coverage.md](trailer-coverage.md).

## The room

`AuditoriumGeometry` states every dimension, in meters. The distances and angles on the seat map come from the
same numbers.

| | |
|---|---|
| Screen | 13 m wide, 2.39:1, bottom edge 1.4 m above the floor |
| Seats | 236, in 12 rows (A to L) and three sections |
| Front row | 4.6 m from the screen |
| Rows | 1.1 m apart, each rising 0.36 m from row C back |
| Eye height | 1.15 m when seated |
| Special seats | Wheelchair spaces with companion seats in row F, premium seats in rows H to J |

`SeatCameraPose` puts the camera at the seat's eye position, facing the screen. Every seat uses the same field of
view (70° in portrait, 90° in landscape), so the screen's size on the display is a fair comparison between seats.
You can look 75° to either side and 35° up or down. For the seat you pick, the map shows its distance from the
screen, how much of your view the screen fills, and how far off center it is.

## Rendering

- **Geometry** is generated in code (`MeshKit`, `AuditoriumArchitecture`, `SeatModels`). Surfaces that share a
  material are merged into one mesh.
- **Seats** are instanced at two levels of detail: full within six meters of the viewer, simpler beyond.
- **Textures** were made by `tools/seatview-textures`. No 3D models or textures were downloaded.
- **The picture** is a RealityKit `VideoMaterial` on a curved panel just in front of the screen. It keeps the
  film's own shape, with black at the sides or top, and is never stretched.
- **Light** follows the show. House lights dim over two seconds, then light from the screen takes on the picture's
  average color and brightness, smoothed so that cuts don't flash. With Reduce Motion on, it stays steady.

`RealityView` keeps drawing for the orientation it was created in, so the room is rebuilt when the phone turns. The
swap has no fade, because two live 3D views could leave the picture frozen.

## Playback

`CinemaPlaybackService` owns one `AVPlayer`, separate from the room. Changing seats, looking around and turning the
phone never reload the video.

## Finding a trailer

`TrailerSourceResolver` gathers every candidate for a film:

1. TMDB's details give the film's Wikidata id. Without one, Wikidata is searched by the article names a film usually
   has, and an entry must carry the same TMDB id (property P4947) to count.
2. Videos on that entry marked as a trailer (P10 with the role Q622550) are accepted. Full films are skipped.
3. More trailers can come from the film's own Commons category, if they are named as a trailer or teaser. A file that
   names another year is left out, because it may belong to a remake.
4. Each file's license, length (at most ten minutes) and formats are read from Commons. WebM and Ogg don't play on
   iOS, so FRAME uses the MP4 or QuickTime version.
5. If none can be projected, the best YouTube trailer listed by TMDB is used in YouTube's player.

Results are kept for three days. A look-up that failed because of the network isn't kept. The cinema's controls show
each trailer's source and license.

### Sources that were considered

| Source | Used for projection? | Why |
|---|---|---|
| Wikimedia Commons, through Wikidata | Yes | Free licenses recorded per file, public API |
| YouTube | No | Its own player is required, and extracting streams breaks its terms |
| TMDB | No | Lists YouTube and Vimeo ids, not files |
| Internet Archive | No | License fields are filled in by uploaders and can't be relied on |
| Paid trailer services and studio press sites | No | Need a commercial license or press access |

References: [Wikidata P4947](https://www.wikidata.org/wiki/Property:P4947),
[Wikidata P10](https://www.wikidata.org/wiki/Property:P10),
[Commons licensing](https://commons.wikimedia.org/wiki/Commons:Licensing),
[TMDB videos](https://developer.themoviedb.org/reference/movie-videos).

## Limits

- Commons' playable versions of these trailers are mostly 360p, so they look soft from the front rows.
- The room represents a typical auditorium. It doesn't reproduce any real theater's seats, screen or sound.
- Sound is the trailer's own and doesn't change with the seat.
- Smoothness has been checked in the simulator. It hasn't been measured on a range of iPhones.
