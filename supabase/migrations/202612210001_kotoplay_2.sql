-- KotoPlay 2.0: Kotost ID + rooms
-- Run this once in SQL Editor of the EXISTING Supabase project.
-- This creates the new schema; it does not create or replace a Supabase project.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null,
  display_name text,
  gender text not null default 'Он',
  player_color text not null default '#ff963f',
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists profiles_username_lower_uidx
  on public.profiles (lower(username));

create table if not exists public.game_rooms (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  nickname text not null,
  player_color text not null default '#ff963f',
  game text not null,
  status text not null default 'waiting'
    check (status in ('waiting','playing','finished')),
  players jsonb not null default '[]'::jsonb,
  game_state jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.game_room_members (
  room_id uuid not null references public.game_rooms(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  player_index integer not null check (player_index in (0,1)),
  joined_at timestamptz not null default now(),
  primary key (room_id, user_id),
  unique (room_id, player_index)
);

create index if not exists game_rooms_status_created_idx
  on public.game_rooms(status, created_at desc);

alter table public.profiles enable row level security;
alter table public.game_rooms enable row level security;
alter table public.game_room_members enable row level security;

drop policy if exists "Profiles are readable by authenticated users" on public.profiles;
drop policy if exists "Users create their own profile" on public.profiles;
drop policy if exists "Users update their own profile" on public.profiles;
create policy "Profiles are readable by authenticated users"
  on public.profiles for select to authenticated using (true);
create policy "Users create their own profile"
  on public.profiles for insert to authenticated with check (auth.uid() = id);
create policy "Users update their own profile"
  on public.profiles for update to authenticated
  using (auth.uid() = id) with check (auth.uid() = id);

drop policy if exists "Authenticated users read rooms" on public.game_rooms;
drop policy if exists "Users create own rooms" on public.game_rooms;
drop policy if exists "Room owners and members update rooms" on public.game_rooms;
drop policy if exists "Owners delete rooms" on public.game_rooms;
create policy "Authenticated users read rooms"
  on public.game_rooms for select to authenticated using (true);
create policy "Users create own rooms"
  on public.game_rooms for insert to authenticated with check (auth.uid() = owner_id);
create policy "Room owners and members update rooms"
  on public.game_rooms for update to authenticated
  using (
    auth.uid() = owner_id or exists (
      select 1 from public.game_room_members m
      where m.room_id = id and m.user_id = auth.uid()
    )
  )
  with check (
    auth.uid() = owner_id or exists (
      select 1 from public.game_room_members m
      where m.room_id = id and m.user_id = auth.uid()
    )
  );
create policy "Owners delete rooms"
  on public.game_rooms for delete to authenticated using (auth.uid() = owner_id);

drop policy if exists "Authenticated users read room members" on public.game_room_members;
drop policy if exists "Users join as themselves" on public.game_room_members;
drop policy if exists "Users leave their memberships" on public.game_room_members;
create policy "Authenticated users read room members"
  on public.game_room_members for select to authenticated using (true);
create policy "Users join as themselves"
  on public.game_room_members for insert to authenticated
  with check (auth.uid() = user_id);
create policy "Users leave their memberships"
  on public.game_room_members for delete to authenticated
  using (auth.uid() = user_id);

create or replace function public.kotoplay_profile_on_signup()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  uname text;
begin
  uname := lower(coalesce(new.raw_user_meta_data ->> 'username', split_part(new.email, '@', 1)));
  insert into public.profiles (id, username, display_name)
  values (new.id, uname, uname)
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists kotoplay_auth_user_created on auth.users;
create trigger kotoplay_auth_user_created
after insert on auth.users
for each row execute function public.kotoplay_profile_on_signup();

grant select, insert, update, delete on public.profiles to authenticated;
grant select, insert, update, delete on public.game_rooms to authenticated;
grant select, insert, update, delete on public.game_room_members to authenticated;
