-- KotoPlay: integration with the existing Kotost ID project.
-- Does not modify public.profiles, auth.users, Kotost AI, or Mello tables.

create table if not exists public.kotoplay_player_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  nickname text not null,
  gender text not null default 'Он' check (gender in ('Он','Она')),
  player_color text not null default '#ff963f',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint kotoplay_nickname_length check (char_length(nickname) between 1 and 20),
  constraint kotoplay_color_format check (player_color ~ '^#[0-9A-Fa-f]{6}$')
);

create table if not exists public.game_rooms (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  nickname text not null,
  player_color text not null default '#ff963f',
  game text not null check (game in ('rps','dots','tic','battle','matches','good_countdown','mini_monopoly')),
  status text not null default 'waiting' check (status in ('waiting','playing','finished')),
  players jsonb not null default '[]'::jsonb check (jsonb_typeof(players) = 'array'),
  game_state jsonb not null default '{}'::jsonb check (jsonb_typeof(game_state) = 'object'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.game_room_members (
  room_id uuid not null references public.game_rooms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  player_index integer not null check (player_index in (0,1)),
  joined_at timestamptz not null default now(),
  primary key (room_id,user_id),
  unique (room_id,player_index)
);

create index if not exists game_rooms_status_created_idx
  on public.game_rooms(status,created_at desc);
create index if not exists game_room_members_user_idx
  on public.game_room_members(user_id);

alter table public.kotoplay_player_profiles enable row level security;
alter table public.game_rooms enable row level security;
alter table public.game_room_members enable row level security;

drop policy if exists "KotoPlay profiles readable by authenticated" on public.kotoplay_player_profiles;
create policy "KotoPlay profiles readable by authenticated"
  on public.kotoplay_player_profiles for select to authenticated using (true);
drop policy if exists "KotoPlay users insert own profile" on public.kotoplay_player_profiles;
create policy "KotoPlay users insert own profile"
  on public.kotoplay_player_profiles for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists "KotoPlay users update own profile" on public.kotoplay_player_profiles;
create policy "KotoPlay users update own profile"
  on public.kotoplay_player_profiles for update to authenticated
  using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "KotoPlay authenticated read rooms" on public.game_rooms;
create policy "KotoPlay authenticated read rooms"
  on public.game_rooms for select to authenticated using (true);
drop policy if exists "KotoPlay users create own rooms" on public.game_rooms;
create policy "KotoPlay users create own rooms"
  on public.game_rooms for insert to authenticated with check (auth.uid() = owner_id);
drop policy if exists "KotoPlay owners and members update rooms" on public.game_rooms;
create policy "KotoPlay owners and members update rooms"
  on public.game_rooms for update to authenticated
  using (auth.uid() = owner_id or exists (
    select 1 from public.game_room_members m
    where m.room_id = id and m.user_id = auth.uid()
  ))
  with check (auth.uid() = owner_id or exists (
    select 1 from public.game_room_members m
    where m.room_id = id and m.user_id = auth.uid()
  ));
drop policy if exists "KotoPlay owners delete rooms" on public.game_rooms;
create policy "KotoPlay owners delete rooms"
  on public.game_rooms for delete to authenticated using (auth.uid() = owner_id);

drop policy if exists "KotoPlay members readable" on public.game_room_members;
create policy "KotoPlay members readable"
  on public.game_room_members for select to authenticated using (true);
drop policy if exists "KotoPlay users join as themselves" on public.game_room_members;
create policy "KotoPlay users join as themselves"
  on public.game_room_members for insert to authenticated
  with check (
    auth.uid() = user_id and exists (
      select 1 from public.game_rooms r
      where r.id = room_id and (
        (player_index = 0 and r.owner_id = auth.uid()) or
        (player_index = 1 and r.owner_id <> auth.uid() and r.status = 'waiting'
         and jsonb_array_length(r.players) < 2)
      )
    )
  );
drop policy if exists "KotoPlay users leave own memberships" on public.game_room_members;
create policy "KotoPlay users leave own memberships"
  on public.game_room_members for delete to authenticated using (auth.uid() = user_id);

grant select, insert, update, delete on public.kotoplay_player_profiles to authenticated;
grant select, insert, update, delete on public.game_rooms to authenticated;
grant select, insert, update, delete on public.game_room_members to authenticated;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'game_rooms'
  ) then
    alter publication supabase_realtime add table public.game_rooms;
  end if;
end $$;
