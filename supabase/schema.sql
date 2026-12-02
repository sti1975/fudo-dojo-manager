-- FUDŌ DŌJŌ manager: cloud synchronization
-- Run this once in Supabase Dashboard > SQL Editor.

create table if not exists public.dojo_data (
  user_id uuid primary key references auth.users(id) on delete cascade,
  payload jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.dojo_data enable row level security;

drop policy if exists "Users can read their own dojo data" on public.dojo_data;
create policy "Users can read their own dojo data"
  on public.dojo_data for select
  to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Users can insert their own dojo data" on public.dojo_data;
create policy "Users can insert their own dojo data"
  on public.dojo_data for insert
  to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "Users can update their own dojo data" on public.dojo_data;
create policy "Users can update their own dojo data"
  on public.dojo_data for update
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

grant select, insert, update on public.dojo_data to authenticated;

-- Enable live updates for other devices (safe to run more than once).
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'dojo_data'
  ) then
    alter publication supabase_realtime add table public.dojo_data;
  end if;
end
$$;
