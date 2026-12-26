# Trailer coverage in the 3D cinema

One live run, on 2026-12-20.

Run with the production `TrailerSourceResolver`, FRAME's real catalog backend (TMDB) and Wikimedia's public APIs, from `FRAMETests/TrailerCoverageLiveTests` (`TEST_RUNNER_FRAME_TRAILER_COVERAGE=1`). Each direct trailer was opened in AVPlayer (`isPlayable`) before counting it. YouTube links are not counted as 3D projection.

| Result | Films |
|---|---|
| Total tested | 72 |
| Genuine 3D trailer projection | 12 |
| YouTube only | 59 |
| No verified trailer | 1 |
| Direct trailer found, not playable | 0 |
| Temporary error | 0 |
| Film not found on TMDB | 0 |

Every direct trailer came from **Wikimedia Commons** (matched through Wikidata by TMDB id): 11 public-domain original trailers of classic films and 1 Creative Commons film (Sintel, CC BY 3.0). **No current or recent studio film, Marvel, Christopher Nolan, Telugu, Bollywood or other international title has a free, authorized direct trailer**; their official trailers are on YouTube.

## Hollywood blockbusters (0 of 6 projected)

| Film | Result | Source / detail |
|---|---|---|
| Titanic (1997) | YouTube only | TMDB 597 · verified YouTube trailer |
| Jurassic Park (1993) | YouTube only | TMDB 329 · verified YouTube trailer |
| Avatar (2009) | YouTube only | TMDB 19995 · verified YouTube trailer |
| Top Gun: Maverick (2022) | YouTube only | TMDB 361743 · verified YouTube trailer |
| Star Wars (1977) | YouTube only | TMDB 11 · verified YouTube trailer |
| The Matrix (1999) | YouTube only | TMDB 603 · verified YouTube trailer |

## Marvel (0 of 6 projected)

| Film | Result | Source / detail |
|---|---|---|
| Iron Man (2008) | YouTube only | TMDB 1726 · verified YouTube trailer |
| The Avengers (2012) | YouTube only | TMDB 24428 · verified YouTube trailer |
| Avengers: Endgame (2019) | YouTube only | TMDB 299534 · verified YouTube trailer |
| Black Panther (2018) | YouTube only | TMDB 284054 · verified YouTube trailer |
| Guardians of the Galaxy (2014) | YouTube only | TMDB 118340 · verified YouTube trailer |
| Spider-Man: No Way Home (2021) | YouTube only | TMDB 634649 · verified YouTube trailer |

## Christopher Nolan (0 of 6 projected)

| Film | Result | Source / detail |
|---|---|---|
| Inception (2010) | YouTube only | TMDB 27205 · verified YouTube trailer |
| Interstellar (2014) | YouTube only | TMDB 157336 · verified YouTube trailer |
| The Dark Knight (2008) | YouTube only | TMDB 155 · verified YouTube trailer |
| Oppenheimer (2023) | YouTube only | TMDB 872585 · verified YouTube trailer |
| Memento (2000) | YouTube only | TMDB 77 · verified YouTube trailer |
| Tenet (2020) | YouTube only | TMDB 577922 · verified YouTube trailer |

## Animated (1 of 6 projected)

| Film | Result | Source / detail |
|---|---|---|
| Toy Story (1995) | YouTube only | TMDB 862 · verified YouTube trailer |
| Spirited Away (2001) | YouTube only | TMDB 129 · verified YouTube trailer |
| Coco (2017) | YouTube only | TMDB 354912 · verified YouTube trailer |
| The Lion King (1994) | YouTube only | TMDB 8587 · verified YouTube trailer |
| Spider-Man: Into the Spider-Verse (2018) | YouTube only | TMDB 324857 · verified YouTube trailer |
| Snow White and the Seven Dwarfs (1937) | 3D projection | TMDB 408 · Wikimedia Commons · Public domain · Snow White and the Seven Dwarfs (Original Theatrical Trailer 1) 1937 (La Blancaneu) · theatrical |

## Telugu (0 of 5 projected)

| Film | Result | Source / detail |
|---|---|---|
| RRR (2022) | YouTube only | TMDB 579974 · verified YouTube trailer |
| Baahubali: The Beginning (2015) | YouTube only | TMDB 256040 · verified YouTube trailer |
| Pushpa: The Rise - Part 1 (2021) | YouTube only | TMDB 690957 · verified YouTube trailer |
| Kalki 2898-AD (2024) | YouTube only | TMDB 801688 · verified YouTube trailer |
| Eega (2012) | YouTube only | TMDB 148265 · verified YouTube trailer |

## Bollywood (0 of 5 projected)

| Film | Result | Source / detail |
|---|---|---|
| 3 Idiots (2009) | YouTube only | TMDB 20453 · verified YouTube trailer |
| Dangal (2016) | YouTube only | TMDB 360814 · verified YouTube trailer |
| Lagaan: Once Upon a Time in India (2001) | No verified trailer | TMDB 19666 · search link only |
| Sholay (1975) | YouTube only | TMDB 12259 · verified YouTube trailer |
| Jawan (2023) | YouTube only | TMDB 872906 · verified YouTube trailer |

## International (0 of 6 projected)

