-- FUDŌ DŌJŌ manager: limited self-service athlete profile updates.
-- Parents/athletes can change only weight and phone. Login email and all administrative/sport data remain manager-controlled.

create or replace function public.update_linked_athlete_profile(
  target_athlete_id text,
  new_weight numeric,
  new_phone text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  caller uuid := auth.uid();
  manager_id uuid;
  role_name text;
  source_payload jsonb;
  updated_athletes jsonb;
begin
  if caller is null then raise exception 'Authentication required'; end if;

  select role into role_name
  from public.club_members
  where user_id=caller and active=true;

  if role_name not in ('parent','athlete') then
    raise exception 'This account cannot edit athlete profile fields';
  end if;

  if not public.can_access_athlete(target_athlete_id) then
    raise exception 'Athlete profile is not linked to this account';
  end if;

  if new_weight is not null and (new_weight < 10 or new_weight > 300) then
    raise exception 'Weight must be between 10 and 300 kg';
  end if;
  if length(coalesce(new_phone,'')) > 50 then
    raise exception 'Phone number is too long';
  end if;

  select user_id into manager_id
  from public.club_members
  where role='manager' and active=true
  order by created_at
  limit 1;

  if manager_id is null then raise exception 'Manager account is not configured'; end if;

  select payload into source_payload
  from public.dojo_data
  where user_id=manager_id
  for update;

  if source_payload is null then raise exception 'Club data not found'; end if;

  select coalesce(jsonb_agg(
    case when a->>'id'=target_athlete_id then
      jsonb_set(
        jsonb_set(
          jsonb_set(a,'{weight}',coalesce(to_jsonb(new_weight),'null'::jsonb),true),
          '{weightDate}',case when new_weight is null then 'null'::jsonb else to_jsonb(current_date::text) end,true
        ),
        '{phone}',coalesce(to_jsonb(nullif(btrim(new_phone),'')),'null'::jsonb),true
      )
    else a end
    order by ord
  ),'[]'::jsonb) into updated_athletes
  from jsonb_array_elements(coalesce(source_payload->'athletes','[]'::jsonb))
    with ordinality as athlete_rows(a,ord);

  if not exists(
    select 1 from jsonb_array_elements(coalesce(source_payload->'athletes','[]'::jsonb)) a
    where a->>'id'=target_athlete_id
  ) then
    raise exception 'Athlete profile not found';
  end if;

  update public.dojo_data
  set payload=jsonb_set(source_payload,'{athletes}',updated_athletes,true),
      updated_at=now()
  where user_id=manager_id;

  return jsonb_build_object('ok',true);
end;
$$;

revoke all on function public.update_linked_athlete_profile(text,numeric,text) from public;
grant execute on function public.update_linked_athlete_profile(text,numeric,text) to authenticated;
