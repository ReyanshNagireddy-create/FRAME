# Contributing

Thanks for taking an interest in FRAME. This is a personal project, so please open an issue before starting anything
large.

## Reporting a problem

Include the device or simulator, the iOS version, the steps, and what you expected to see. A screenshot helps, but
please check it for personal information first. Report security problems privately: see [SECURITY.md](SECURITY.md).

## Making a change

1. Follow [docs/SETUP.md](docs/SETUP.md) to get FRAME running.
2. Create a branch from `main`.
3. For a bug, add a test that fails, then fix it.
4. Run the whole test suite.
5. Open a pull request that says what changed and why. For anything visible, add before and after screenshots.

## Conventions

- **State changes happen in reducers.** Views send actions and don't hold app logic.
- **The outside world is a dependency.** Anything that touches the network, disk, clock or notifications gets a test
  implementation.
- **Use the design system.** Colors, type and spacing come from `FRAME/Core/DesignSystem`.
- **Snapshots are reviewed, not refreshed.** Record a new reference only when the change is intended, and say so in
  the pull request.
- **Never invent data.** No placeholder ratings, dates, availability or match percentages. When something is unknown,
  say so.
- **Don't extract streams.** YouTube trailers play in YouTube's own player.
- **No secrets in the repository.** Local settings go in `Config/Local.xcconfig`, and server credentials in Supabase's
  secrets.
- **Ask before adding a dependency.** The app has three on purpose, plus one for tests.

## Licensing

FRAME doesn't have an open-source license. By opening a pull request you confirm that the work is yours to
contribute, and you agree that it may be used in FRAME.
