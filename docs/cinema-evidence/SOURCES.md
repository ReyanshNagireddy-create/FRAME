# Trailer sources for the virtual cinema (updated 2026-12-20)

The cinema projects a film's official trailer onto the 3D screen only when FRAME may play the file
itself. `TrailerSourceResolver` (FRAME/Services/Trailers) gathers every candidate for a film in one
place; this is what each source offers, checked against its own documentation and live API
responses. No paid service, key or account is involved.

| Source | Direct file FRAME can play | Permission to show and project | Free | Used |
|---|---|---|---|---|
| Wikimedia Commons, via Wikidata | Yes: MPEG-4/QuickTime transcodes of each video (360p for most classic trailers) | Yes, when the file's licence is public domain, CC0, CC BY or CC BY-SA (read per file from Commons' licence metadata); Commons reviews licences | Yes, public API, no key | **Yes: direct 3D projection** |
| TMDB `videos` (through FRAME's catalog backend) | No: YouTube and Vimeo keys only | Only inside YouTube's or Vimeo's own player | Yes | Yes: the verified "Watch on YouTube" link |
| YouTube | No: embedded player only; extracting streams breaks its terms | Embedded player only; frames can't be captured for a texture | Yes | Link only in the cinema; the movie page keeps the embedded player |
| Internet Archive | Yes: MP4s on item pages | Not verifiable: licence fields are filled in by uploaders (a 2004 DreamWorks trailer is marked "Public Domain") | Yes | **No** |
| KinoCheck | No: returns YouTube ids | Via YouTube's player | Not checked | No |
| MovieGlu | Docs mention MP4 trailers | Commercial licence | No (paid API) | No |
| Apple iTunes Movie Trailers | Shut down in Aug 2023 (trailers moved into the Apple TV app; no public feed) | n/a | n/a | No |
| Studio and distributor press sites (EPK) | Often MP4 | Press-only terms; need a licence from each distributor | No self-serve free access | No |
| Agent-Reach (github.com/Panniantong/Agent-Reach) | No: a tool that lets an AI agent read sites (YouTube details and subtitles, Bilibili, Reddit, X...), reusing your Chrome logins for sites that need one | Not a licensed source | n/a | No (reviewed only, not installed) |

How a Commons trailer is matched (never another film's):

1. TMDB's details for the film give its Wikidata id (`external_ids`); without one, the English
   Wikipedia article names a film usually has are looked up, and the entry must carry the film's
   TMDB id (Wikidata property P4947).
2. The entry's videos marked with the role "trailer" (P10 with P3831 = Q622550) are the film's
   trailers; full films and other roles are skipped.
3. Further trailers come only from the film's own Commons category (P373), named as a trailer or
   teaser, and a file naming another year (a remake, a re-release) is left out.
4. Each file's licence, length (10 minutes at most) and formats are read from Commons. WebM and Ogg
   (not playable on iOS) are skipped in favour of the MP4/QuickTime transcode.

Credit: the cinema shows each projected trailer's source and licence ("Wikimedia Commons · Public
domain", or the author for CC BY), as those licences ask.

What it means: real 3D projection works for classic films whose original trailers are in the
public domain and for Creative Commons films. No current studio film has a free, licensed source
of directly playable trailers; their trailers live on YouTube. See `coverage-report.md`.

Sources: [Wikidata P4947 (TMDB movie id)](https://www.wikidata.org/wiki/Property:P4947),
[Wikidata P10 (video)](https://www.wikidata.org/wiki/Property:P10),
[Commons licensing](https://commons.wikimedia.org/wiki/Commons:Licensing),
[Wikimedia User-Agent policy](https://meta.wikimedia.org/wiki/User-Agent_policy),
[TMDB movie videos](https://developer.themoviedb.org/reference/movie-videos),
[Internet Archive rights help](https://help.archive.org/help/rights/),
[MovieGlu images and trailers](https://developer.movieglu.com/company/images-and-trailers/),
[MacRumors: Apple discontinues iTunes Movie Trailers](https://www.macrumors.com/2023/08/31/apple-discontinues-itunes-movie-trailers-app/),
[Blender Studio films](https://studio.blender.org/films/).
