-- FUDŌ DŌJŌ manager: limited self-service athlete profile updates
-- Additive; parents/athletes can change only birth, weight, phone and email.
-- Names and rank remain manager-controlled.

create or replace function public.update_linked_athlete_profile(
  target_athlete_id text,
  new_birth date,
  new_weight numeric,
  new_phone text,
  new_email text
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
  select role into role_name from public.club_members
    where user_id=caller and active=true;
  if role_name not in ('parent','athlete') then
    raise exception 'This account cannot edit athlete profile fields';
  end if;
  if not public.can_access_athlete(target_athlete_id) then
    raise exception 'Athlete profile is not linked to this account';
  end if;

  if new_birth is not null and new_birth > current_date then raise exception 'Birth date cannot be in the future'; end if;
  if new_weight is not null and (new_weight < 10 or new_weight > 300) then raise exception 'Weight must be between 10 and 300 kg'; end if;
  if new_email is not null and btrim(new_email) <> '' and lower(btrim(new_email)) !~ '^[^\\s@]+@[^\\s@]+\\.[^\\s@]+
  select user_id into manager_id from public.club_members
    where role='manager' and active=true order by created_at limit 1;
  if manager_id is null then raise exception 'Manager account is not configured'; end if;

  select payload into source_payload from public.dojo_data where user_id=manager_id for update;
  if source_payload is null then raise exception 'Club data not found'; end if;

  -- Build a new array without allowing the caller to alter name, rank, groups or status.
  select coalesce(jsonb_agg(
    case when a->>'id'=target_athlete_id then
      jsonb_set(
        jsonb_set(
          jsonb_set(
            jsonb_set(
              jsonb_set(a,'{birth}',coalesce(to_jsonb(new_birth::text),'null'::jsonb),true),
              '{weight}',coalesce(to_jsonb(new_weight),'null'::jsonb),true),
            '{weightDate}',case when new_weight is null then 'null'::jsonb else to_jsonb(current_date::text) end,true),
          '{phone}',coalesce(to_jsonb(nullif(btrim(new_phone),'')),'null'::jsonb),true),
        '{email}',coalesce(to_jsonb(nullif(lower(btrim(new_email)),'')),'null'::jsonb),true)
    else a end order by ord
  ),'[]'::jsonb) into updated_athletes
  from jsonb_array_elements(coalesce(source_payload->'athletes','[]'::jsonb))
    with ordinality as athlete_rows(a,ord);

  if not exists(select 1 from jsonb_array_elements(coalesce(source_payload->'athletes','[]'::jsonb)) a where a->>'id'=target_athlete_id) then
    raise exception 'Athlete profile not found';
  end;

  update public.dojo_data
    set payload=jsonb_set(source_payload,'{athletes}',updated_athletes,true),
        updated_at=now()
    where user_id=manager_id;

  return jsonb_build_object('ok',true);
end;
$$;

revoke all on function public.update_linked_athlete_profile(text,date,numeric,text,text) from public;
grant execute on function public.update_linked_athlete_profile(text,date,numeric,text,text) to authenticated;

-- Tighten photo object access: storage path is <uploader-uuid>/<athlete-id>/<filename>.
drop policy if exists "linked users upload their own athlete photo" on storage.objects;
create policy "linked users upload their own athlete photo" on storage.objects
for insert to authenticated with check (
  bucket_id='athlete-profile-photos'
  and (storage.foldername(name))[1]=auth.uid()::text
  and public.can_access_athlete((storage.foldername(name))[2])
);

drop policy if exists "uploader and manager read private profile photo objects" on storage.objects;
create policy "linked users read private profile photo objects" on storage.objects
for select to authenticated using (
  bucket_id='athlete-profile-photos'
  and (
    (storage.foldername(name))[1]=auth.uid()::text
    or public.is_club_manager()
    or public.can_access_athlete((storage.foldername(name))[2])
  )
);
 then raise exception 'Invalid email address'; end if;
  if length(coalesce(new_phone,'')) > 50 then raise exception 'Phone number is too long'; end if;

  select user_id into manager_id from public.club_members
    where role='manager' and active=true order by created_at limit 1;
  if manager_id is null then raise exception 'Manager account is not configured'; end if;

  select payload into source_payload from public.dojo_data where user_id=manager_id for update;
  if source_payload is null then raise exception 'Club data not found'; end if;

  -- Build a new array without allowing the caller to alter name, rank, groups or status.
  select coalesce(jsonb_agg(
    case when a->>'id'=target_athlete_id then
      jsonb_set(
        jsonb_set(
          jsonb_set(
            jsonb_set(a,'{birth}',coalesce(to_jsonb(new_birth::text),'null'::jsonb),true),
            '{weight}',coalesce(to_jsonb(new_weight),'null'::jsonb),true),
          '{phone}',coalesce(to_jsonb(nullif(btrim(new_phone),'')),'null'::jsonb),true),
        '{email}',coalesce(to_jsonb(nullif(lower(btrim(new_email)),'')),'null'::jsonb),true)
    else a end
  ),'[]'::jsonb) into updated_athletes
  from jsonb_array_elements(coalesce(source_payload->'athletes','[]'::jsonb)) a
  where (a->>'id'=target_athlete_id) or (a->>'id'<>target_athlete_id);

  if not exists(select 1 from jsonb_array_elements(coalesce(source_payload->'athletes','[]'::jsonb)) a where a->>'id'=target_athlete_id) then
    raise exception 'Athlete profile not found';
  end;

  update public.dojo_data
    set payload=jsonb_set(source_payload,'{athletes}',updated_athletes,true),
        updated_at=now()
    where user_id=manager_id;

  return jsonb_build_object('ok',true);
end;
$$;

revoke all on function public.update_linked_athlete_profile(text,date,numeric,text,text) from public;
grant execute on function public.update_linked_athlete_profile(text,date,numeric,text,text) to authenticated;

-- Tighten photo object access: storage path is <uploader-uuid>/<athlete-id>/<filename>.
drop policy if exists "linked users upload their own athlete photo" on storage.objects;
create policy "linked users upload their own athlete photo" on storage.objects
for insert to authenticated with check (
  bucket_id='athlete-profile-photos'
  and (storage.foldername(name))[1]=auth.uid()::text
  and public.can_access_athlete((storage.foldername(name))[2])
);

drop policy if exists "uploader and manager read private profile photo objects" on storage.objects;
create policy "linked users read private profile photo objects" on storage.objects
for select to authenticated using (
  bucket_id='athlete-profile-photos'
  and (
    (storage.foldername(name))[1]=auth.uid()::text
    or public.is_club_manager()
    or public.can_access_athlete((storage.foldername(name))[2])
  )
);
