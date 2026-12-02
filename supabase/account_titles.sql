-- FUDŌ DŌJŌ manager: manager-controlled account titles and public account badges.
-- Run after account_vp_edit_permissions.sql.

alter table public.user_profiles
  add column if not exists title text;

create or replace function public.guard_account_profile_title()
returns trigger
language plpgsql
security invoker
set search_path = public
as $guard$
begin
  if tg_op = 'INSERT' then
    if new.title is not null and btrim(new.title) <> ''
       and not public.is_club_manager()
       and auth.role() is distinct from 'service_role'
       and current_user not in ('postgres','supabase_admin') then
      raise exception 'Only the club manager can assign account titles';
    end if;
  elsif new.title is distinct from old.title
       and not public.is_club_manager()
       and auth.role() is distinct from 'service_role'
       and current_user not in ('postgres','supabase_admin') then
    raise exception 'Only the club manager can change account titles';
  end if;
  return new;
end;
$guard$;

drop trigger if exists guard_user_profile_title on public.user_profiles;
create trigger guard_user_profile_title
before insert or update on public.user_profiles
for each row execute function public.guard_account_profile_title();

-- Return only names and titles for active dojo accounts; never expose emails or phone numbers.
create or replace function public.get_club_account_badges()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  caller uuid := auth.uid();
  result jsonb;
begin
  if caller is null or not exists (
    select 1 from public.club_members
    where user_id=caller and active=true
  ) then
    raise exception 'An active dojo account is required';
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'user_id',m.user_id,
      'first_name',p.first_name,
      'last_name',p.last_name,
      'display_name',p.display_name,
      'title',p.title
    )
    order by coalesce(p.first_name,''),coalesce(p.last_name,'')
  ),'[]'::jsonb)
  into result
  from public.club_members m
  left join public.user_profiles p on p.user_id=m.user_id
  where m.active=true;

  return result;
end;
$$;

revoke all on function public.get_club_account_badges() from public;
grant execute on function public.get_club_account_badges() to authenticated;
