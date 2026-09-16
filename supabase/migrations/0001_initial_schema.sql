-- ============================================================================
-- Dukes Social Club — initial schema, RLS, triggers, storage, realtime
-- Run this entire file once in the Supabase SQL Editor.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. Sequence used to assign member numbers on approval
-- ----------------------------------------------------------------------------
create sequence if not exists public.member_number_seq start 1;

-- ----------------------------------------------------------------------------
-- 1. Tables
-- ----------------------------------------------------------------------------

-- profiles: one row per auth user
create table if not exists public.profiles (
    id                uuid primary key references auth.users(id) on delete cascade,
    first_name        text        not null default '',
    occupation        text,
    neighborhood      text,
    interests         text[]      not null default '{}',
    instagram         text,
    bio               text,
    photo_url         text,
    member_number     integer     unique,
    status            text        not null default 'pending'
                                  check (status in ('pending', 'approved')),
    is_admin          boolean     not null default false,
    show_occupation   boolean     not null default false,
    show_neighborhood boolean     not null default false,
    show_instagram    boolean     not null default false,
    created_at        timestamptz not null default now()
);

-- events
create table if not exists public.events (
    id               uuid primary key default gen_random_uuid(),
    title            text        not null,
    description      text,
    starts_at        timestamptz not null,
    location         text,
    dress_code       text,
    cover_image_url  text,
    created_at       timestamptz not null default now()
);
create index if not exists events_starts_at_idx on public.events (starts_at);

-- event_rsvps
create table if not exists public.event_rsvps (
    id          uuid primary key default gen_random_uuid(),
    event_id    uuid not null references public.events(id) on delete cascade,
    profile_id  uuid not null references public.profiles(id) on delete cascade,
    status      text not null check (status in ('going', 'maybe', 'not_going')),
    created_at  timestamptz not null default now(),
    unique (event_id, profile_id)
);
create index if not exists event_rsvps_event_idx on public.event_rsvps (event_id);
create index if not exists event_rsvps_profile_idx on public.event_rsvps (profile_id);

-- event_photos
create table if not exists public.event_photos (
    id          uuid primary key default gen_random_uuid(),
    event_id    uuid not null references public.events(id) on delete cascade,
    image_url   text not null,
    created_at  timestamptz not null default now()
);
create index if not exists event_photos_event_idx on public.event_photos (event_id);

-- partners
create table if not exists public.partners (
    id                       uuid primary key default gen_random_uuid(),
    name                     text not null,
    category                 text,
    description              text,
    perk_description         text,
    redemption_instructions  text,
    image_url                text,
    address                  text,
    created_at               timestamptz not null default now()
);

-- announcements
create table if not exists public.announcements (
    id          uuid primary key default gen_random_uuid(),
    title       text not null,
    body        text,
    created_at  timestamptz not null default now()
);

-- messages: 1:1 direct messages
create table if not exists public.messages (
    id            uuid primary key default gen_random_uuid(),
    sender_id     uuid not null references public.profiles(id) on delete cascade,
    recipient_id  uuid not null references public.profiles(id) on delete cascade,
    body          text not null,
    created_at    timestamptz not null default now(),
    read_at       timestamptz
);
create index if not exists messages_sender_idx on public.messages (sender_id);
create index if not exists messages_recipient_idx on public.messages (recipient_id);
create index if not exists messages_pair_idx on public.messages (sender_id, recipient_id, created_at);

-- ----------------------------------------------------------------------------
-- 2. Helper functions (SECURITY DEFINER so they can read profiles without
--    tripping the profiles RLS policies — this avoids infinite recursion).
-- ----------------------------------------------------------------------------

create or replace function public.is_approved_member()
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
    select exists (
        select 1 from public.profiles
        where id = auth.uid() and status = 'approved'
    );
$$;

create or replace function public.is_admin()
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
    select coalesce(
        (select is_admin from public.profiles where id = auth.uid()),
        false
    );
$$;

