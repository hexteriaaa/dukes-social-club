-- 0020_security_review_fixes.sql
--
-- Fixes from the security review before the repo went public. None of these
-- were being exploited (the data was checked first), and the app needs no
-- update: it already sends only the columns granted below.
--
--  1. Profiles: size limits on member-editable text, and photo_url must point
--     at the member's own file in the avatars bucket (no outside links).
--  2. Posts and replies: the server sets ids and timestamps (no backdating or
--     pinning), and a post's image must be the author's own upload.
--  3. Reports: approved members only, size limits, no outside links, at most
--     10 an hour per member, and the server sets ids and timestamps.
--  4. Avatars bucket: JPEG only, 5 MB max (what the app uploads).
--  5. Drop the unused `messages` table (never used by the app; 0 rows).
--  6. Reply pushes: at most one per replier per post every 10 minutes.
--  7. New-request pushes to admins: at most 10 an hour (sign-up spam).
--  8. Admin rights need an approved profile, and admins can't be denied.

begin;

-- 1. Profiles ---------------------------------------------------------------

alter table public.profiles
    add constraint profiles_text_sizes check (
            char_length(coalesce(first_name, ''))   <= 50
        and char_length(coalesce(bio, ''))          <= 1000
        and char_length(coalesce(occupation, ''))   <= 100
        and char_length(coalesce(neighborhood, '')) <= 100
        and char_length(coalesce(instagram, ''))    <= 60
        and coalesce(cardinality(interests), 0)     <= 30
    );

alter table public.profiles
    add constraint profiles_photo_url_own_avatar check (
        photo_url is null
        or photo_url ilike 'https://ofcgwdtgbfoeouckywwi.supabase.co/storage/v1/object/public/avatars/'
                           || id::text || '/%'
    );

-- 2. Posts and replies ----------------------------------------------------------

-- Neither table has an UPDATE policy, so UPDATE was already blocked by RLS;
-- the column grants now match what the app actually sends.
revoke insert, update on public.posts, public.post_comments from anon, authenticated;
grant insert (author_id, body, image_url) on public.posts to authenticated;
grant insert (post_id, author_id, body) on public.post_comments to authenticated;

alter table public.posts
    add constraint posts_image_own_upload check (
        image_url is null
        or image_url ilike 'https://ofcgwdtgbfoeouckywwi.supabase.co/storage/v1/object/public/post-images/'
                           || author_id::text || '/%'
    );

-- 3. Reports ------------------------------------------------------------------

revoke insert, update on public.reports from anon, authenticated;
grant insert (reporter_id, content_type, content_reference, reason, details) on public.reports to authenticated;
grant update (resolved) on public.reports to authenticated;  -- reports_admin_update still limits it to admins

alter table public.reports
    add constraint reports_sizes check (
            char_length(content_type)                    <= 40
        and char_length(reason)                          <= 200
        and char_length(coalesce(content_reference, '')) <= 500
        and char_length(coalesce(details, ''))           <= 2000
    );

-- A reference is an id, or (for gallery photos) a file in this project's
-- storage. The admin app loads it as an image, so no outside links.
alter table public.reports
    add constraint reports_reference_not_external check (
        content_reference is null
        or content_reference not ilike 'http%'
        or content_reference ilike 'https://ofcgwdtgbfoeouckywwi.supabase.co/storage/v1/object/public/%'
    );

drop policy if exists reports_insert on public.reports;
create policy reports_insert on public.reports
    for insert to authenticated
    with check (
        auth.uid() = reporter_id
        and exists (select 1 from public.profiles p where p.id = auth.uid() and p.status = 'approved')
    );

create or replace function public.reports_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
    if (select count(*) from public.reports r
         where r.reporter_id = new.reporter_id
           and r.created_at > now() - interval '1 hour') >= 10 then
        raise exception 'Too many reports. Please try again later.';
    end if;
    return new;
end;
$fn$;
revoke execute on function public.reports_rate_limit() from public, anon, authenticated;

drop trigger if exists reports_rate_limit_trigger on public.reports;
create trigger reports_rate_limit_trigger
    before insert on public.reports
    for each row execute function public.reports_rate_limit();

-- 4. Avatars bucket -------------------------------------------------------------

update storage.buckets
   set file_size_limit = 5242880,
       allowed_mime_types = array['image/jpeg']
 where id = 'avatars';

-- 5. Unused messages table -------------------------------------------------------

drop table if exists public.messages;

-- 6. Reply pushes ---------------------------------------------------------------

create or replace function public.post_comments_notify_reply()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
    -- One push per replier per post every 10 minutes, so a burst of replies
    -- can't flood the post's author.
    if exists (
        select 1 from public.notification_queue q
         where q.kind = 'reply'
           and q.created_at > now() - interval '10 minutes'
           and q.payload ->> 'actor_id' = new.author_id::text
           and q.payload ->> 'post_id'  = new.post_id::text
    ) then
        return null;
    end if;
    if exists (
        select 1 from public.posts p
         where p.id = new.post_id
           and p.author_id <> new.author_id
    ) then
        perform public.enqueue_notification(
            'reply',
            jsonb_build_object('comment_id', new.id, 'post_id', new.post_id, 'actor_id', new.author_id));
    end if;
    return null;
exception
    when others then
        raise warning 'post_comments_notify_reply: %', sqlerrm;
        return null;
end;
$fn$;

-- 7. New-request pushes -----------------------------------------------------------

create or replace function public.profiles_notify_new_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
    -- At most 10 new-request alerts an hour, so mass sign-ups can't flood the
    -- admins' phones. Every applicant still shows in the Admin Panel.
    if (select count(*) from public.notification_queue q
         where q.kind = 'admin_new_request'
           and q.created_at > now() - interval '1 hour') >= 10 then
        return null;
    end if;
    perform public.enqueue_notification('admin_new_request', jsonb_build_object('profile_id', new.id));
    return null;
exception
    when others then
        raise warning 'profiles_notify_new_request: %', sqlerrm;
        return null;
end;
$fn$;

-- 8. Admin rights ---------------------------------------------------------------

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
    select coalesce(
        (select p.is_admin and p.status = 'approved' from public.profiles p where p.id = auth.uid()),
        false
    );
$fn$;

create or replace function public.deny_member(target uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
    if not public.is_admin() then raise exception 'Not authorized: admin only'; end if;
    if (select p.is_admin from public.profiles p where p.id = target) then
        raise exception 'Admins can''t be denied.';
    end if;
    perform set_config('app.bypass_profile_guard', 'on', true);
    update public.profiles set status = 'rejected' where id = target;
end;
$fn$;

commit;
