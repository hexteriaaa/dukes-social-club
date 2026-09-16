-- ============================================================================
-- Dukes — standalone club gallery
-- Run this whole file once in the Supabase SQL Editor, AFTER 0007.
--
-- Until now the Gallery tab was derived entirely from events (event_photos +
-- event cover images), so there was nowhere to put general club photography —
-- the venue, the crowd, the brand shots. This adds a first-class gallery the
-- admin curates directly.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Table
-- ----------------------------------------------------------------------------
create table if not exists public.gallery_photos (
    id          uuid primary key default gen_random_uuid(),
    image_url   text        not null,
    sort_order  integer     not null default 0,
    created_at  timestamptz not null default now()
);

create index if not exists gallery_photos_order_idx
    on public.gallery_photos (sort_order asc, created_at desc);

-- ----------------------------------------------------------------------------
-- 2. RLS: approved members read, admins write (same shape as events/partners)
-- ----------------------------------------------------------------------------
alter table public.gallery_photos enable row level security;

drop policy if exists gallery_photos_select on public.gallery_photos;
create policy gallery_photos_select on public.gallery_photos
    for select using (public.is_approved_member());

drop policy if exists gallery_photos_admin_write on public.gallery_photos;
create policy gallery_photos_admin_write on public.gallery_photos
    for all using (public.is_admin()) with check (public.is_admin());

-- ----------------------------------------------------------------------------
-- 3. Storage bucket + admin-only writes (public read, like the other buckets)
-- ----------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('gallery-photos', 'gallery-photos', true)
on conflict (id) do nothing;

drop policy if exists gallery_photos_admin_storage on storage.objects;
create policy gallery_photos_admin_storage on storage.objects
    for all to authenticated
    using (bucket_id = 'gallery-photos' and public.is_admin())
    with check (bucket_id = 'gallery-photos' and public.is_admin());

-- ============================================================================
-- Done. Verify with:
--   select count(*) from public.gallery_photos;
--   select id, public from storage.buckets where id = 'gallery-photos';
-- ============================================================================
