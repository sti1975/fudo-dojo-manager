-- FUDŌ DŌJŌ manager: shared read access for delegated club accounts
-- Additive migration. The manager's existing dojo_data row remains the source of truth.
-- Run only after account_roles_and_photo_review.sql and after assigning the manager role.
-- This function exposes only linked athletes to parent/athlete accounts; vice president is read-only.

create or replace function public.get_club_data_for_account()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  caller uuid := auth.uid();
  caller_role text;
  manager_id uuid;
  source_payload jsonb;
  linked_ids text[];
  filtered jsonb;
begin
  if caller is null then
    raise exception 'Authentication required';
  end if;

  select role into caller_role
  from public.club_members
  where user_id = caller and active = true;

  if caller_role is null then
    raise exception 'No active club membership';
  end if;

  select user_id into manager_id
  from public.club_members
  where role = 'manager' and active = true
  order by created_at
  limit 1;

  if manager_id is null then
    raise exception 'Club manager is not configured';
  end if;

  select payload into source_payload
  from public.dojo_data
  where user_id = manager_id;

  if source_payload is null then
    return jsonb_build_object(
      'role', caller_role,
      'payload', jsonb_build_object(
        'athletes','[]'::jsonb,'trainings','[]'::jsonb,
        'adjustments','[]'::jsonb,'events','[]'::jsonb,
        'competitions','[]'::jsonb,'payments','[]'::jsonb,
        'settings',jsonb_build_object('monthlyFee',180)
      )
    );
  end if;

  if caller_role in ('manager','vice_president') then
    return jsonb_build_object('role',caller_role,'payload',source_payload);
  end if;

  select coalesce(array_agg(athlete_id), array[]::text[])
  into linked_ids
  from public.athlete_account_links
  where user_id = caller
    and (relationship = 'self' or not public.is_athlete_adult(athlete_id));

  filtered := jsonb_set(source_payload, '{athletes}',
    coalesce((select jsonb_agg(a) from jsonb_array_elements(coalesce(source_payload->'athletes','[]'::jsonb)) a
      where a->>'id' = any(linked_ids)), '[]'::jsonb), true);

  filtered := jsonb_set(filtered, '{trainings}',
    coalesce((select jsonb_agg(
      jsonb_set(t, '{roster}',
        coalesce((select jsonb_agg(r) from jsonb_array_elements(coalesce(t->'roster','[]'::jsonb)) r
          where r->>'athleteId' = any(linked_ids)), '[]'::jsonb), true))
      from jsonb_array_elements(coalesce(source_payload->'trainings','[]'::jsonb)) t
      where exists (select 1 from jsonb_array_elements(coalesce(t->'roster','[]'::jsonb)) r
        where r->>'athleteId' = any(linked_ids))), '[]'::jsonb), true);

  filtered := jsonb_set(filtered, '{adjustments}',
    coalesce((select jsonb_agg(x) from jsonb_array_elements(coalesce(source_payload->'adjustments','[]'::jsonb)) x
      where x->>'athleteId' = any(linked_ids)), '[]'::jsonb), true);

  filtered := jsonb_set(filtered, '{payments}',
    coalesce((select jsonb_agg(x) from jsonb_array_elements(coalesce(source_payload->'payments','[]'::jsonb)) x
      where x->>'athleteId' = any(linked_ids)), '[]'::jsonb), true);

  filtered := jsonb_set(filtered, '{events}',
    coalesce((select jsonb_agg(jsonb_set(e, '{athleteIds}',
      coalesce((select jsonb_agg(v) from jsonb_array_elements_text(coalesce(e->'athleteIds','[]'::jsonb)) v
        where v = any(linked_ids)), '[]'::jsonb), true))
      from jsonb_array_elements(coalesce(source_payload->'events','[]'::jsonb)) e
      where exists (select 1 from jsonb_array_elements_text(coalesce(e->'athleteIds','[]'::jsonb)) v
        where v = any(linked_ids))), '[]'::jsonb), true);

  filtered := jsonb_set(filtered, '{competitions}',
    coalesce((select jsonb_agg(jsonb_set(c, '{roster}',
      coalesce((select jsonb_agg(r) from jsonb_array_elements(coalesce(c->'roster','[]'::jsonb)) r
        where r->>'athleteId' = any(linked_ids)), '[]'::jsonb), true))
      from jsonb_array_elements(coalesce(source_payload->'competitions','[]'::jsonb)) c
      where exists (select 1 from jsonb_array_elements(coalesce(c->'roster','[]'::jsonb)) r
        where r->>'athleteId' = any(linked_ids))), '[]'::jsonb), true);

  -- Do not return club-wide settings (such as payment configuration) to linked accounts.
  filtered := jsonb_set(filtered, '{settings}', jsonb_build_object('monthlyFee',coalesce(source_payload#>'{settings,monthlyFee}','180'::jsonb)), true);
  return jsonb_build_object('role',caller_role,'payload',filtered);
end;
$$;

revoke all on function public.get_club_data_for_account() from public;
grant execute on function public.get_club_data_for_account() to authenticated;
