-- FUDŌ DŌJŌ manager: role-based accounts and profile-photo moderation
-- Safe additive migration: does not alter or delete existing dojo_data rows.
-- Run in Supabase SQL Editor after reviewing the deployment notes.

create table if not exists public.club_members (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('manager','vice_president','parent','athlete')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.user_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  phone text,
  email text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Links an authenticated parent/athlete account to an existing athlete record
-- in the app's current data model (athlete IDs are stored as text in JSON).
create table if not exists public.athlete_account_links (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  athlete_id text not null,
  relationship text not null check (relationship in ('self','parent','guardian')),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique(user_id, athlete_id)
);

create table if not exists public.athlete_profile_photo_reviews (
  id uuid primary key default gen_random_uuid(),
  athlete_id text not null,
  uploaded_by uuid not null references auth.users(id) on delete cascade,
  object_path text not null unique,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  moderator_id uuid references auth.users(id) on delete set null,
  moderation_note text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);

create index if not exists athlete_account_links_user_idx on public.athlete_account_links(user_id);
create index if not exists athlete_account_links_athlete_idx on public.athlete_account_links(athlete_id);
create index if not exists photo_reviews_status_idx on public.athlete_profile_photo_reviews(status);

create or replace function public.current_club_role()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select role from public.club_members
  where user_id = auth.uid() and active = true
  limit 1
$$;

create or replace function public.is_club_manager()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(public.current_club_role() = 'manager', false)
$$;

create or replace function public.can_access_athlete(target_athlete_id text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(public.is_club_manager(), false)
    or exists (
      select 1 from public.athlete_account_links l
      join public.club_members m on m.user_id = l.user_id and m.active = true
      where l.user_id = auth.uid()
        and l.athlete_id = target_athlete_id
        and m.role in ('parent','athlete')
    )
$$;

alter table public.club_members enable row level security;
alter table public.user_profiles enable row level security;
alter table public.athlete_account_links enable row level security;
alter table public.athlete_profile_photo_reviews enable row level security;

drop policy if exists "members can read own membership" on public.club_members;
create policy "members can read own membership" on public.club_members
for select to authenticated using (user_id = auth.uid() or public.is_club_manager());

drop policy if exists "manager manages club memberships" on public.club_members;
create policy "manager manages club memberships" on public.club_members
for all to authenticated using (public.is_club_manager()) with check (public.is_club_manager());

drop policy if exists "profile owner or manager reads profile" on public.user_profiles;
create policy "profile owner or manager reads profile" on public.user_profiles
for select to authenticated using (user_id = auth.uid() or public.is_club_manager());

drop policy if exists "profile owner updates safe profile fields" on public.user_profiles;
create policy "profile owner updates safe profile fields" on public.user_profiles
for update to authenticated using (user_id = auth.uid() or public.is_club_manager())
with check (user_id = auth.uid() or public.is_club_manager());

drop policy if exists "profile owner creates profile" on public.user_profiles;
create policy "profile owner creates profile" on public.user_profiles
for insert to authenticated with check (user_id = auth.uid());

drop policy if exists "manager administers athlete links" on public.athlete_account_links;
create policy "manager administers athlete links" on public.athlete_account_links
for all to authenticated using (public.is_club_manager()) with check (public.is_club_manager());

drop policy if exists "account sees own athlete links" on public.athlete_account_links;
create policy "account sees own athlete links" on public.athlete_account_links
for select to authenticated using (user_id = auth.uid());

drop policy if exists "linked account sees photo review state" on public.athlete_profile_photo_reviews;
create policy "linked account sees photo review state" on public.athlete_profile_photo_reviews
for select to authenticated using (
  public.is_club_manager()
  or (uploaded_by = auth.uid())
  or public.can_access_athlete(athlete_id)
);

drop policy if exists "linked account submits photo for review" on public.athlete_profile_photo_reviews;
create policy "linked account submits photo for review" on public.athlete_profile_photo_reviews
for insert to authenticated with check (
  uploaded_by = auth.uid()
  and status = 'pending'
  and public.can_access_athlete(athlete_id)
);

drop policy if exists "manager moderates profile photos" on public.athlete_profile_photo_reviews;
create policy "manager moderates profile photos" on public.athlete_profile_photo_reviews
for update to authenticated using (public.is_club_manager())
with check (public.is_club_manager());

-- A private bucket. Images remain private; the application should show approved
-- photos through short-lived signed URLs, not public URLs.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('athlete-profile-photos', 'athlete-profile-photos', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false, file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists "linked users upload their own athlete photo" on storage.objects;
create policy "linked users upload their own athlete photo" on storage.objects
for insert to authenticated with check (
  bucket_id = 'athlete-profile-photos'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "uploader and manager read private profile photo objects" on storage.objects;
create policy "uploader and manager read private profile photo objects" on storage.objects
for select to authenticated using (
  bucket_id = 'athlete-profile-photos'
  and (
    (storage.foldername(name))[1] = auth.uid()::text
    or public.is_club_manager()
  )
);

drop policy if exists "uploader deletes own unreviewed photo" on storage.objects;
create policy "uploader deletes own unreviewed photo" on storage.objects
for delete to authenticated using (
  bucket_id = 'athlete-profile-photos'
  and (storage.foldername(name))[1] = auth.uid()::text
);

grant select on public.club_members to authenticated;
grant select, insert, update on public.user_profiles to authenticated;
grant select on public.athlete_account_links to authenticated;
grant select, insert on public.athlete_profile_photo_reviews to authenticated;
grant update on public.athlete_profile_photo_reviews to authenticated;
