-- Cleanup after 20261219000000_user_accounts.sql. Reviewed, approved and applied to the live
-- project on 2026-12-21. Touches no rows.

-- 1. Remove the duplicate update triggers added on 2026-12-19. The original
--    profiles_updated_at and user_preferences_updated_at triggers stay and keep doing the job.
drop trigger if exists profiles_set_updated_at on public.profiles;
drop trigger if exists user_preferences_set_updated_at on public.user_preferences;

-- 2. Match favorite_people to your other tables: signed-out visitors get no table access.
revoke all on public.favorite_people from anon;
