-- ============================================================================
-- Dukes — event attendee lists, optional links, editable "member since"
-- Applied via the Supabase connection on 2026-09-19, after 0012.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Who's coming. event_rsvps is own-row-only (0001), and profiles is
--    own-row-only (0007), so members can't read each other's RSVPs or names.
--    This RPC returns the attendee list for one event to any approved member.
--    Member-visible for now, by product decision.
-- ----------------------------------------------------------------------------
drop function if exists public.event_attendees(uuid);
create function public.event_attendees(target_event uuid)
returns table (
    profile_id    uuid,
    first_name    text,
    photo_url     text,
    member_number integer,
    status        text
)
language sql
security definer
stable
set search_path = ''
as $$
    select r.profile_id, p.first_name, p.photo_url, p.member_number, r.status
      from public.event_rsvps r
      join public.profiles p on p.id = r.profile_id and p.status = 'approved'
     where public.is_approved_member()
       and r.event_id = target_event
     order by case r.status when 'going' then 0 when 'maybe' then 1 else 2 end,
              p.first_name asc;
$$;
revoke execute on function public.event_attendees(uuid) from public, anon;
grant  execute on function public.event_attendees(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 2. Optional link on events and announcements (admin-written; the existing
--    admin_write policies already restrict who can set them). Constrained to
--    http(s) so a link can't smuggle another URL scheme into the app.
-- ----------------------------------------------------------------------------
alter table public.events        add column if not exists link_url text;
alter table public.announcements add column if not exists link_url text;

alter table public.events        drop constraint if exists events_link_url_scheme;
alter table public.events        add  constraint events_link_url_scheme
    check (link_url is null or link_url ~* '^https?://[^[:space:]]+$');

alter table public.announcements drop constraint if exists announcements_link_url_scheme;
alter table public.announcements add  constraint announcements_link_url_scheme
    check (link_url is null or link_url ~* '^https?://[^[:space:]]+$');

-- ----------------------------------------------------------------------------
-- 3. "Member since" override. Profiles show the year the account was created,
--    which is wrong for members who joined the club before the app existed.
--    Members cannot write this column: 0002 revoked UPDATE on profiles and
--    re-granted only the editable columns, so anything added later is
--    unwritable by `authenticated`. Only this admin RPC can set it.
-- ----------------------------------------------------------------------------
alter table public.profiles add column if not exists member_since_year integer;
alter table public.profiles drop constraint if exists profiles_member_since_year_range;
alter table public.profiles add  constraint profiles_member_since_year_range
    check (member_since_year is null or member_since_year between 1900 and 2100);

create or replace function public.set_member_since_year(target uuid, year_value integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.is_admin() then
        raise exception 'Not authorized: admin only';
    end if;
    if year_value is not null and (year_value < 1900 or year_value > 2100) then
        raise exception 'member_since_year must be between 1900 and 2100';
    end if;

    perform set_config('app.bypass_profile_guard', 'on', true);
    update public.profiles set member_since_year = year_value where id = target;
end;
$$;
revoke execute on function public.set_member_since_year(uuid, integer) from public, anon;
grant  execute on function public.set_member_since_year(uuid, integer) to authenticated;

-- ----------------------------------------------------------------------------
-- 4. The directory now reports the override, falling back to the join date.
--    (Same shape as 0007 plus member_since_year.)
-- ----------------------------------------------------------------------------
drop function if exists public.directory_members();
create function public.directory_members()
returns table (
    id                uuid,
    first_name        text,
    photo_url         text,
    member_number     integer,
    bio               text,
    interests         text[],
    occupation        text,
    neighborhood      text,
    instagram         text,
    created_at        timestamptz,
    member_since_year integer
)
language sql
security definer
stable
set search_path = ''
as $$
    select
        p.id,
        p.first_name,
        p.photo_url,
        p.member_number,
        p.bio,
        p.interests,
        case when p.show_occupation   then p.occupation   end,
        case when p.show_neighborhood then p.neighborhood end,
        case when p.show_instagram    then p.instagram    end,
        p.created_at,
        coalesce(p.member_since_year, extract(year from p.created_at)::int)
    from public.profiles p
    where p.status = 'approved'
      and public.is_approved_member()
    order by p.first_name asc, p.member_number asc nulls last;
$$;
revoke execute on function public.directory_members() from public, anon;
grant  execute on function public.directory_members() to authenticated;
