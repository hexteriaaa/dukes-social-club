-- ============================================================================
-- Dukes — scope storage reads to the owner (+ admins)
-- Applied directly via the Supabase connection on 2026-09-16, after 0011.
--
-- Review finding: 0011's post_images_select allowed ANY signed-in account —
-- including pending and rejected applicants — to list every object in
-- post-images. The bucket is public, so each listed name was a downloadable
-- URL: a way around the approved-member gate, blocks, and admin removals that
-- feed_posts enforces. The app never lists other members' folders, so the
-- read policy only needs the owner (listing their own folder for account
-- deletion cleanup; the Storage API also needs SELECT to upsert and remove)
-- and admins (removing reported posts' photos). Public URL downloads don't go
-- through RLS, so feed images keep rendering.
--
-- avatars had no SELECT policy at all, which makes Storage's remove() a silent
-- no-op for the owner — so a deleted member's avatar could never be cleaned
-- up. Owner-scoped SELECT fixes that without exposing anyone else's files.
-- ============================================================================

drop policy if exists post_images_select on storage.objects;
create policy post_images_select on storage.objects
    for select to authenticated
    using (
        bucket_id = 'post-images'
        and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin())
    );

drop policy if exists avatars_owner_select on storage.objects;
create policy avatars_owner_select on storage.objects
    for select to authenticated
    using (
        bucket_id = 'avatars'
        and (storage.foldername(name))[1] = auth.uid()::text
    );
