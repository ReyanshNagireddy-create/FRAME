-- FRAME user data.
--
-- The metadata provider (TMDB today) is the source of truth for every title and person.
-- These tables hold only what is FRAME's own: a viewer's lists, ratings, history, follows and
-- preferences, keyed by provider + media type + provider id. No catalog metadata is copied here,
-- which keeps FRAME inside TMDB's caching terms and makes a provider switch a data migration of
-- ids rather than of content.

create type public.media_type as enum ('movie', 'tv');
create type public.person_role as enum ('director', 'actor', 'creator', 'writer', 'other');

create function public.set_updated_at() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- One row per viewer.
create table public.profiles (
  id uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  display_name text check (char_length(display_name) <= 80),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.user_preferences (
  user_id uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  favorite_genres text[] not null default '{}',
  quality_weights jsonb not null default '{}'::jsonb,
  languages text[] not null default '{}',
  region text check (region ~ '^[A-Z]{2}$'),
  onboarding_completed boolean not null default false,
  updated_at timestamptz not null default now()
);

create table public.watchlist_items (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  provider text not null default 'tmdb' check (provider in ('tmdb')),
  media_type public.media_type not null,
  provider_id text not null check (char_length(provider_id) between 1 and 64),
  added_at timestamptz not null default now(),
  primary key (user_id, provider, media_type, provider_id)
);

create table public.favorite_titles (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  provider text not null default 'tmdb' check (provider in ('tmdb')),
  media_type public.media_type not null,
  provider_id text not null check (char_length(provider_id) between 1 and 64),
  added_at timestamptz not null default now(),
  primary key (user_id, provider, media_type, provider_id)
);

create table public.title_ratings (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  provider text not null default 'tmdb' check (provider in ('tmdb')),
  media_type public.media_type not null,
  provider_id text not null check (char_length(provider_id) between 1 and 64),
  rating smallint not null check (rating between 1 and 10),
  rated_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, provider, media_type, provider_id)
);

-- A viewer may watch the same title (or episode) more than once.
create table public.viewing_history (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  provider text not null default 'tmdb' check (provider in ('tmdb')),
  media_type public.media_type not null,
  provider_id text not null check (char_length(provider_id) between 1 and 64),
  season_number integer check (season_number >= 0),
  episode_number integer check (episode_number >= 0),
  watched_at timestamptz not null default now(),
  check (media_type = 'tv' or (season_number is null and episode_number is null))
);
create index viewing_history_user_watched_idx on public.viewing_history (user_id, watched_at desc);

create table public.followed_people (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  provider text not null default 'tmdb' check (provider in ('tmdb')),
  provider_person_id text not null check (char_length(provider_person_id) between 1 and 64),
  role public.person_role not null default 'other',
  followed_at timestamptz not null default now(),
  primary key (user_id, provider, provider_person_id)
);

create trigger profiles_updated_at before update on public.profiles
  for each row execute function public.set_updated_at();
create trigger user_preferences_updated_at before update on public.user_preferences
  for each row execute function public.set_updated_at();
create trigger title_ratings_updated_at before update on public.title_ratings
  for each row execute function public.set_updated_at();

-- Row level security: every row belongs to exactly one viewer (anonymous viewers included).
alter table public.profiles enable row level security;
alter table public.user_preferences enable row level security;
alter table public.watchlist_items enable row level security;
alter table public.favorite_titles enable row level security;
alter table public.title_ratings enable row level security;
alter table public.viewing_history enable row level security;
alter table public.followed_people enable row level security;

create policy "Viewers manage their profile" on public.profiles
  for all to authenticated
  using ((select auth.uid()) = id) with check ((select auth.uid()) = id);

create policy "Viewers manage their preferences" on public.user_preferences
  for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

create policy "Viewers manage their watchlist" on public.watchlist_items
  for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

create policy "Viewers manage their favorites" on public.favorite_titles
  for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

create policy "Viewers manage their ratings" on public.title_ratings
  for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

create policy "Viewers manage their history" on public.viewing_history
  for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

create policy "Viewers manage who they follow" on public.followed_people
  for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

-- Signed-out callers get nothing; signed-in callers are still limited by the policies above.
revoke all on public.profiles, public.user_preferences, public.watchlist_items,
  public.favorite_titles, public.title_ratings, public.viewing_history, public.followed_people
  from anon;
