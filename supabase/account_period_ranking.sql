-- FUDŌ DŌJŌ manager: club-wide ranking for the selected accounting period.
-- Run in Supabase SQL Editor after account_ranking_privacy.sql.
-- Supported periods: year, month, q1 (Dec-Feb), q2 (Mar-May), june, q3 (Sep-Nov), all.

create or replace function public.get_club_public_ranking_for_period(
  p_period text default 'year',
  p_year integer default extract(year from current_date)::integer,
  p_month integer default extract(month from current_date)::integer
)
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
  v_from date := null;
  v_to date := null;
begin
  if caller is null then raise exception 'Authentication required'; end if;
  select role into caller_role from public.club_members where user_id=caller and active=true;
  if caller_role is null or caller_role not in ('manager','vice_president','parent','athlete') then
    raise exception 'No active club membership';
  end if;
  if p_year < 2000 or p_year > 2100 then raise exception 'Invalid year'; end if;

  case coalesce(p_period,'year')
    when 'all' then null;
    when 'year' then
      v_from := make_date(p_year,1,1); v_to := make_date(p_year,12,31);
    when 'month' then
      if p_month < 1 or p_month > 12 then raise exception 'Invalid month'; end if;
      v_from := make_date(p_year,p_month,1);
      v_to := (v_from + interval '1 month' - interval '1 day')::date;
    when 'q1' then
      v_from := make_date(p_year-1,12,1); v_to := make_date(p_year,3,1)-1;
    when 'q2' then
      v_from := make_date(p_year,3,1); v_to := make_date(p_year,6,1)-1;
    when 'june' then
      v_from := make_date(p_year,6,1); v_to := make_date(p_year,7,1)-1;
    when 'q3' then
      v_from := make_date(p_year,9,1); v_to := make_date(p_year,12,1)-1;
    else raise exception 'Unsupported ranking period';
  end case;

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
            and (v_from is null or (t->>'date')::date>=v_from)
            and (v_to is null or (t->>'date')::date<=v_to)
          group by t->>'date'
        ) daily
      ),0)
      + coalesce((select sum((x->>'value')::numeric) from jsonb_array_elements(coalesce(source_payload->'adjustments','[]'::jsonb)) x
          where x->>'athleteId'=a->>'id'
            and (v_from is null or (x->>'date')::date>=v_from)
            and (v_to is null or (x->>'date')::date<=v_to)),0)
      + 7*coalesce((select count(*) from jsonb_array_elements(coalesce(source_payload->'events','[]'::jsonb)) e
          cross join lateral jsonb_array_elements_text(coalesce(e->'athleteIds','[]'::jsonb)) v
          where v=a->>'id'
            and (v_from is null or (e->>'date')::date>=v_from)
            and (v_to is null or (e->>'date')::date<=v_to)),0)
      + 7*coalesce((select count(*) from jsonb_array_elements(coalesce(source_payload->'competitions','[]'::jsonb)) c
          cross join lateral jsonb_array_elements(coalesce(c->'roster','[]'::jsonb)) r
          where r->>'athleteId'=a->>'id'
            and (v_from is null or (c->>'date')::date>=v_from)
            and (v_to is null or (c->>'date')::date<=v_to)),0),
    'photo_path',case when caller_role in ('manager','vice_president') or coalesce((a->>'rankingAnonymous')::boolean,false)=false
      then (select pr.object_path from public.athlete_profile_photo_reviews pr
        where pr.athlete_id::text=a->>'id' and pr.status='approved'
        order by pr.reviewed_at desc limit 1)
      else null end
  ) order by a->>'last',a->>'first'), '[]'::jsonb)
  into result
  from jsonb_array_elements(coalesce(source_payload->'athletes','[]'::jsonb)) a
  where coalesce((a->>'active')::boolean,false)=true
    and coalesce((a->>'includePointsRanking')::boolean,true)=true;
  return result;
end;
$$;

revoke all on function public.get_club_public_ranking_for_period(text,integer,integer) from public;
grant execute on function public.get_club_public_ranking_for_period(text,integer,integer) to authenticated;
