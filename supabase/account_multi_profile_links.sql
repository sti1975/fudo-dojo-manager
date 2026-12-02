-- FUDŌ DŌJŌ manager: allow linked vice-president accounts to access their linked athlete profiles.
-- This keeps one primary account role while supporting multiple athlete links (self + children).
-- Run in Supabase SQL Editor after account_roles_and_photo_review.sql.

create or replace function public.can_access_athlete(target_athlete_id text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(public.is_club_manager(), false)
    or exists (
      select 1
      from public.athlete_account_links l
      join public.club_members m
        on m.user_id = l.user_id
       and m.active = true
      where l.user_id = auth.uid()
        and l.athlete_id = target_athlete_id
        and m.role in ('parent', 'athlete', 'vice_president')
    )
$$;

grant execute on function public.can_access_athlete(text) to authenticated;
