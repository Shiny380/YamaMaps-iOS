# iOS profile implementation plan

## Scope

Implement the optional Yama profile feature on the existing Profile main-menu tab, matching the
Android behavior and the server-side `public.profiles` / `avatars` contract.

The feature intentionally excludes document-sharing user search. Created/updated timestamps are not
part of the iOS profile model or UI.

## Backend contract

Profile fields used by iOS:

- `id`
- `username`
- `display_name`
- `avatar_path`
- `bio`
- `website_url`

Profiles are accessed through the existing Supabase client using PostgREST. Avatars are uploaded
directly to the public `avatars` bucket under `{auth.uid()}/...`.

## Architecture

New feature folder:

~~~text
yama/Profile/
~~~

with models, validation, cache, avatar cache/processing, repository, screen model and SwiftUI screen.

The repository retains the existing Supabase client. Profile reads are cache-first. PostgREST
automatic retry is disabled for profile GETs because Yama already has an explicit offline fallback.

Direct Supabase requests report transport success/failure into the existing
`ServerConnectionMonitor` so the Profile tab participates in the same offline state as the rest of
the app.

## Offline behavior

- Cached profile state distinguishes unknown / confirmed no-profile / cached profile.
- Cached profile data and cached avatar bytes remain visible offline.
- Create/edit/delete/avatar mutation controls are disabled while offline.
- No offline mutation queue is maintained.
- Failed online saves retain the edit draft for retry.

## Validation

- Username: lowercase ASCII letters, digits and underscore only.
- Username is capped to 30 characters while typing and validated to 3-30 characters before save.
- Display name max 50 Unicode scalar values.
- Bio max 250 Unicode scalar values.
- Website max 250 Unicode scalar values.
- Optional blank values are stored as SQL null.
- Reserved usernames remain server-authoritative.

## Avatars

Use native `PhotosPicker`.

Selected images are normalized through `UIImage`, scaled to a maximum 1024 px dimension and encoded
as JPEG with descending quality until <= 5 MiB.

Immutable object paths:

~~~text
{user-id}/{UUID}.jpg
~~~

Replacement lifecycle:

1. Upload new candidate object.
2. Update `profiles.avatar_path`.
3. Persist profile and avatar caches.
4. Best-effort delete the previous object and previous cached bytes.

A failed profile-row update removes the candidate object.

Avatar bytes are cached under the application's caches directory for offline display.

## Account deletion

The existing account-local-data cleaner also clears this user's profile cache and cached avatar
files after successful account deletion.

## Testing

Unit tests cover validation, cache representation, avatar sizing, write-error classification and
repository avatar lifecycle. The app should then be verified with the existing Xcode build/test
commands from `AGENTS.md`.
