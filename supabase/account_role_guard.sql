-- Protect the manager role from accidental promotion/demotion through the browser API.
-- Owner bootstrap and trusted service-role operations remain possible.

create or replace function public.guard_manager_membership()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if (
    (tg_op='INSERT' and new.role='manager')
    or (tg_op='UPDATE' and (old.role='manager' or new.role='manager'))
    or (tg_op='DELETE' and old.role='manager')
  ) and auth.role() is distinct from 'service_role'
    and current_user not in ('postgres','supabase_admin') then
    raise exception 'Manager role changes require trusted administrative setup';
  end if;

  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;

drop trigger if exists protect_manager_membership on public.club_members;
create trigger protect_manager_membership
before insert or update or delete on public.club_members
for each row execute function public.guard_manager_membership();
