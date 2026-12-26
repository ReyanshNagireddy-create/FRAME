# FRILLION Daily

Seven films a day, named from as few clues as possible. FRILLION is self-contained in `FRAME/Frillion` and needs no
network to play.

## Rules

Each film has five clues, from oblique to obvious.

| Named on | Frames | Award |
|---|---|---|
| Clue 1 | 100 | One in a Frillion |
| Clue 2 | 85 | Masterpiece |
| Clue 3 | 65 | Cinema Classic |
| Clue 4 | 40 | Feature Film |
| Clue 5 | 20 | Short Film |
| Not named | 0 | Unexposed |

- A perfect reel is 700 frames.
- A wrong guess moves on to the next clue. A film can also be skipped.
- After 30 seconds of active play on a clue, a small free hint appears. Time in the background doesn't count, and
  changing the device's clock doesn't help.
- Finishing on consecutive days builds a streak. Past reels stay available to look back on.
- Sharing sends the score and seven symbols, without naming any films.

## Choosing the day's films

`ReelBuilder` picks seven of the 57 bundled films on the device. It is deterministic: the same day, profile, library
and history always give the same reel, using a SplitMix64 generator seeded from the day and profile. It:

- prefers films not seen in the last 30 days, then the ones seen longest ago;
- leaves out films you rated poorly;
- leans gently toward your directors, actors, genres and languages;
- avoids two films from the same series in one reel.

Two people can therefore get different films on the same day, so scores are personal and there is no leaderboard.

## Judging an answer

`AnswerMatcher` ignores case, spacing, punctuation, accents, a leading article and number style ("Part II", "2",
"two"), and allows one slip in a longer title. It never accepts the wrong sequel. Empty, unclear or repeated answers
don't cost a clue.

## The films

`FrillionPacks.json` holds each film's clues, hints and accepted titles, written for FRAME. A validator checks that
every pack is complete and that no clue contains the title or a telling word from it. It runs in the tests and again when the app loads the
library, so a broken pack is dropped rather than shown.

## The stage

The reel, film strip and Flick (the small projector) are drawn with Metal.

- `StageDirector` turns the game's state and a time into a `StageFrame`, which `StageRenderer` draws. The same values
  always give the same picture, so any moment can be frozen and tested.
- The score counter, film, clicks, haptics and light all read one curve, so they start and stop together.
- Shaders are compiled when the stage first appears, so the project builds without Xcode's optional Metal toolchain.
- The scene draws only while its tab is visible and the app is in front.
- Sound is synthesized with AVAudioEngine. There are no audio files. It respects the silent switch and mixes with
  other audio.

## Saving

A profile's reels are saved after every change: the clue, the typed text, the seconds played. Closing the app, a crash
or midnight resumes in the same place.

## Limits

- With 57 films and seven a day, someone who plays every day starts to see films again after about eight days.
- Clues are in English.
