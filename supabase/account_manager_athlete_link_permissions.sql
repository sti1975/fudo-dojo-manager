-- FUDŌ DŌJŌ manager: allow manager to link their own athlete profile.
-- Fixes "permission denied for table athlete_account_links".
-- RLS still restricts link mutations to the active manager.

grant select, insert, update, delete
on table public.athlete_account_links
to authenticated;

drop policy if exists "manager administers athlete links"
on public.athlete_account_links;

create policy "manager administers athlete links"
on public.athlete_account_links
for all
to authenticated
using (public.is_club_manager())
with check (public.is_club_manager());

-- Keep self/parent link visibility for account holders.
drop policy if exists "account sees own athlete links"
on public.athlete_account_links;

create policy "account sees own athlete links"
on public.athlete_account_links
for select
to authenticated
using (user_id = auth.uid());