-- ----------------------------------------------------------------------------
-- 3. Create a profile row automatically when a new auth user signs up.
--    first_name is passed by the app as user metadata.
-- ----------------------------------------------------------------------------

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.profiles (id, first_name, status)
    values (
        new.id,
        coalesce(new.raw_user_meta_data ->> 'first_name', ''),
        'pending'
    );
    return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
    after insert on auth.users
    for each row execute function public.handle_new_user();

-- ----------------------------------------------------------------------------
-- 4. Guard profile updates:
--    * End users (auth.uid() is not null) may NOT change privileged columns
--      (status, member_number, is_admin, id, created_at). We simply restore the
--      old values so a malicious client cannot self-approve.
--    * Privileged updates (Supabase dashboard / service_role, where
--      auth.uid() is null) may flip status to 'approved'; when they do, we
--      assign the next sequential member number.
-- ----------------------------------------------------------------------------

create or replace function public.profiles_before_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if auth.uid() is not null then
        -- Regular member editing their own row: lock privileged columns.
        new.id            := old.id;
        new.status        := old.status;
        new.member_number := old.member_number;
        new.is_admin      := old.is_admin;
        new.created_at    := old.created_at;
    else
        -- Privileged update (dashboard/service role): assign member number on approval.
        if new.status = 'approved'
           and old.status is distinct from 'approved'
           and new.member_number is null then
            new.member_number := nextval('public.member_number_seq');
        end if;
    end if;
    return new;
end;
$$;

drop trigger if exists profiles_before_update_trigger on public.profiles;
create trigger profiles_before_update_trigger
    before update on public.profiles
    for each row execute function public.profiles_before_update();

-- ----------------------------------------------------------------------------
-- 5. Enable Row Level Security
-- ----------------------------------------------------------------------------
alter table public.profiles       enable row level security;
alter table public.events         enable row level security;
alter table public.event_rsvps    enable row level security;
alter table public.event_photos   enable row level security;
alter table public.partners       enable row level security;
alter table public.announcements  enable row level security;
alter table public.messages       enable row level security;

-- ----------------------------------------------------------------------------
-- 6. Policies
-- ----------------------------------------------------------------------------

-- profiles ------------------------------------------------------------------
-- Read: your own row always; other rows only if they are approved AND you are approved.
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles
    for select
    using (
        auth.uid() = id
        or (status = 'approved' and public.is_approved_member())
    );

-- Insert: a user may insert only their own row, and only as an unprivileged
-- pending member. (In practice the trigger above creates the row; this policy is
-- a defense-in-depth safety net that also blocks self-inserting as an approved
-- admin, since RLS is row-level and cannot otherwise restrict columns on insert.)
drop policy if exists profiles_insert on public.profiles;
create policy profiles_insert on public.profiles
    for insert
    with check (
        auth.uid() = id
        and status = 'pending'
        and is_admin = false
        and member_number is null
    );

-- Update: only your own row (privileged columns are additionally locked by the trigger).
drop policy if exists profiles_update on public.profiles;
create policy profiles_update on public.profiles
    for update
    using (auth.uid() = id)
    with check (auth.uid() = id);

-- events / partners / announcements / event_photos -------------------------
-- Read for approved members; write for admins only.

drop policy if exists events_select on public.events;
create policy events_select on public.events
    for select using (public.is_approved_member());
drop policy if exists events_admin_write on public.events;
create policy events_admin_write on public.events
    for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists partners_select on public.partners;
create policy partners_select on public.partners
    for select using (public.is_approved_member());
drop policy if exists partners_admin_write on public.partners;
create policy partners_admin_write on public.partners
    for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists announcements_select on public.announcements;
create policy announcements_select on public.announcements
    for select using (public.is_approved_member());
drop policy if exists announcements_admin_write on public.announcements;
create policy announcements_admin_write on public.announcements
    for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists event_photos_select on public.event_photos;
create policy event_photos_select on public.event_photos
    for select using (public.is_approved_member());
drop policy if exists event_photos_admin_write on public.event_photos;
create policy event_photos_admin_write on public.event_photos
    for all using (public.is_admin()) with check (public.is_admin());

