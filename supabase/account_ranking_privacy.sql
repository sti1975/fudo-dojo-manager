-- FUDŌ DŌJŌ manager: club-wide participant ranking and ranking privacy
-- Run in Supabase SQL Editor after account_roles_and_photo_review.sql and account_data_access.sql.

-- Existing athlete records become anonymous unless a user already opted out.
update public.dojo_data d
set payload=jsonb_set(d.payload,'{athletes}',coalesce((
  select jsonb_agg(case when not (a ? 'rankingAnonymous')
    then jsonb_set(a,'{rankingAnonymous}','true'::jsonb,true) else a end)
  from jsonb_array_elements(coalesce(d.payload->'athletes','[]'::jsonb)) a
),'[]'::jsonb),true)
where jsonb_typeof(d.payload->'athletes')='array'
  and exists(select 1 from jsonb_array_elements(d.payload->'athletes') a where not (a ? 'rankingAnonymous'));

create or replace function public.get_club_public_ranking()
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
  result jsonb;
begin
  if caller is null then raise exception 'Authentication required'; end if;
  select role into caller_role from public.club_members where user_id=caller and active=true;
  if caller_role is null or caller_role not in ('manager','vice_president','parent','athlete') then
    raise exception 'No active club membership';
  end if;
  select user_id into manager_id from public.club_members
   where role='manager' and active=true order by created_at limit 1;
  if manager_id is null then raise exception 'Club manager is not configured'; end if;
  select payload into source_payload from public.dojo_data where user_id=manager_id;
  if source_payload is null then return '[]'::jsonb; end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',a->>'id',
    'first',a->>'first',
    'last',a->>'last',
    'rank',coalesce(a->>'rank',''),
    'groups',coalesce(a->'groups',jsonb_build_array(coalesce(a->>'group',''))),
    'rankingAnonymous',coalesce((a->>'rankingAnonymous')::boolean,true),
    'points',
      coalesce((
        select sum(day_points) from (
          select t->>'date' as training_day,
            case when bool_or(r->>'status'='present')
              then max(case coalesce(t->>'type','general')
                when 'kata' then 5 when 'kumite' then 5 when 'special' then 7
                when 'event' then 7 when 'individual' then 0
                when 'combined' then 2 else 2 end)
              else min(case coalesce(t->>'type','general')
                when 'general' then -5 when 'combined' then -5 else 0 end)
            end as day_points
          from jsonb_array_elements(coalesce(source_payload->'trainings','[]'::jsonb)) t
          cross join lateral jsonb_array_elements(coalesce(t->'roster','[]'::jsonb)) r
          where coalesce((t->>'saved')::boolean,false)=true
            and coalesce(t->>'type','')<>'cancelled'
            and r->>'athleteId'=a->>'id'
            and r->>'status' in ('present','absent')
          group by t->>'date'
        ) daily
      ),0)
      + coalesce((select sum((x->>'value')::numeric) from jsonb_array_elements(coalesce(source_payload->'adjustments','[]'::jsonb)) x where x->>'athleteId'=a->>'id'),0)
      + 7*coalesce((select count(*) from jsonb_array_elements(coalesce(source_payload->'events','[]'::jsonb)) e cross join lateral jsonb_array_elements_text(coalesce(e->'athleteIds','[]'::jsonb)) v where v=a->>'id'),0)
      + 7*coalesce((select count(*) from jsonb_array_elements(coalesce(source_payload->'competitions','[]'::jsonb)) c cross join lateral jsonb_array_elements(coalesce(c->'roster','[]'::jsonb)) r where r->>'athleteId'=a->>'id'),0),
    'photo_path',case when caller_role in ('manager','vice_president') or coalesce((a->>'rankingAnonymous')::boolean,false)=false
      then (select pr.object_path from public.athlete_profile_photo_reviews pr where pr.athlete_id::text=a->>'id' and pr.status='approved' order by pr.reviewed_at desc limit 1)
      else null end
  ) order by coalesce((a->>'points')::numeric,0) desc), '[]'::jsonb)
  into result
  from jsonb_array_elements(coalesce(source_payload->'athletes','[]'::jsonb)) a
  where coalesce((a->>'active')::boolean,false)=true
    and coalesce((a->>'includePointsRanking')::boolean,true)=true;
  return result;
end;
$$;
revoke all on function public.get_club_public_ranking() from public;
grant execute on function public.get_club_public_ranking() to authenticated;

create or replace function public.set_athlete_ranking_privacy(target_athlete_id text, anonymous boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  caller uuid := auth.uid();
  caller_role text;
  manager_id uuid;
begin
  if caller is null then raise exception 'Authentication required'; end if;
  select role into caller_role from public.club_members where user_id=caller and active=true;
  if caller_role is null or caller_role not in ('manager','parent','athlete') then raise exception 'Only the manager or participant accounts can change ranking visibility'; end if;
  if caller_role in ('parent','athlete') and not exists(select 1 from public.athlete_account_links l where l.user_id=caller and l.athlete_id::text=target_athlete_id) then
    raise exception 'This athlete profile is not linked to your account';
  end if;
  select user_id into manager_id from public.club_members where role='manager' and active=true order by created_at limit 1;
  if manager_id is null then raise exception 'Club manager is not configured'; end if;
  update public.dojo_data d set payload=jsonb_set(
    d.payload,'{athletes}',
    coalesce((select jsonb_agg(case when a->>'id'=target_athlete_id
      then jsonb_set(a,'{rankingAnonymous}',to_jsonb(anonymous),true) else a end)
      from jsonb_array_elements(coalesce(d.payload->'athletes','[]'::jsonb)) a),'[]'::jsonb),true),
    updated_at=now()
  where d.user_id=manager_id;
  if not found then raise exception 'Club data not found'; end if;
end;
$$;
revoke all on function public.set_athlete_ranking_privacy(text,boolean) from public;
grant execute on function public.set_athlete_ranking_privacy(text,boolean) to authenticated;
