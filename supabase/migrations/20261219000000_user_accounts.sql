-- FRAME user accounts, for the production email sign-in.
--
-- Applied to the live project on 2026-12-19, after review. Notes found afterwards (comments only;
-- the SQL below is unchanged):
--   * Step 4 duplicates two existing triggers. The first migration already created
--     profiles_updated_at and user_preferences_updated_at, so profiles_set_updated_at and
--     user_preferences_set_updated_at are redundant. Harmless: both set updated_at = now().
--   * favorite_people keeps Supabase's default grants to anon (the first migration revoked anon on
--     its seven tables). Row level security still gives anon no rows, since its only policy is for
--     authenticated viewers.
--   Both were cleaned up on 2026-12-21 by 20261221000000_accounts_cleanup.sql.
--
-- Additive only. This migration contains no DROP, DELETE, TRUNCATE or UPDATE, and never replaces
-- an existing object: every step first checks whether its object already exists and skips it if
-- so. Existing tables, rows, policies and functions are left exactly as they are. Running it twice
-- changes nothing the second time.
--
-- Every new table keeps row level security: a signed-in viewer reads and writes only their own rows.

-- 1. Profiles: a username and a profile-picture path. New columns are empty (null) for any
--    existing rows. The format rule is NOT VALID, so it is never checked against existing rows,
--    only against new or edited ones. Nulls never clash in the unique index.
alter table public.profiles add column if not exists username text;
alter table public.profiles add column if not exists avatar_path text;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'profiles_username_format') then
    alter table public.profiles
      add constraint profiles_username_format check (username ~ '^[a-z0-9_]{3,20}$') not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'profiles_avatar_path_length') then
    alter table public.profiles
      add constraint profiles_avatar_path_length check (char_length(avatar_path) <= 200) not valid;
  end if;
end
$$;

create unique index if not exists profiles_username_key on public.profiles (username);

-- 2. Preferences: how adventurous recommendations should be. Existing rows get 'balanced'.
alter table public.user_preferences add column if not exists discovery text not null default 'balanced';

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'user_preferences_discovery') then
    alter table public.user_preferences
      add constraint user_preferences_discovery check (discovery in ('familiar', 'balanced', 'adventurous')) not valid;
  end if;
end
$$;

-- 3. Favorite actors and directors: a new table holding TMDB person ids only.
create table if not exists public.favorite_people (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  provider text not null default 'tmdb' check (provider = 'tmdb'),
  provider_person_id text not null check (char_length(provider_person_id) between 1 and 64),
  role public.person_role not null check (role in ('actor', 'director')),
  added_at timestamptz not null default now(),
  primary key (user_id, provider, provider_person_id, role)
);

alter table public.favorite_people enable row level security;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'favorite_people' and policyname = 'Viewers manage their favorite people'
  ) then
    create policy "Viewers manage their favorite people"
      on public.favorite_people for all to authenticated
      using ((select auth.uid()) = user_id)
      with check ((select auth.uid()) = user_id);
  end if;
end
$$;

-- 4. Keep updated_at current on profiles and preferences, using the existing set_updated_at().
do $$
begin
  if not exists (select 1 from pg_trigger where tgname = 'profiles_set_updated_at') then
    create trigger profiles_set_updated_at before update on public.profiles
      for each row execute function public.set_updated_at();
  end if;
  if not exists (select 1 from pg_trigger where tgname = 'user_preferences_set_updated_at') then
    create trigger user_preferences_set_updated_at before update on public.user_preferences
      for each row execute function public.set_updated_at();
  end if;
end
$$;

-- 5. Every new account gets its own (empty) profile and preferences rows. The function only
--    inserts, and skips rows that already exist. It is created only if no function of that name
--    exists, and it can't be called through the API.
do $$
begin
  if not exists (
    select 1 from pg_proc where proname = 'handle_new_user' and pronamespace = 'public'::regnamespace
  ) then
    execute $fn$
      create function public.handle_new_user()
      returns trigger
      language plpgsql
      security definer
      set search_path = ''
      as $body$
      begin
        insert into public.profiles (id) values (new.id) on conflict (id) do nothing;
        insert into public.user_preferences (user_id) values (new.id) on conflict (user_id) do nothing;
        return new;
      end;
      $body$
    $fn$;
    revoke execute on function public.handle_new_user() from public, anon, authenticated;
  end if;

  if not exists (select 1 from pg_trigger where tgname = 'on_auth_user_created') then
    create trigger on_auth_user_created
      after insert on auth.users
      for each row execute function public.handle_new_user();
  end if;
end
$$;

-- 6. Private profile pictures, stored at avatars/<user id>/<file>. Created only if no bucket
--    named 'avatars' exists; an existing bucket is left untouched.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 2097152, array['image/jpeg', 'image/png'])
on conflict (id) do nothing;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'Viewers read their avatar') then
    create policy "Viewers read their avatar"
      on storage.objects for select to authenticated
      using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'Viewers upload their avatar') then
    create policy "Viewers upload their avatar"
      on storage.objects for insert to authenticated
      with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'Viewers replace their avatar') then
    create policy "Viewers replace their avatar"
      on storage.objects for update to authenticated
      using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
      with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'Viewers delete their avatar') then
    create policy "Viewers delete their avatar"
      on storage.objects for delete to authenticated
      using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
  end if;
end
$$;