-- Note: the four *_admin_write policies are FOR ALL (which includes SELECT).
-- Postgres combines multiple permissive policies with OR, so approved members
-- still read via the *_select policies while only admins can write.

-- event_rsvps ---------------------------------------------------------------
-- A member reads and writes only their own RSVPs.
drop policy if exists event_rsvps_own on public.event_rsvps;
create policy event_rsvps_own on public.event_rsvps
    for all
    using (auth.uid() = profile_id)
    with check (auth.uid() = profile_id);

-- messages ------------------------------------------------------------------
-- Read: sender or recipient only.
drop policy if exists messages_select on public.messages;
create policy messages_select on public.messages
    for select
    using (auth.uid() = sender_id or auth.uid() = recipient_id);

-- Insert: only as yourself, and only if you are an approved member.
drop policy if exists messages_insert on public.messages;
create policy messages_insert on public.messages
    for insert
    with check (auth.uid() = sender_id and public.is_approved_member());

-- Update: only the recipient (used to set read_at).
drop policy if exists messages_update on public.messages;
create policy messages_update on public.messages
    for update
    using (auth.uid() = recipient_id)
    with check (auth.uid() = recipient_id);

-- Recipients may only stamp read_at — not rewrite the body or other columns.
-- (RLS is row-level; this trigger enforces column-level integrity.)
create or replace function public.messages_before_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if auth.uid() = old.recipient_id then
        new.id           := old.id;
        new.sender_id    := old.sender_id;
        new.recipient_id := old.recipient_id;
        new.body         := old.body;
        new.created_at   := old.created_at;
    end if;
    return new;
end;
$$;

drop trigger if exists messages_before_update_trigger on public.messages;
create trigger messages_before_update_trigger
    before update on public.messages
    for each row execute function public.messages_before_update();

-- ----------------------------------------------------------------------------
-- 7. Realtime — broadcast changes on messages so chats update live
-- ----------------------------------------------------------------------------
alter table public.messages replica identity full;

do $$
begin
    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = 'messages'
    ) then
        alter publication supabase_realtime add table public.messages;
    end if;
end $$;

-- ----------------------------------------------------------------------------
-- 8. Storage buckets + policies
-- ----------------------------------------------------------------------------

insert into storage.buckets (id, name, public)
values
    ('avatars',        'avatars',        true),
    ('event-photos',   'event-photos',   true),
    ('partner-images', 'partner-images', true)
on conflict (id) do nothing;

-- avatars: any authenticated user may write into a folder named after their uid,
-- i.e. object path must look like "<their-uid>/whatever.jpg".
drop policy if exists avatars_owner_write on storage.objects;
create policy avatars_owner_write on storage.objects
    for insert to authenticated
    with check (
        bucket_id = 'avatars'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

drop policy if exists avatars_owner_update on storage.objects;
create policy avatars_owner_update on storage.objects
    for update to authenticated
    using (
        bucket_id = 'avatars'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

drop policy if exists avatars_owner_delete on storage.objects;
create policy avatars_owner_delete on storage.objects
    for delete to authenticated
    using (
        bucket_id = 'avatars'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

-- event-photos & partner-images: admins only may write.
drop policy if exists event_photos_admin_storage on storage.objects;
create policy event_photos_admin_storage on storage.objects
    for all to authenticated
    using (bucket_id = 'event-photos' and public.is_admin())
    with check (bucket_id = 'event-photos' and public.is_admin());

drop policy if exists partner_images_admin_storage on storage.objects;
create policy partner_images_admin_storage on storage.objects
    for all to authenticated
    using (bucket_id = 'partner-images' and public.is_admin())
    with check (bucket_id = 'partner-images' and public.is_admin());

-- Public read is provided by the buckets being public; no SELECT policy needed.

-- ============================================================================
-- Done. Remember to disable "Confirm email" in Authentication → Providers →
-- Email so that sign-up returns a session immediately (v1 has no deep links).
-- ============================================================================