| Film | Result | Source / detail |
|---|---|---|
| Parasite (2019) | YouTube only | TMDB 496243 · verified YouTube trailer |
| Amélie (2001) | YouTube only | TMDB 194 · verified YouTube trailer |
| Pan's Labyrinth (2006) | YouTube only | TMDB 1417 · verified YouTube trailer |
| Cinema Paradiso (1988) | YouTube only | TMDB 11216 · verified YouTube trailer |
| Seven Samurai (1954) | YouTube only | TMDB 346 · verified YouTube trailer |
| City of God (2002) | YouTube only | TMDB 598 · verified YouTube trailer |

## Older classics (10 of 17 projected)

| Film | Result | Source / detail |
|---|---|---|
| Casablanca (1942) | 3D projection | TMDB 289 · Wikimedia Commons · Public domain · Casablanca trailer (1942) · theatrical |
| Citizen Kane (1941) | 3D projection | TMDB 15 · Wikimedia Commons · Public domain · Citizen Kane Trailer (1940) · theatrical |
| The Wizard of Oz (1939) | YouTube only | TMDB 630 · verified YouTube trailer |
| Gone with the Wind (1939) | YouTube only | TMDB 770 · verified YouTube trailer |
| It's a Wonderful Life (1946) | YouTube only | TMDB 1585 · verified YouTube trailer |
| Night of the Living Dead (1968) | 3D projection | TMDB 10331 · Wikimedia Commons · Public domain · Night Of The Living Dead (1968) - trailer · theatrical |
| Psycho (1960) | 3D projection | TMDB 539 · Wikimedia Commons · Public domain · Psycho Theatrical Trailer (1960) · theatrical |
| Metropolis (1927) | YouTube only | TMDB 19 · verified YouTube trailer |
| Nosferatu (1922) | YouTube only | TMDB 653 · verified YouTube trailer |
| Charade (1963) | YouTube only | TMDB 4808 · verified YouTube trailer |
| His Girl Friday (1940) | YouTube only | TMDB 3085 · verified YouTube trailer |
| Sunset Boulevard (1950) | 3D projection | TMDB 599 · Wikimedia Commons · Public domain · Sunset Boulevard (1950) - Trailer · theatrical |
| Vertigo (1958) | 3D projection | TMDB 426 · Wikimedia Commons · Public domain · Vertigo trailer (1958) · theatrical |
| Singin' in the Rain (1952) | 3D projection | TMDB 872 · Wikimedia Commons · Public domain · Singin' in the Rain trailer (1952) · theatrical |
| King Kong (1933) | 3D projection | TMDB 244 · Wikimedia Commons · Public domain · King Kong Re-release Trailer · alternate |
| Frankenstein (1931) | 3D projection | TMDB 3035 · Wikimedia Commons · Public domain · Frankenstein trailer (1931) · theatrical |
| Dracula (1931) | 3D projection | TMDB 138 · Wikimedia Commons · Public domain · Dracula trailer (1931) · theatrical |

## Recent (0 of 7 projected)

| Film | Result | Source / detail |
|---|---|---|
| Dune: Part Two (2024) | YouTube only | TMDB 693134 · verified YouTube trailer |
| Wicked (2024) | YouTube only | TMDB 402431 · verified YouTube trailer |
| Barbie (2023) | YouTube only | TMDB 346698 · verified YouTube trailer |
| Sinners (2025) | YouTube only | TMDB 1233413 · verified YouTube trailer |
| Avengers: Doomsday (2026) | YouTube only | TMDB 1003596 · verified YouTube trailer |
| Dune: Part Three (2026) | YouTube only | TMDB 1170608 · verified YouTube trailer |
| Spider-Man: Brand New Day (2026) | YouTube only | TMDB 969681 · verified YouTube trailer |

## Independent and open (1 of 8 projected)

| Film | Result | Source / detail |
|---|---|---|
| Sintel (2010) | 3D projection | TMDB 45745 · Wikimedia Commons · CC BY 3.0 · Sintel trailer-1080p · alternate |
| Big Buck Bunny (2008) | YouTube only | TMDB 10378 · verified YouTube trailer |
| Tears of Steel (2012) | YouTube only | TMDB 133701 · verified YouTube trailer |
| Elephants Dream (2006) | YouTube only | TMDB 9761 · verified YouTube trailer |
| Cosmos Laundromat (2015) | YouTube only | TMDB 358332 · verified YouTube trailer |
| Moonlight (2016) | YouTube only | TMDB 376867 · verified YouTube trailer |
| Whiplash (2014) | YouTube only | TMDB 244786 · verified YouTube trailer |
| Everything Everywhere All at Once (2022) | YouTube only | TMDB 545611 · verified YouTube trailer |

Notes:

- **YouTube only**: the film's page offers the regular Watch Trailer button, which plays the official trailer in YouTube's own player. The 3D cinema isn't offered.
- **No verified trailer** (Lagaan): TMDB listed no YouTube trailer on the day of the run.
- King Kong's and Sintel's trailers come from the film's own Commons category rather than the Wikidata trailer link, so they rank as alternate trailers.
- Commons' playable versions of these trailers are 360p MPEG-4 transcodes (the originals are WebM, which iOS can't play).
- Sources change. Run the test again for current numbers.
