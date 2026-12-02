-- Vice-president payment confirmation RPC.
-- Allows payment records to change, without granting access to the full dojo_data UPDATE policy.

create or replace function public.set_club_payment(
  target_athlete_id text,
  target_month text,
  is_paid boolean,
  paid_amount numeric default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  caller uuid := auth.uid();
  manager_id uuid;
  caller_role text;
  source_payload jsonb;
  payments jsonb;
  payment_id text;
begin
  if caller is null then raise exception 'Authentication required'; end if;

  select role into caller_role from public.club_members
  where user_id=caller and active=true;
  if caller_role is distinct from 'vice_president' then
    raise exception 'Only the vice president can confirm club payments';
  end if;

  if target_month is null or target_month !~ '^[0-9]{4}-[0-9]{2}$' then
    raise exception 'Month must be YYYY-MM';
  end if;
  if substring(target_month from 6 for 2)::integer not between 1 and 12 then
    raise exception 'Month must be between 01 and 12';
  end if;
  if is_paid is null then raise exception 'Payment status is required'; end if;

  if is_paid and (paid_amount is null or paid_amount < 0 or paid_amount > 100000) then
    raise exception 'Enter a valid payment amount';
  end if;

  select user_id into manager_id from public.club_members
  where role='manager' and active=true order by created_at limit 1;
  if manager_id is null then raise exception 'Manager account is not configured'; end if;

  select payload into source_payload from public.dojo_data
  where user_id=manager_id for update;
  if source_payload is null then raise exception 'Club data not found'; end if;

  if not exists(select 1 from jsonb_array_elements(coalesce(source_payload->'athletes','[]'::jsonb)) a where a->>'id'=target_athlete_id) then
    raise exception 'Athlete profile not found';
  end if;

  if is_paid then
    select coalesce(x->>'id',gen_random_uuid()::text) into payment_id
    from jsonb_array_elements(coalesce(source_payload->'payments','[]'::jsonb)) x
    where x->>'athleteId'=target_athlete_id and x->>'month'=target_month
    limit 1;
    payment_id:=coalesce(payment_id,gen_random_uuid()::text);
    select coalesce(jsonb_agg(x order by ord),'[]'::jsonb) into payments
    from jsonb_array_elements(coalesce(source_payload->'payments','[]'::jsonb)) with ordinality as p(x,ord)
    where not (x->>'athleteId'=target_athlete_id and x->>'month'=target_month);
    payments:=payments||jsonb_build_array(jsonb_build_object(
      'id',payment_id,'athleteId',target_athlete_id,'month',target_month,
      'amount',paid_amount,'date',current_date::text
    ));
  else
    select coalesce(jsonb_agg(x order by ord),'[]'::jsonb) into payments
    from jsonb_array_elements(coalesce(source_payload->'payments','[]'::jsonb)) with ordinality as p(x,ord)
    where not (x->>'athleteId'=target_athlete_id and x->>'month'=target_month);
  end if;

  update public.dojo_data
  set payload=jsonb_set(source_payload,'{payments}',payments,true),updated_at=now()
  where user_id=manager_id;

  return jsonb_build_object('ok',true,'paid',is_paid);
end;
$$;

revoke all on function public.set_club_payment(text,text,boolean,numeric) from public;
grant execute on function public.set_club_payment(text,text,boolean,numeric) to authenticated;
