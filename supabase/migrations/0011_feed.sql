-- ============================================================================
-- Dukes — member feed: posts (photo and/or text), replies, likes, and
-- member blocking (App Store Guideline 1.2 for user-generated content:
-- report [0004], block [here], and admin removal [policies here]).
-- Applied directly via the Supabase connection on 2026-09-16, after 0010.
--
-- Design:
--   * Reads go through SECURITY DEFINER RPCs (feed_posts, post_comments_for)
--     because profiles_select is own-row-only since 0007 — the app can't join
--     to profiles for author names — and so blocking is enforced server-side.
--   * Direct table reads are limited to your own rows (+ admins, who need to
--     see reported content).
--   * Blocking hides content in BOTH directions and stops either member
--     replying to or liking the other's posts.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Blocks
-- ----------------------------------------------------------------------------
create table if not exists public.member_blocks (
    blocker_id  uuid not null references public.profiles(id) on delete cascade,
    blocked_id  uuid not null references public.profiles(id) on delete cascade,
    created_at  timestamptz not null default now(),
    primary key (blocker_id, blocked_id),
    constraint member_blocks_not_self check (blocker_id <> blocked_id)
);
create index if not exists member_blocks_blocked_idx on public.member_blocks (blocked_id);

alter table public.member_blocks enable row level security;

drop policy if exists member_blocks_select_own on public.member_blocks;
create policy member_blocks_select_own on public.member_blocks
    for select to authenticated using (blocker_id = auth.uid());

drop policy if exists member_blocks_insert_own on public.member_blocks;
create policy member_blocks_insert_own on public.member_blocks
    for insert to authenticated
    with check (blocker_id = auth.uid() and public.is_approved_member());

drop policy if exists member_blocks_delete_own on public.member_blocks;
create policy member_blocks_delete_own on public.member_blocks
    for delete to authenticated using (blocker_id = auth.uid());

grant select, insert, delete on public.member_blocks to authenticated;

-- ----------------------------------------------------------------------------
-- 2. Posts
-- ----------------------------------------------------------------------------
create table if not exists public.posts (
    id          uuid primary key default gen_random_uuid(),
    author_id   uuid not null references public.profiles(id) on delete cascade,
    body        text,
    image_url   text,
    created_at  timestamptz not null default now(),
    constraint posts_body_length check (body is null or char_length(body) <= 2000),
    constraint posts_has_content check (
        nullif(btrim(coalesce(body, '')), '') is not null or image_url is not null
    )
);
create index if not exists posts_created_idx on public.posts (created_at desc);
create index if not exists posts_author_idx  on public.posts (author_id);

alter table public.posts enable row level security;

drop policy if exists posts_select on public.posts;
create policy posts_select on public.posts
    for select to authenticated
    using (author_id = auth.uid() or public.is_admin());

-- A member posts as themselves, and an attached image must be a file they
-- uploaded to their own folder in this project's post-images bucket — so a
-- post can't hotlink an arbitrary external image.
drop policy if exists posts_insert on public.posts;
create policy posts_insert on public.posts
    for insert to authenticated
    with check (
        author_id = auth.uid()
        and public.is_approved_member()
        and (
            image_url is null
            or image_url ~ (
                '^https://ofcgwdtgbfoeouckywwi\.supabase\.co/storage/v1/object/public/post-images/'
                || auth.uid()::text
                || '/[0-9a-f-]+\.jpg(\?v=[0-9]+)?$'
            )
        )
    );

drop policy if exists posts_delete on public.posts;
create policy posts_delete on public.posts
    for delete to authenticated
    using (author_id = auth.uid() or public.is_admin());

grant select, insert, delete on public.posts to authenticated;

