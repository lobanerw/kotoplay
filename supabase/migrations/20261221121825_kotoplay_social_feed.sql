create table if not exists public.kotoplay_posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.kotoplay_player_profiles(user_id) on delete cascade,
  content text not null default '',
  image_url text,
  created_at timestamptz not null default now(),
  constraint kotoplay_posts_content_length check (char_length(content) <= 3000),
  constraint kotoplay_posts_has_content check (char_length(btrim(content)) > 0 or image_url is not null)
);

create index if not exists kotoplay_posts_created_at_idx
  on public.kotoplay_posts (created_at desc);
create index if not exists kotoplay_posts_user_id_idx
  on public.kotoplay_posts (user_id, created_at desc);

create table if not exists public.kotoplay_post_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.kotoplay_posts(id) on delete cascade,
  user_id uuid not null references public.kotoplay_player_profiles(user_id) on delete cascade,
  content text not null,
  created_at timestamptz not null default now(),
  constraint kotoplay_post_comments_content_length check (char_length(content) between 1 and 1000)
);

create index if not exists kotoplay_post_comments_post_id_idx
  on public.kotoplay_post_comments (post_id, created_at asc);

create table if not exists public.kotoplay_post_likes (
  post_id uuid not null references public.kotoplay_posts(id) on delete cascade,
  user_id uuid not null references public.kotoplay_player_profiles(user_id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create index if not exists kotoplay_post_likes_user_id_idx
  on public.kotoplay_post_likes (user_id, post_id);

alter table public.kotoplay_posts enable row level security;
alter table public.kotoplay_post_comments enable row level security;
alter table public.kotoplay_post_likes enable row level security;

drop policy if exists "KotoPlay posts readable by signed-in users" on public.kotoplay_posts;
create policy "KotoPlay posts readable by signed-in users"
  on public.kotoplay_posts for select to authenticated using (true);

drop policy if exists "KotoPlay users create own posts" on public.kotoplay_posts;
create policy "KotoPlay users create own posts"
  on public.kotoplay_posts for insert to authenticated
  with check ((select auth.uid()) = user_id);

drop policy if exists "KotoPlay users update own posts" on public.kotoplay_posts;
create policy "KotoPlay users update own posts"
  on public.kotoplay_posts for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "KotoPlay users delete own posts" on public.kotoplay_posts;
create policy "KotoPlay users delete own posts"
  on public.kotoplay_posts for delete to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "KotoPlay comments readable by signed-in users" on public.kotoplay_post_comments;
create policy "KotoPlay comments readable by signed-in users"
  on public.kotoplay_post_comments for select to authenticated using (true);

drop policy if exists "KotoPlay users create own comments" on public.kotoplay_post_comments;
create policy "KotoPlay users create own comments"
  on public.kotoplay_post_comments for insert to authenticated
  with check ((select auth.uid()) = user_id);

drop policy if exists "KotoPlay users delete own comments" on public.kotoplay_post_comments;
create policy "KotoPlay users delete own comments"
  on public.kotoplay_post_comments for delete to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "KotoPlay likes readable by signed-in users" on public.kotoplay_post_likes;
create policy "KotoPlay likes readable by signed-in users"
  on public.kotoplay_post_likes for select to authenticated using (true);

drop policy if exists "KotoPlay users like as themselves" on public.kotoplay_post_likes;
create policy "KotoPlay users like as themselves"
  on public.kotoplay_post_likes for insert to authenticated
  with check ((select auth.uid()) = user_id);

drop policy if exists "KotoPlay users remove own likes" on public.kotoplay_post_likes;
create policy "KotoPlay users remove own likes"
  on public.kotoplay_post_likes for delete to authenticated
  using ((select auth.uid()) = user_id);

grant select, insert, update, delete on public.kotoplay_posts to authenticated;
grant select, insert, delete on public.kotoplay_post_comments to authenticated;
grant select, insert, delete on public.kotoplay_post_likes to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'kotoplay-post-images',
  'kotoplay-post-images',
  true,
  8388608,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "KotoPlay users upload own post images" on storage.objects;
create policy "KotoPlay users upload own post images"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'kotoplay-post-images'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists "KotoPlay users delete own post images" on storage.objects;
create policy "KotoPlay users delete own post images"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'kotoplay-post-images'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
