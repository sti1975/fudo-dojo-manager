-- FUDŌ DŌJŌ manager: account names and full vice-president editing
-- Apply after account_data_access.sql and account_roles_and_photo_review.sql.

alter table public.user_profiles
  add column if not exists first_name text,
  add column if not exists last_name text;

-- Managers may create profile rows for invited accounts when correcting account names.
drop policy if exists "manager creates account profiles" on public.user_profiles;
create policy "manager creates account profiles" on public.user_profiles
for insert to authenticated with check (public.is_club_manager());

-- Vice president is a trusted full editor of club data, but cannot administer accounts.
-- Permit realtime SELECT of the manager's single shared data row; writes go through the RPC below.
drop policy if exists "vice president reads manager club data" on public.dojo_data;
create policy "vice president reads manager club data" on public.dojo_data
for select to authenticated using (
  public.current_club_role() = 'vice_president'
  and user_id = (
    select m.user_id from public.club_members m
    where m.role = 'manager' and m.active = true
    order by m.created_at limit 1
  )
);

create or replace function public.get_club_data_owner()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  caller uuid := auth.uid();
  manager_id uuid;
  data_updated_at timestamptz;
begin
  if caller is null or public.current_club_role() is distinct from 'vice_president' then
    raise exception 'Only an active vice president can resolve the club data owner';
  end if;

  select user_id into manager_id
  from public.club_members
  where role = 'manager' and active = true
  order by created_at limit 1;

  if manager_id is null then raise exception 'Club manager is not configured'; end if;

  select updated_at into data_updated_at
  from public.dojo_data where user_id = manager_id;

  if data_updated_at is null then raise exception 'Club data not found'; end if;

  return jsonb_build_object('owner_id', manager_id, 'updated_at', data_updated_at);
end;
$$;

create or replace function public.save_club_data_for_account(new_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  caller uuid := auth.uid();
  manager_id uuid;
  data_updated_at timestamptz := now();
begin
  if caller is null or public.current_club_role() is distinct from 'vice_president' then
    raise exception 'Only an active vice president can edit club data';
  end if;
  if new_payload is null or jsonb_typeof(new_payload) is distinct from 'object' then
    raise exception 'Club data payload must be a JSON object';
  end if;

  select user_id into manager_id
  from public.club_members
  where role = 'manager' and active = true
  order by created_at limit 1;

  if manager_id is null then raise exception 'Club manager is not configured'; end if;

  update public.dojo_data
  set payload = new_payload, updated_at = data_updated_at
  where user_id = manager_id;

  if not found then raise exception 'Club data not found'; end if;

  return jsonb_build_object('ok', true, 'updated_at', data_updated_at);
end;
$$;

revoke all on function public.get_club_data_owner() from public;
revoke all on function public.save_club_data_for_account(jsonb) from public;
grant execute on function public.get_club_data_owner() to authenticated;
grant execute on function public.save_club_data_for_account(jsonb) to authenticated;
