drop function if exists public.get_club_account_badges();

create function public.get_club_account_badges()
returns table (
  first_name text,
  last_name text,
  display_name text,
  title text,
  role text
)
language sql
stable
security definer
set search_path = public
as $$
  select
    up.first_name::text,
    up.last_name::text,
    up.display_name::text,
    up.title::text,
    cm.role::text
  from public.club_members cm
  left join public.user_profiles up
    on up.user_id = cm.user_id
  where cm.active = true
  order by up.last_name, up.first_name;
$$;

grant execute on function public.get_club_account_badges()
to authenticated;

notify pgrst, 'reload schema';