-- ----------------------------------------------------------------------------
-- 3. Can the caller interact with this post? (exists, author approved, and no
--    block either way). SECURITY DEFINER so it can see the post and both
--    directions of blocks, which the caller's own RLS can't.
-- ----------------------------------------------------------------------------
create or replace function public.can_interact_with_post(target_post uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
    select exists (
        select 1
          from public.posts p
          join public.profiles a on a.id = p.author_id and a.status = 'approved'
         where p.id = target_post
           and not exists (
               select 1 from public.member_blocks b
                where (b.blocker_id = auth.uid() and b.blocked_id = p.author_id)
                   or (b.blocker_id = p.author_id and b.blocked_id = auth.uid())
           )
    );
$$;
revoke execute on function public.can_interact_with_post(uuid) from public, anon;
grant  execute on function public.can_interact_with_post(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 4. Replies
-- ----------------------------------------------------------------------------
create table if not exists public.post_comments (
    id          uuid primary key default gen_random_uuid(),
    post_id     uuid not null references public.posts(id) on delete cascade,
    author_id   uuid not null references public.profiles(id) on delete cascade,
    body        text not null,
    created_at  timestamptz not null default now(),
    constraint post_comments_body_length check (char_length(btrim(body)) between 1 and 1000)
);
create index if not exists post_comments_post_idx   on public.post_comments (post_id, created_at);
create index if not exists post_comments_author_idx on public.post_comments (author_id);

alter table public.post_comments enable row level security;

drop policy if exists post_comments_select on public.post_comments;
create policy post_comments_select on public.post_comments
    for select to authenticated
    using (author_id = auth.uid() or public.is_admin());

drop policy if exists post_comments_insert on public.post_comments;
create policy post_comments_insert on public.post_comments
    for insert to authenticated
    with check (
        author_id = auth.uid()
        and public.is_approved_member()
        and public.can_interact_with_post(post_id)
    );

-- The reply's author, the post's author (moderating their own thread), or an admin.
drop policy if exists post_comments_delete on public.post_comments;
create policy post_comments_delete on public.post_comments
    for delete to authenticated
    using (
        author_id = auth.uid()
        or public.is_admin()
        or exists (select 1 from public.posts p where p.id = post_id and p.author_id = auth.uid())
    );

grant select, insert, delete on public.post_comments to authenticated;

-- ----------------------------------------------------------------------------
-- 5. Likes
-- ----------------------------------------------------------------------------
create table if not exists public.post_likes (
    post_id     uuid not null references public.posts(id) on delete cascade,
    profile_id  uuid not null references public.profiles(id) on delete cascade,
    created_at  timestamptz not null default now(),
    primary key (post_id, profile_id)
);
create index if not exists post_likes_profile_idx on public.post_likes (profile_id);

alter table public.post_likes enable row level security;

drop policy if exists post_likes_select_own on public.post_likes;
create policy post_likes_select_own on public.post_likes
    for select to authenticated using (profile_id = auth.uid());

drop policy if exists post_likes_insert on public.post_likes;
create policy post_likes_insert on public.post_likes
    for insert to authenticated
    with check (
        profile_id = auth.uid()
        and public.is_approved_member()
        and public.can_interact_with_post(post_id)
    );

drop policy if exists post_likes_delete_own on public.post_likes;
create policy post_likes_delete_own on public.post_likes
    for delete to authenticated using (profile_id = auth.uid());

grant select, insert, delete on public.post_likes to authenticated;

-- ----------------------------------------------------------------------------
-- 6. Feed read: newest first, cursor-paginated, block-aware.
--    Pass target_post to fetch a single post in the same shape.
-- ----------------------------------------------------------------------------
drop function if exists public.feed_posts(timestamptz, integer, uuid);
create function public.feed_posts(
    before_ts   timestamptz default null,
    page_size   integer     default 20,
    target_post uuid        default null
)
returns table (
    id                uuid,
    author_id         uuid,
    author_name       text,
    author_photo_url  text,
    body              text,
    image_url         text,
    created_at        timestamptz,
    like_count        integer,
    comment_count     integer,
    liked_by_me       boolean
)
language sql
security definer
stable
set search_path = ''
as $$
    select
        p.id,
        p.author_id,
        a.first_name,
        a.photo_url,
        p.body,
        p.image_url,
        p.created_at,
        (select count(*)::int from public.post_likes l where l.post_id = p.id),
        (select count(*)::int
           from public.post_comments c
           join public.profiles ca on ca.id = c.author_id and ca.status = 'approved'
          where c.post_id = p.id
            and not exists (
                select 1 from public.member_blocks b
                 where (b.blocker_id = auth.uid() and b.blocked_id = c.author_id)
                    or (b.blocker_id = c.author_id and b.blocked_id = auth.uid())
            )),
        exists (select 1 from public.post_likes l where l.post_id = p.id and l.profile_id = auth.uid())
      from public.posts p
      join public.profiles a on a.id = p.author_id and a.status = 'approved'
     where public.is_approved_member()
       and (target_post is null or p.id = target_post)
       and (before_ts is null or p.created_at < before_ts)
       and not exists (
           select 1 from public.member_blocks b
            where (b.blocker_id = auth.uid() and b.blocked_id = p.author_id)
               or (b.blocker_id = p.author_id and b.blocked_id = auth.uid())
       )
     order by p.created_at desc
     limit least(greatest(coalesce(page_size, 20), 1), 50);
$$;
revoke execute on function public.feed_posts(timestamptz, integer, uuid) from public, anon;
grant  execute on function public.feed_posts(timestamptz, integer, uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 7. Replies for one post, oldest first, block-aware.
-- ----------------------------------------------------------------------------
drop function if exists public.post_comments_for(uuid);
create function public.post_comments_for(target_post uuid)
returns table (
    id                uuid,
    post_id           uuid,
    author_id         uuid,
    author_name       text,
    author_photo_url  text,
    body              text,
    created_at        timestamptz
)
language sql
security definer
stable
set search_path = ''
as $$
    select c.id, c.post_id, c.author_id, a.first_name, a.photo_url, c.body, c.created_at
      from public.post_comments c
      join public.profiles a on a.id = c.author_id and a.status = 'approved'
     where public.is_approved_member()
       and public.can_interact_with_post(target_post)
       and c.post_id = target_post
       and not exists (
           select 1 from public.member_blocks b
            where (b.blocker_id = auth.uid() and b.blocked_id = c.author_id)
               or (b.blocker_id = c.author_id and b.blocked_id = auth.uid())
       )
     order by c.created_at asc;
$$;
revoke execute on function public.post_comments_for(uuid) from public, anon;
grant  execute on function public.post_comments_for(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 8. Post photos: public read (like the other buckets; paths are random
--    UUIDs), 5 MB JPEG only, members write only inside their own folder.
-- ----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('post-images', 'post-images', true, 5242880, array['image/jpeg'])
on conflict (id) do nothing;

drop policy if exists post_images_select on storage.objects;
create policy post_images_select on storage.objects
    for select to authenticated
    using (bucket_id = 'post-images');

drop policy if exists post_images_insert_own on storage.objects;
create policy post_images_insert_own on storage.objects
    for insert to authenticated
    with check (
        bucket_id = 'post-images'
        and (storage.foldername(name))[1] = auth.uid()::text
        and public.is_approved_member()
    );

-- StorageService uploads with upsert, which needs UPDATE as well as INSERT.
drop policy if exists post_images_update_own on storage.objects;
create policy post_images_update_own on storage.objects
    for update to authenticated
    using (bucket_id = 'post-images' and (storage.foldername(name))[1] = auth.uid()::text)
    with check (bucket_id = 'post-images' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists post_images_delete on storage.objects;
create policy post_images_delete on storage.objects
    for delete to authenticated
    using (
        bucket_id = 'post-images'
        and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin())
    );
