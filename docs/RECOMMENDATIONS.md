# Recommendations and FRAME Intelligence

FRAME's suggestions come from two separate systems. Both run on the iPhone, and both can explain what they
did. They are rules and weighted scores, not a neural network or an AI service. The one fitted model is a small
regression in [Prediction Lab](#prediction-lab), which uses only your own ratings.

## Discover

`DiscoverFeedBuilder` turns a taste profile into rows. Every row is a real catalog query.

1. **Choose what to build around.** Up to two favorite titles, one director and one actor, rotating daily so
   the page changes.
2. **Plan the rows.** Shared rows (top ten, popular, now playing, genres) are interleaved with personal ones
   (because you like, directed by, starring, favorite genres, languages you watch in).
3. **Apply the discovery setting.** "Crowd favorites" moves lesser-known rows to the end, "Hidden gems" brings
   them up to just after the top ten, and "Balanced" leaves the order alone.
4. **Load every row at once.** A row that fails, or has fewer than four titles, is left out.
5. **Order and explain.** Titles in personal rows are ordered by the fit below. Every title gets a reason.

### Fit

The number is used only for ordering and is never shown.

| Signal | Effect |
|---|---|
| Starting point | 50 |
| Each favorite genre the title shares, up to three | +8 |
| By a favorite director | +16 |
| With a favorite actor | +12 |
| Related to a favorite title | +10 |
| From the favorite-genres row | +4 |
| In a non-English language you watch in | +6 |
| Audience rating, with at least 200 votes | about −5 to +6 |

The result is kept between 40 and 99. It describes compatibility, not quality.

"Coming Soon" leaves out films first released more than a year ago. Theatrical re-releases still appear in
the Upcoming calendar, next to their date.

**Why rules?** They are easy to check, their reasons can be shown as they are, and they need no viewing data
from anyone else.

## The taste model

`UserTasteModel` summarizes what you seem to like as a set of weighted features: genre, director, cast, writer,
composer, cinematographer, language, decade, theme and viewing experience.

| Signal | Strength | Fades by half in |
|---|---|---|
| Favorite | +1.0 | 1 year |
| Picked in your profile | +0.8 | never |
| Rating | −1 to +1, relative to your own average after five ratings | 1 year |
| Saved to the watchlist | +0.35 | 1 year |
| Watched | +0.25 | 1 year |

Each preference keeps its evidence (the titles behind it) and an uncertainty that falls as more titles support
it. In Prediction Lab you can say that a reason was wrong, which halves that feature's influence. You can also
reset everything FRAME has learned.

The model has rules for quicker feedback as well, such as "less like this", "not tonight" and permanent
exclusions. They are tested, but no screen offers them yet.

Features come from `MovieTraitService`. Facts such as the director are used as they are. Themes and viewing
experience are estimates, made from genres and the words of the synopsis with Apple's NaturalLanguage framework,
and are labeled as estimates in the app.

`SimilarityEngine` compares titles by the cosine similarity of their feature vectors. A group of features shares
one weight, so four genres can't outweigh one director.

## Prediction Lab

Prediction Lab asks whether FRAME understands your taste, and shows the answer either way.

- After **three ratings**, FRAME predicts from your average, shifted by how well a film fits your taste model.
- After **twelve ratings**, it fits a small ridge regression to your own ratings, on the device. This is
  ordinary statistics on one person's data, and it is discarded and refitted each time.
- A prediction is **sealed** before you rate and never changed afterwards. It uses only what existed at that
  moment, and never the film itself.
- The report shows the average error and compares it with simply guessing your average, so a model that adds
  nothing is visible.

With few ratings the uncertainty is wide, and the app says so.

## Blind Premiere

`BlindPremiereService` picks five films, alternating between your favorite genres and genres outside them, and
shows only the story. The film's own title is replaced with "this story". Films whose synopsis names them are
used last, because the replacement can read awkwardly. After five answers it reports what you kept choosing.

## Aftertaste

After you mark a film as watched, FRAME can ask a few optional questions, then ask again a week later at 7 p.m.
The follow-up shows how an opinion settled. The reminder is a local notification and is optional.

## Limits

- Recommendations depend on TMDB's data. A sparse or wrong entry gives a weak suggestion.
- Theme and experience estimates come from genres and short synopses, so they can be wrong.
- Nothing is shared between people or devices, so a new profile starts with little to go on.
