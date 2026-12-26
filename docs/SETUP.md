# Setup

From a fresh clone to a running app, and then to a live catalog.

## Requirements

| | |
|---|---|
| Mac | macOS with Xcode 26. Developed with Xcode 26.2 |
| Device | iPhone or iPhone simulator with iOS 18 or later. Tested on iOS 26.2 |
| Backend (optional) | A Supabase project (the free plan is enough) and the [Supabase CLI](https://supabase.com/docs/guides/local-development/cli/getting-started) |
| Data (optional) | A free [TMDB](https://www.themoviedb.org/settings/api) API account |

Swift packages are pinned in `Package.resolved`, and Xcode downloads them on first open.

## 1. Run the app

```bash
git clone https://github.com/ReyanshNagireddy-create/FRAME.git
cd FRAME
cp Config/Local.example.xcconfig Config/Local.xcconfig
open FRAME.xcodeproj
```

Choose the **FRAME** scheme and an iPhone simulator, then Run. On the first build Xcode asks you to trust the Swift
macros that come with The Composable Architecture; choose **Trust & Enable**.

`Config/Local.xcconfig` holds settings for your Mac only, and git ignores it. Until you add a backend (steps 2 and 3)
FRAME still runs: FRILLION Daily is playable, and screens that need the catalog say it isn't connected.

## 2. Deploy the catalog function

The app never talks to TMDB with a credential. It calls a Supabase Edge Function, which holds the token.

1. Create a project at [supabase.com](https://supabase.com) and note its reference id.
2. In your TMDB account settings, under API, find the **API Read Access Token**.
3. From the repository's root:

   ```bash
   supabase login
   supabase link --project-ref <your-project-ref>
   supabase secrets set TMDB_ACCESS_TOKEN=<your-tmdb-read-access-token>
   supabase functions deploy catalog
   ```

`supabase/config.toml` turns off the platform's JWT check for this function, because the catalog works without
signing in. The function checks the project's publishable key itself.

To keep the token out of your shell history, put it in a file outside the repository and use
`supabase secrets set --env-file <path>`.

## 3. Connect the app

In `Config/Local.xcconfig`, set:

```
FRAME_BACKEND_HOST = your-project.supabase.co
FRAME_BACKEND_PUBLISHABLE_KEY = <your publishable key>
```

Leave out `https://`, because `//` starts a comment in these files. Use the **publishable** key
(`sb_publishable_…`), from the project's API keys page. Never use a secret key (`sb_secret_…`) or the old
`service_role` key: anything inside an app can be read by whoever has it.

Build again, and Discover fills in.

## 4. Run on an iPhone

Set `DEVELOPMENT_TEAM` in `Config/Local.xcconfig` to your Apple team id. If Xcode reports that the bundle identifier
is taken, change it in the target's Signing settings. A free Apple account works, but apps signed with one expire
after seven days.

## 5. Accounts (not needed for 1.0)

Version 1.0 uses local profiles, so this step can be skipped. The unreleased account support needs:

- the migrations in `supabase/migrations`, applied with `supabase db push` to a project you don't mind changing;
- the `delete-account` function;
- `FRAMEAccountProvider` in `Config/Info.plist` set to `supabase`.

Read the migrations before running them.

## Environment variables

| Name | Where | Purpose |
|---|---|---|
| `TMDB_ACCESS_TOKEN` | Supabase function secret | TMDB API Read Access Token |
| `FRAME_BACKEND_HOST` | `Config/Local.xcconfig` | Supabase project host |
| `FRAME_BACKEND_PUBLISHABLE_KEY` | `Config/Local.xcconfig` | Supabase publishable key |
| `DEVELOPMENT_TEAM` | `Config/Local.xcconfig` | Signing, for devices only |

Supabase provides the function's other values, such as the publishable keys it accepts.

## Tests

In Xcode, press Command-U. From a terminal:

```bash
xcodebuild test \
  -project FRAME.xcodeproj -scheme FRAME \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -skipMacroValidation
```

- **Snapshots** were recorded on an iPhone 17 Pro simulator with iOS 26.2. Another device or version draws text
  slightly differently, so those tests fail there.
- **`LiveCatalogTests`** call your backend, and are skipped until one is set up.
- **`TrailerCoverageLiveTests`** check 72 films against live services. They run only with
  `TEST_RUNNER_FRAME_TRAILER_COVERAGE=1` in the environment.
- **`FrillionLayoutCaptures`** save pictures for review, and run only with `TEST_RUNNER_FRILLION_CAPTURES` set to a
  folder.

## Troubleshooting

| Problem | Cause |
|---|---|
| "FRAME's film catalog isn't connected yet." | No host or key in `Config/Local.xcconfig`, or the function has no TMDB token |
| "FRAME couldn't verify this app with its server." | The publishable key belongs to another project |
| Macro errors when building from a terminal | Add `-skipMacroValidation`, or build once in Xcode and trust the macros |
| The cinema isn't offered for a film | Expected for most films. See [CINEMA.md](CINEMA.md) |
