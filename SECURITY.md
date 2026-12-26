# Security

## Reporting a vulnerability

Please report it privately. On this repository's **Security** tab, choose **Report a vulnerability**. Don't open a
public issue. Include what you found, how to reproduce it, and what it could affect.

This is a personal project, so there is no guaranteed response time, but reports are read and taken seriously.

## Supported versions

Fixes are made to the latest version on `main`.

## How FRAME handles credentials

| Credential | Where it lives | In the app or repository? |
|---|---|---|
| TMDB access token | Supabase function secret | No |
| Supabase secret or service-role key | Supabase only. `delete-account` reads it on the server | No |
| Supabase publishable key | `Config/Local.xcconfig` on the developer's Mac | In a built app, by design. Not in the repository |

A publishable key identifies a project and isn't a password. What protects data is:

- **the catalog function**, which accepts only listed routes and parameters, and limits each caller's rate;
- **row level security** on every table, so a signed-in viewer can reach only their own rows.

The rate limit is kept in memory per function instance. It stops runaway clients, but it isn't a defence against a
determined attack.

## Data on the device

Version 1.0 has no sign-in. Profiles, ratings, history and game progress are files in the app's own container,
protected by iOS. FRAME has no analytics, advertising or tracking code.

## If you fork or deploy FRAME

- Never put a secret key in the app, in an `.xcconfig` file or in Git.
- Use your own Supabase project and TMDB token.
- If a credential is ever committed, rotate it first. Removing it from the history isn't enough.
