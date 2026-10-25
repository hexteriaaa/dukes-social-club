-- ============================================================================
-- Dukes — build 10 (1.1): RSVP limits + waitlist, member numbers and trial
-- dates set at approval, the admin Members roster, push notification
-- plumbing, and the admin fixes (docs/build10-spec.md sections 1, 2, 3, 5, 6)
-- Run this whole file once (Supabase SQL Editor or the Supabase connection),
-- AFTER 0017. Running it again is safe: everything is create-or-replace,
-- if-not-exists or drop-then-create, the Vault secret is only created when
-- missing, and the cron jobs are unscheduled by name before being scheduled.
--
-- Apply order:
--   1. apply this file. It adds profiles.subscription_cancel_at, which the
--      updated stripe-webhook / create-subscription write, so it must exist
--      before those two are deployed (PostgREST rejects unknown columns);
--   2. deploy send-push (Verify JWT OFF), admin-remove-member (Verify JWT
--      ON) and the updated delete-account / stripe-webhook /
--      create-subscription;
--   3. add the APNS_KEY_P8 and APNS_KEY_ID Edge Function secrets;
--   4. ship build 10 to TestFlight.
-- Pushes queued between steps 1 and 3 are re-posted by retry_notifications()
-- for up to a day; once send-push answers, it records failed attempts and
-- gives up after 5.
--
-- BUILD 9 (1.0, in App Store review) KEEPS WORKING: no existing RPC, column
-- or policy is renamed or changes signature or return shape. Only the bodies
-- of approve_member(), profiles_before_update(), event_attendees() and
-- delete_my_account() change. Build 9's direct upsert into event_rsvps goes
-- through the new capacity gate (a BEFORE trigger): its 'going' is stored
-- while there is room and REFUSED when the event is full ("This event is
-- full. Update Dukes to join the waitlist."), because build 9 can't show a
-- waitlist place. It decodes the new 'waitlist' status (other members' rows
-- in event_attendees) as an unknown string. Build 10 asks for Going by
-- sending 'waitlist', which the gate answers with 'going' or 'waitlist'.
--
-- THE ACCESS RULE (unchanged since 0016): approved AND accepted_guidelines_at
-- is not null AND (is_admin OR membership_comped OR trial_ends_at > now() OR
-- subscription_status in (active, trialing, past_due)). The caller's access
-- is public.is_approved_member(); for OTHER members (push recipients) the
-- same condition is written inline.
--
-- The club's clock is New York time (America/New_York) for every date.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. RSVP limits + waitlist (spec section 1).
--    events.capacity caps the Going RSVPs (null = unlimited). Members only
--    ever ASK for Going; the BEFORE trigger on event_rsvps is the single
--    capacity gate (so build 9's direct upserts obey it too) and answers
--    'going' or 'waitlist'. Two ways to ask:
--      * 'waitlist' (build 10's Going / Join Waitlist button) means "Going,
--        or the waitlist if it's full";
--      * a literal 'going' (all build 9 can send) means "Going only": when
--        it would land on the waitlist it is REFUSED with a message telling
--        the member to update Dukes, because build 9 can't show a waitlist
--        place and would keep showing Going.
--    When a Going RSVP goes away (changed, deleted, or cascaded away with an
--    account), the limit is raised, or a waitlisted member gets access back,
--    promote_waitlist() moves the longest-waiting members WITH ACCESS up,
--    oldest first, and queues a waitlist_promoted push for each.
--    Only RSVPs of members whose status is still 'approved' hold or wait for
--    a spot: everything below counts and orders rows joined to an approved
--    profile, exactly like event_attendees() lists them (see section 4 for
--    removed members). A member whose access lapsed (trial ended, unpaid)
--    keeps a Going spot they already hold (so paying again keeps it) and
--    keeps their place in line, but is skipped when spots are handed out
--    until they have access again.
-- ----------------------------------------------------------------------------
alter table public.events add column if not exists capacity integer;

alter table public.events drop constraint if exists events_capacity_positive;
alter table public.events add  constraint events_capacity_positive
    check (capacity is null or capacity > 0);

comment on column public.events.capacity is
    'Spots for Going RSVPs. Null = unlimited. When full, a Going request sent as ''waitlist'' '
    '(build 10) is stored as ''waitlist'' and a literal ''going'' (build 9) is refused '
    '(event_rsvps_capacity_gate); waitlisted members with access are promoted in order as '
    'spots open (promote_waitlist).';

alter table public.event_rsvps drop constraint if exists event_rsvps_status_check;
alter table public.event_rsvps add  constraint event_rsvps_status_check
    check (status in ('going', 'maybe', 'not_going', 'waitlist'));

alter table public.event_rsvps
    add column if not exists status_changed_at timestamptz not null default now();

comment on column public.event_rsvps.status_changed_at is
    'When the status last changed (set by event_rsvps_capacity_gate, never by the client). '
    'Waitlist order is oldest first; a waitlisted member who asks again keeps their place.';

create index if not exists event_rsvps_event_status_idx
    on public.event_rsvps (event_id, status, status_changed_at);

-- promote_waitlist(event): internal (not granted). Locks the event row so it
-- serializes with the gate, then, while there is room (capacity null counts
-- as unlimited room) and a member WITH ACCESS is waiting, moves the oldest
-- such waitlist row to 'going' with the admin override on (so the gate
-- stores it as given) and queues their push. Waitlisted members without
-- access (trial ended, unpaid) are skipped but keep their place
-- (status_changed_at is untouched); profiles_promote_on_access (section 4)
-- runs this again when they get access back. Raising the limit moves people
-- up; lowering it never removes anyone. No push for events that have
-- already started.
-- Lock order everywhere: the event row first, then RSVP rows.
create or replace function public.promote_waitlist(target_event uuid)
returns integer
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    v_capacity integer;
    v_starts   timestamptz;
    v_going    integer;
    v_next     record;
    v_override text;
    v_status   text;
    v_promoted integer := 0;
begin
    select e.capacity, e.starts_at
      into v_capacity, v_starts
      from public.events e
     where e.id = target_event
       for update;
    if not found then
        -- The event is gone (deleted, taking its RSVPs with it).
        return 0;
    end if;

    loop
        if v_capacity is not null then
            select count(*)
              into v_going
              from public.event_rsvps r
              join public.profiles p on p.id = r.profile_id and p.status = 'approved'
             where r.event_id = target_event
               and r.status = 'going';
            exit when v_going >= v_capacity;
        end if;

        -- The oldest waitlisted member who has access (the access rule,
        -- inline). Members without access are skipped, not removed.
        select r.id, r.profile_id
          into v_next
          from public.event_rsvps r
          join public.profiles p on p.id = r.profile_id and p.status = 'approved'
         where r.event_id = target_event
           and r.status = 'waitlist'
           and p.accepted_guidelines_at is not null
           and (   p.is_admin
                or p.membership_comped
                or (p.trial_ends_at is not null and p.trial_ends_at > now())
                or p.subscription_status in ('active', 'trialing', 'past_due'))
         order by r.status_changed_at, r.id
         limit 1
           for update of r;
        exit when not found;

        v_override := coalesce(current_setting('app.rsvp_admin_override', true), '');
        perform set_config('app.rsvp_admin_override', 'on', true);
        update public.event_rsvps r
           set status = 'going'
         where r.id = v_next.id
        returning r.status into v_status;
        perform set_config('app.rsvp_admin_override', v_override, true);

        -- Never loop on a row that didn't move.
        exit when v_status is distinct from 'going';

        v_promoted := v_promoted + 1;
        if v_starts > now() then
            perform public.enqueue_notification(
                'waitlist_promoted',
                jsonb_build_object('event_id', target_event, 'profile_id', v_next.profile_id));
        end if;
    end loop;

    return v_promoted;
end;
$$;

comment on function public.promote_waitlist(uuid) is
    'Internal. Moves the oldest waitlisted RSVPs of members with access to going while there is room '
    '(null capacity = unlimited) and queues a waitlist_promoted push for each. Returns how many moved.';

-- The capacity gate. BEFORE INSERT OR UPDATE, so it also sees the INSERT ...
-- ON CONFLICT DO UPDATE that the app (build 9 and 10) sends: the INSERT pass
-- resolves the status, and the UPDATE pass resolves it again against the
-- member's existing row.
--   * app.rsvp_admin_override = 'on' (admin_set_rsvp, promote_waitlist):
--     the status is stored exactly as given.
--   * Otherwise a 'going' or 'waitlist' request is a request for Going. A
--     member who is already going stays going (even after the limit was
--     lowered). Anyone else gets 'going' while capacity is null or the
--     approved Going count, not counting this member, is below it, and
--     'waitlist' otherwise.
--   * Build 9 (1.0) only ever sends a literal 'going' and can't show a
--     waitlist place (it would keep showing Going, and it has no push to
--     say when a spot opens). So a literal 'going' that resolves to
--     'waitlist' is REFUSED with a sentence build 9 shows as-is; build 10
--     asks with 'waitlist' ("Going, or the waitlist if full") and is never
--     refused. In the app's INSERT ... ON CONFLICT DO UPDATE the BEFORE
--     INSERT pass runs before the conflict is known (and doesn't count the
--     member's own row), so that pass looks the member's row up and lets a
--     member who is already going through (the UPDATE pass then keeps them
--     going). The UPDATE pass only ever sees the INSERT pass's answer
--     (EXCLUDED), never a literal 'going' that would be waitlisted.
--   * status_changed_at: a member who was waitlisted and still is keeps
--     their old value (their place in line); any status change or insert
--     stamps clock_timestamp(); otherwise the old value is kept, so a client
--     can never write it.
-- The event row is always locked first (select ... for update), which
-- serializes concurrent RSVPs for the same event.
create or replace function public.event_rsvps_capacity_gate()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_capacity   integer;
    v_going      integer;
    v_same_event boolean := false;
    v_requested  text    := new.status;  -- what was asked, before the gate rewrites it
    v_existing   text;
begin
    if tg_op = 'UPDATE' then
        v_same_event := (new.event_id = old.event_id);
    end if;

    select e.capacity
      into v_capacity
      from public.events e
     where e.id = new.event_id
       for update;

    if coalesce(current_setting('app.rsvp_admin_override', true), '') <> 'on'
       and new.status in ('going', 'waitlist') then
        if v_same_event and old.status = 'going' then
            new.status := 'going';
        elsif v_capacity is null then
            new.status := 'going';
        else
            select count(*)
              into v_going
              from public.event_rsvps r
              join public.profiles p on p.id = r.profile_id and p.status = 'approved'
             where r.event_id = new.event_id
               and r.status = 'going'
               and r.profile_id <> new.profile_id;
            new.status := case when v_going < v_capacity then 'going' else 'waitlist' end;
        end if;

        -- Build 9's literal 'going' on a full event: refuse rather than
        -- waitlist it silently (see the header above).
        if v_requested = 'going' and new.status = 'waitlist' then
            if tg_op = 'INSERT' then
                select r.status
                  into v_existing
                  from public.event_rsvps r
                 where r.event_id = new.event_id
                   and r.profile_id = new.profile_id;
            elsif v_same_event then
                v_existing := old.status;
            end if;
            -- Already going (e.g. the limit was lowered): the UPDATE pass
            -- keeps them going, so let it through.
            if v_existing is distinct from 'going' then
                raise exception using message = case
                    when v_existing = 'waitlist'
                        then 'You''re on the waitlist for this event. Update Dukes to see your place.'
                    else 'This event is full. Update Dukes to join the waitlist.'
                end;
            end if;
        end if;
    end if;

    if not v_same_event then
        -- INSERT, or an UPDATE that moved the row to another event.
        new.status_changed_at := clock_timestamp();
    elsif new.status = 'waitlist' and old.status = 'waitlist' then
        new.status_changed_at := old.status_changed_at;
    elsif new.status is distinct from old.status then
        new.status_changed_at := clock_timestamp();
    else
        new.status_changed_at := old.status_changed_at;
    end if;

    return new;
end;
$$;

drop trigger if exists event_rsvps_capacity_gate_trigger on public.event_rsvps;
create trigger event_rsvps_capacity_gate_trigger
    before insert or update on public.event_rsvps
    for each row execute function public.event_rsvps_capacity_gate();

-- A row that stops being Going (changed to anything else, moved to another
-- event, or deleted, including cascades from account deletion) frees a spot.
create or replace function public.event_rsvps_promote_waitlist()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if old.status = 'going' then
        if tg_op = 'DELETE' then
            perform public.promote_waitlist(old.event_id);
        elsif new.status <> 'going' or new.event_id <> old.event_id then
            perform public.promote_waitlist(old.event_id);
        end if;
    end if;
    return null;
end;
$$;

drop trigger if exists event_rsvps_promote_waitlist_trigger on public.event_rsvps;
create trigger event_rsvps_promote_waitlist_trigger
    after update or delete on public.event_rsvps
    for each row execute function public.event_rsvps_promote_waitlist();

-- Changing the limit (the app sends capacity on every event save) re-runs
-- promotion: raising it moves people up, lowering it removes no one, and
-- turning it off (null) moves everyone waiting to Going.
create or replace function public.events_capacity_promote()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform public.promote_waitlist(new.id);
    return null;
end;
$$;

drop trigger if exists events_capacity_promote_trigger on public.events;
create trigger events_capacity_promote_trigger
    after update of capacity on public.events
    for each row execute function public.events_capacity_promote();

-- event_rsvp_summary(event): the spots line and the caller's own answer.
-- Members with access only (empty result otherwise). Works for events whose
-- attendee list is admin-only too: it reveals counts and the caller's own
-- place, never names. my_waitlist_position is 1-based, null unless the
-- caller is waitlisted.
create or replace function public.event_rsvp_summary(target_event uuid)
returns table (
    capacity             integer,
    going_count          integer,
    waitlist_count       integer,
    my_status            text,
    my_waitlist_position integer
)
language sql
stable
security definer
set search_path = ''
as $$
    with ranked as (
        select r.profile_id,
               r.status,
               row_number() over (partition by r.status order by r.status_changed_at, r.id) as place
          from public.event_rsvps r
          join public.profiles p on p.id = r.profile_id and p.status = 'approved'
         where r.event_id = target_event
           and r.status in ('going', 'waitlist')
    )
    select e.capacity,
           (select count(*)::int from ranked k where k.status = 'going'),
           (select count(*)::int from ranked k where k.status = 'waitlist'),
           (select r.status from public.event_rsvps r
             where r.event_id = e.id and r.profile_id = auth.uid()),
           (select k.place::int from ranked k
             where k.status = 'waitlist' and k.profile_id = auth.uid())
      from public.events e
     where e.id = target_event
       and public.is_approved_member();
$$;

revoke execute on function public.event_rsvp_summary(uuid) from public, anon;
grant  execute on function public.event_rsvp_summary(uuid) to authenticated;

-- event_spot_counts(): one row per event starting no earlier than a day ago
-- (capacity null = unlimited), for the Events list badges. Members with access.
create or replace function public.event_spot_counts()
returns table (
    event_id    uuid,
    capacity    integer,
    going_count integer
)
language sql
stable
security definer
set search_path = ''
as $$
    select e.id,
           e.capacity,
           (select count(*)::int
              from public.event_rsvps r
              join public.profiles p on p.id = r.profile_id and p.status = 'approved'
             where r.event_id = e.id
               and r.status = 'going')
      from public.events e
     where e.starts_at >= now() - interval '1 day'
       and public.is_approved_member()
     order by e.starts_at;
$$;

revoke execute on function public.event_spot_counts() from public, anon;
grant  execute on function public.event_spot_counts() to authenticated;

-- admin_set_rsvp(event, member, status): admins only. new_status is going /
-- maybe / not_going / waitlist, or null to remove the RSVP. The override
-- stores it exactly as given, so a host can be put into Going when the event
-- is full. Moving a Going member out frees their spot, which the next person
-- in line gets at once (on an unlimited event, or when the member moved to
-- the waitlist is the only one waiting, that is the same member again).
create or replace function public.admin_set_rsvp(target_event uuid, target_profile uuid, new_status text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_override text;
begin
    if not public.is_admin() then
        raise exception 'Not authorized: admin only';
    end if;
    if new_status is not null and new_status not in ('going', 'maybe', 'not_going', 'waitlist') then
        raise exception 'new_status must be going, maybe, not_going, waitlist or null';
    end if;
    -- Lock the event BEFORE touching the RSVP row, like every other path
    -- (the gate, promote_waitlist). Deleting the row first and only then
    -- locking the event in the promotion trigger could deadlock with the
    -- same member's own upsert, which locks the event first.
    perform 1 from public.events e where e.id = target_event for update;
    if not found then
        raise exception 'Event not found.';
    end if;
    if not exists (select 1 from public.profiles p where p.id = target_profile) then
        raise exception 'Member not found.';
    end if;

    v_override := coalesce(current_setting('app.rsvp_admin_override', true), '');
    perform set_config('app.rsvp_admin_override', 'on', true);

    if new_status is null then
        delete from public.event_rsvps r
         where r.event_id = target_event
           and r.profile_id = target_profile;
    else
        insert into public.event_rsvps (event_id, profile_id, status)
        values (target_event, target_profile, new_status)
        on conflict (event_id, profile_id) do update
            set status = excluded.status;
    end if;

    perform set_config('app.rsvp_admin_override', v_override, true);
end;
$$;

revoke execute on function public.admin_set_rsvp(uuid, uuid, text) from public, anon;
grant  execute on function public.admin_set_rsvp(uuid, uuid, text) to authenticated;

-- event_attendees(): same signature and columns as 0014 (build 9 reads it).
-- Now also returns 'waitlist' rows. Order: going, waitlist (in line order),
-- maybe, not_going; names A-Z within each group.
create or replace function public.event_attendees(target_event uuid)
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
      join public.events e on e.id = r.event_id
     where public.is_approved_member()
       and r.event_id = target_event
       -- Private lists are admin-only; the app hides the section too, but the
       -- rule is enforced here so it can't be bypassed through the API.
       and (e.rsvp_list_public or public.is_admin())
     order by case r.status when 'going' then 0 when 'waitlist' then 1 when 'maybe' then 2 else 3 end,
              case when r.status = 'waitlist' then r.status_changed_at end,
              case when r.status = 'waitlist' then r.id end,
              p.first_name asc;
$$;

revoke execute on function public.event_attendees(uuid) from public, anon;
grant  execute on function public.event_attendees(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 2. Member numbers, set at approval and editable later (spec section 2).
--    Automatic numbers keep following member_number_seq but skip numbers an
--    admin already gave out by hand (hosts, founders), so the sequence and
--    hand-picked numbers can never collide.
-- ----------------------------------------------------------------------------

-- allocate_member_number(): internal. nextval until the number is free.
create or replace function public.allocate_member_number()
returns integer
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    v_candidate bigint;
begin
    loop
        v_candidate := nextval('public.member_number_seq');
        exit when not exists (
            select 1 from public.profiles p where p.member_number = v_candidate
        );
    end loop;
    return v_candidate::integer;
end;
$$;

-- assert_member_number_free(number, target): internal. Raises the message the
-- admin sees inline: the range, or "No. 012 already belongs to Sam."
-- (zero-padded to 3 digits, the holder's first name). The target's own
-- current number counts as free.
create or replace function public.assert_member_number_free(new_number integer, target uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_holder text;
begin
    if new_number is null or new_number < 1 or new_number > 99999 then
        raise exception 'Pick a member number from 1 to 99999.';
    end if;

    select coalesce(nullif(btrim(p.first_name), ''), 'another member')
      into v_holder
      from public.profiles p
     where p.member_number = new_number
       and p.id is distinct from target;
    if found then
        raise exception 'No. % already belongs to %.',
            case when new_number < 1000 then lpad(new_number::text, 3, '0') else new_number::text end,
            v_holder;
    end if;
end;
$$;

-- approve_member(): build 9's approval RPC. Same signature, defaults and
-- behavior as 0009; only the number now comes from allocate_member_number().
create or replace function public.approve_member(
    target      uuid,
    comp        boolean default false,
    trial_days  integer default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.is_admin() then
        raise exception 'Not authorized: admin only';
    end if;
    if trial_days is not null and (trial_days < 1 or trial_days > 3650) then
        raise exception 'trial_days must be between 1 and 3650';
    end if;

    -- Temporarily lift the profile guard for this transaction only.
    perform set_config('app.bypass_profile_guard', 'on', true);

    update public.profiles
       set status            = 'approved',
           member_number     = coalesce(member_number, public.allocate_member_number()),
           membership_comped = comp,
           trial_ends_at     = case
                                   when trial_days is null then trial_ends_at
                                   else now() + make_interval(days => trial_days)
                               end
     where id = target;
end;
$$;

revoke execute on function public.approve_member(uuid, boolean, integer) from public, anon;
grant  execute on function public.approve_member(uuid, boolean, integer) to authenticated;

-- profiles_before_update(): same rules as 0002; the dashboard / service-role
-- branch now allocates the number with allocate_member_number().
create or replace function public.profiles_before_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if coalesce(current_setting('app.bypass_profile_guard', true), '') = 'on' then
        return new;
    end if;
    if auth.uid() is not null then
        new.id            := old.id;
        new.status        := old.status;
        new.member_number := old.member_number;
        new.is_admin      := old.is_admin;
        new.created_at    := old.created_at;
    else
        if new.status = 'approved'
           and old.status is distinct from 'approved'
           and new.member_number is null then
            new.member_number := public.allocate_member_number();
        end if;
    end if;
    return new;
end;
$$;

-- suggest_member_number(): admins only. The number the next automatic
-- allocation would give, WITHOUT consuming the sequence (it peeks at the
-- sequence's position and skips taken numbers). Pre-fills the approval sheet.
create or replace function public.suggest_member_number()
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_last      bigint;
    v_called    boolean;
    v_candidate bigint;
begin
    if not public.is_admin() then
        raise exception 'Not authorized: admin only';
    end if;

    select s.last_value, s.is_called
      into v_last, v_called
      from public.member_number_seq s;

    v_candidate := case when v_called then v_last + 1 else v_last end;
    while exists (select 1 from public.profiles p where p.member_number = v_candidate) loop
        v_candidate := v_candidate + 1;
    end loop;
    return v_candidate::integer;
end;
$$;

revoke execute on function public.suggest_member_number() from public, anon;
grant  execute on function public.suggest_member_number() to authenticated;

-- set_member_number(member, number): admins only; 1..99999 and free.
create or replace function public.set_member_number(target uuid, new_number integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_guard text;
begin
    if not public.is_admin() then
        raise exception 'Not authorized: admin only';
    end if;
    if not exists (select 1 from public.profiles p where p.id = target) then
        raise exception 'Member not found.';
    end if;
    perform public.assert_member_number_free(new_number, target);

    v_guard := coalesce(current_setting('app.bypass_profile_guard', true), '');
    perform set_config('app.bypass_profile_guard', 'on', true);
    update public.profiles p
       set member_number = new_number
     where p.id = target;
    perform set_config('app.bypass_profile_guard', v_guard, true);
end;
$$;

revoke execute on function public.set_member_number(uuid, integer) from public, anon;
grant  execute on function public.set_member_number(uuid, integer) to authenticated;

-- approve_applicant(): build 10's approval sheet. Admins only; the target must
-- be 'pending' or 'rejected'. Returns the member number.
--   membership: 'paid' (pays through Stripe), 'trial' (free until the START
--               of trial_end in New York; trial_end must be after today
--               there) or 'comp' (complimentary). trial_end is ignored for
--               paid and comp, which clear any old trial.
--   new_number: must be free; null keeps a number the member already had
--               (someone re-admitted) or allocates the next one.
--   since_year: 1900..2100, or null for "the year they joined".
create or replace function public.approve_applicant(
    target      uuid,
    membership  text,
    trial_end   date    default null,
    new_number  integer default null,
    since_year  integer default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_status  text;
    v_current integer;
    v_number  integer;
    v_guard   text;
begin
    if not public.is_admin() then
        raise exception 'Not authorized: admin only';
    end if;

    select p.status, p.member_number
      into v_status, v_current
      from public.profiles p
     where p.id = target
       for update;
    if not found then
        raise exception 'Member not found.';
    end if;
    if v_status not in ('pending', 'rejected') then
        raise exception 'This member is already approved.';
    end if;

    if membership is null or membership not in ('paid', 'trial', 'comp') then
        raise exception 'membership must be paid, trial or comp';
    end if;
    if membership = 'trial'
       and (trial_end is null or trial_end <= (now() at time zone 'America/New_York')::date) then
        raise exception 'Pick a date after today.';
    end if;
    if since_year is not null and (since_year < 1900 or since_year > 2100) then
        raise exception 'member_since_year must be between 1900 and 2100';
    end if;

    if new_number is not null then
        perform public.assert_member_number_free(new_number, target);
        v_number := new_number;
    else
        v_number := coalesce(v_current, public.allocate_member_number());
    end if;

    v_guard := coalesce(current_setting('app.bypass_profile_guard', true), '');
    perform set_config('app.bypass_profile_guard', 'on', true);
    update public.profiles p
       set status            = 'approved',
           membership_comped = (approve_applicant.membership = 'comp'),
           trial_ends_at     = case
                                   when approve_applicant.membership = 'trial'
                                   then (approve_applicant.trial_end::timestamp) at time zone 'America/New_York'
                               end,
           member_number     = v_number,
           member_since_year = approve_applicant.since_year
     where p.id = target;
    perform set_config('app.bypass_profile_guard', v_guard, true);

    return v_number;
end;
$$;

revoke execute on function public.approve_applicant(uuid, text, date, integer, integer) from public, anon;
grant  execute on function public.approve_applicant(uuid, text, date, integer, integer) to authenticated;

-- ----------------------------------------------------------------------------
-- 3. Free-trial end dates and the admin Members roster (spec section 3).
-- ----------------------------------------------------------------------------

-- set_trial_end(members, date): admins only, approved members only (other
-- ids are skipped). Null ends their trials now; a date must be after today
-- in New York, and the trial then runs until the START of that day there.
-- Returns how many members were updated.
create or replace function public.set_trial_end(targets uuid[], trial_end date)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_rows  integer;
    v_guard text;
begin
    if not public.is_admin() then
        raise exception 'Not authorized: admin only';
    end if;
    if trial_end is not null and trial_end <= (now() at time zone 'America/New_York')::date then
        raise exception 'Pick a date after today.';
    end if;

    v_guard := coalesce(current_setting('app.bypass_profile_guard', true), '');
    perform set_config('app.bypass_profile_guard', 'on', true);
    update public.profiles p
       set trial_ends_at = case
                               when set_trial_end.trial_end is null then null
                               else (set_trial_end.trial_end::timestamp) at time zone 'America/New_York'
                           end
     where p.id = any (targets)
       and p.status = 'approved';
    get diagnostics v_rows = row_count;
    perform set_config('app.bypass_profile_guard', v_guard, true);

    return v_rows;
end;
$$;

revoke execute on function public.set_trial_end(uuid[], date) from public, anon;
grant  execute on function public.set_trial_end(uuid[], date) to authenticated;

-- "Active · cancels Nov 6" (spec section 6). Written ONLY by the Edge
-- Functions (service role): authenticated has no UPDATE on it, because 0002
-- re-granted only the editable columns. Members read their own row as usual.
alter table public.profiles add column if not exists subscription_cancel_at timestamptz;

comment on column public.profiles.subscription_cancel_at is
    'When the member''s CURRENT Stripe subscription ends: Stripe cancel_at if set, else '
    'current_period_end when cancel_at_period_end, else null. Written only by the '
    'stripe-webhook / create-subscription Edge Functions.';

-- admin_member_roster(): admins only; every approved member, by number.
create or replace function public.admin_member_roster()
returns table (
    id                     uuid,
    first_name             text,
    email                  text,
    member_number          integer,
    member_since_year      integer,
    is_admin               boolean,
    membership_comped      boolean,
    trial_ends_at          timestamptz,
    subscription_status    text,
    subscription_cancel_at timestamptz,
    accepted_guidelines_at timestamptz,
    created_at             timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.is_admin() then
        raise exception 'Not authorized: admin only';
    end if;

    return query
        select p.id,
               p.first_name,
               u.email::text,
               p.member_number,
               p.member_since_year,
               p.is_admin,
               p.membership_comped,
               p.trial_ends_at,
               p.subscription_status,
               p.subscription_cancel_at,
               p.accepted_guidelines_at,
               p.created_at
          from public.profiles p
          left join auth.users u on u.id = p.id
         where p.status = 'approved'
         order by p.member_number asc nulls last, p.first_name asc;
end;
$$;

revoke execute on function public.admin_member_roster() from public, anon;
grant  execute on function public.admin_member_roster() to authenticated;

-- ----------------------------------------------------------------------------
-- 4. Removed members free their spots.
--    When a member stops being 'approved' (admin-remove-member sets
--    'rejected' with the service role; a dashboard edit could too), their
--    RSVPs for events that haven't started are deleted. The AFTER DELETE
--    trigger from section 1 then promotes each event's waitlist. RSVPs for
--    past events stay as history (and, like any non-approved member's RSVP,
--    no longer count or show).
--    One event at a time, in event id order, locking the event before
--    deleting the member's row: the same lock order as the gate and
--    promote_waitlist (event, then RSVP rows), so this can't deadlock with
--    an RSVP being saved or with another removal.
-- ----------------------------------------------------------------------------
create or replace function public.profiles_release_rsvps()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_event uuid;
begin
    for v_event in
        select r.event_id
          from public.event_rsvps r
          join public.events e on e.id = r.event_id
         where r.profile_id = new.id
           and e.starts_at > now()
         order by r.event_id
    loop
        perform 1 from public.events e where e.id = v_event for update;
        delete from public.event_rsvps r
         where r.event_id = v_event
           and r.profile_id = new.id;
    end loop;
    return null;
end;
$$;

drop trigger if exists profiles_release_rsvps_trigger on public.profiles;
create trigger profiles_release_rsvps_trigger
    after update of status on public.profiles
    for each row
    when (old.status = 'approved' and new.status is distinct from 'approved')
    execute function public.profiles_release_rsvps();

-- A waitlisted member who gets access back (pays, gets a new trial date or
-- is comped) re-runs promotion for each upcoming event they wait for, in
-- event id order: promote_waitlist skipped them while they had no access, so
-- a spot may already be free. It still promotes whoever is first in line
-- with access. A promotion problem never fails the profile write (the
-- Stripe webhook, set_trial_end, an admin edit).
create or replace function public.profiles_promote_on_access()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_event uuid;
begin
    for v_event in
        select r.event_id
          from public.event_rsvps r
          join public.events e on e.id = r.event_id
         where r.profile_id = new.id
           and r.status = 'waitlist'
           and e.starts_at > now()
         order by r.event_id
    loop
        perform public.promote_waitlist(v_event);
    end loop;
    return null;
exception
    when others then
        raise warning 'profiles_promote_on_access: %', sqlerrm;
        return null;
end;
$$;

drop trigger if exists profiles_promote_on_access_trigger on public.profiles;
create trigger profiles_promote_on_access_trigger
    after update of status, accepted_guidelines_at, is_admin, membership_comped,
                    trial_ends_at, subscription_status on public.profiles
    for each row
    when (    new.status = 'approved'
          and new.accepted_guidelines_at is not null
          and (   new.is_admin
               or new.membership_comped
               or (new.trial_ends_at is not null and new.trial_ends_at > now())
               or new.subscription_status in ('active', 'trialing', 'past_due'))
          and (old.status, old.accepted_guidelines_at, old.is_admin, old.membership_comped,
               old.trial_ends_at, old.subscription_status)
              is distinct from
              (new.status, new.accepted_guidelines_at, new.is_admin, new.membership_comped,
               new.trial_ends_at, new.subscription_status))
    execute function public.profiles_promote_on_access();

-- ----------------------------------------------------------------------------
-- 5. Push notifications (spec section 5).
--    Every push is a row in notification_queue (written by triggers and the
--    daily job). enqueue_notification() inserts the row and asks pg_net to
--    POST {"id": <row id>} to the send-push Edge Function with the Vault
--    secret in the x-push-secret header; pg_net only sends after the
--    caller's transaction commits. send-push checks the header with
--    push_secret_matches(), reads the recipients and wording from
--    notification_messages(), sends through APNs, and marks the row sent or
--    records the failed attempt. retry_notifications() re-posts unsent rows.
--    A push problem never fails the caller's insert or update.
-- ----------------------------------------------------------------------------

-- 5a. Extensions, as the Supabase docs enable them. pg_net creates its own
--     `net` schema; pg_cron lives in pg_catalog with its `cron` schema.
--     The docs also list "grant usage on schema cron to postgres; grant all
--     privileges on all tables in schema cron to postgres;". They are left
--     out on purpose: on this project Supabase's own after-create step for
--     pg_cron already grants postgres all of that (with grant option), and it
--     runs again on every `create extension if not exists pg_cron`, where it
--     revokes postgres's cron.job privileges and re-grants SELECT. If postgres
--     had re-granted those privileges itself, that revoke fails with
--     "dependent privileges exist", so this file could not be run twice.
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron with schema pg_catalog;

-- 5b. Device tokens. One row per APNs token; a token belongs to whoever
--     registered it last on that phone. RLS on with no client policies (and
--     no client grants): the app only goes through the two RPCs below, and
--     send-push uses the service role (it deletes tokens APNs rejects).
create table if not exists public.device_tokens (
    token        text        primary key,
    profile_id   uuid        not null references public.profiles(id) on delete cascade,
    environment  text        not null check (environment in ('production', 'sandbox')),
    updated_at   timestamptz not null default now()
);
create index if not exists device_tokens_profile_idx on public.device_tokens (profile_id);

alter table public.device_tokens enable row level security;
revoke all on table public.device_tokens from anon, authenticated;

comment on table public.device_tokens is
    'APNs device tokens. Written through register_device / unregister_device; '
    'send-push (service role) reads them via notification_messages and deletes dead ones.';

-- register_device(token, env): any signed-in account (pending applicants too:
-- they can ask to be told when they're approved). Upserts the token and
-- moves it to the caller if another account used it on this phone before.
create or replace function public.register_device(device_token text, env text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if auth.uid() is null then
        raise exception 'Not signed in';
    end if;
    if register_device.device_token is null
       or btrim(register_device.device_token) = ''
       or char_length(register_device.device_token) > 512 then
        raise exception 'device_token is required';
    end if;
    if env is null or env not in ('production', 'sandbox') then
        raise exception 'env must be production or sandbox';
    end if;

    insert into public.device_tokens (token, profile_id, environment, updated_at)
    values (btrim(register_device.device_token), auth.uid(), env, now())
    on conflict (token) do update
        set profile_id  = excluded.profile_id,
            environment = excluded.environment,
            updated_at  = excluded.updated_at;
end;
$$;

revoke execute on function public.register_device(text, text) from public, anon;
grant  execute on function public.register_device(text, text) to authenticated;

-- unregister_device(token): deletes the token only if it is the caller's.
-- The app calls it before signing out.
create or replace function public.unregister_device(device_token text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    delete from public.device_tokens d
     where d.token = btrim(unregister_device.device_token)
       and d.profile_id = auth.uid();
end;
$$;

revoke execute on function public.unregister_device(text) from public, anon;
grant  execute on function public.unregister_device(text) to authenticated;

-- 5c. Notification preferences (My Profile -> Notifications). Members update
--     their own row (profiles_update policy); 0002 locked every column that
--     wasn't re-granted, so these four are granted explicitly.
alter table public.profiles
    add column if not exists notify_club_news boolean not null default true,
    add column if not exists notify_replies   boolean not null default true,
    add column if not exists notify_reminders boolean not null default true,
    add column if not exists notify_admin     boolean not null default true;

grant update (notify_club_news, notify_replies, notify_reminders, notify_admin)
    on public.profiles to authenticated;

comment on column public.profiles.notify_club_news is 'Push: new events and announcements.';
comment on column public.profiles.notify_replies   is 'Push: replies to my posts.';
comment on column public.profiles.notify_reminders is 'Push: event-day reminders, waitlist spots, trial ending.';
comment on column public.profiles.notify_admin     is 'Push (admins): new membership requests and reports.';

-- 5d. The queue. RLS on with no client policies (and no client grants);
--     send-push reads and settles rows with the service role.
create table if not exists public.notification_queue (
    id          bigserial   primary key,
    kind        text        not null,
    payload     jsonb       not null,
    created_at  timestamptz not null default now(),
    sent_at     timestamptz,
    attempts    int         not null default 0,
    last_error  text,
    delivered_tokens text[] not null default '{}'
);

-- Devices this row already reached. send-push skips them on a retry, so a
-- partial failure never sends the same push twice to the same phone. (The
-- ALTER covers re-runs, since CREATE TABLE IF NOT EXISTS won't add columns.)
alter table public.notification_queue
    add column if not exists delivered_tokens text[] not null default '{}';

alter table public.notification_queue drop constraint if exists notification_queue_kind_check;
alter table public.notification_queue add  constraint notification_queue_kind_check
    check (kind in ('member_approved', 'admin_new_request', 'admin_new_report', 'new_event',
                    'new_announcement', 'reply', 'waitlist_promoted', 'event_reminder', 'trial_ending'));

create index if not exists notification_queue_unsent_idx
    on public.notification_queue (created_at) where sent_at is null;
-- The "already queued recently?" checks (the report throttle, the daily
-- job's once-a-day dedupe) look rows up by kind and age.
create index if not exists notification_queue_kind_created_idx
    on public.notification_queue (kind, created_at);

alter table public.notification_queue enable row level security;
revoke all on table public.notification_queue from anon, authenticated;
revoke all on sequence public.notification_queue_id_seq from anon, authenticated;

comment on table public.notification_queue is
    'One row per push. payload holds ids only; notification_messages(id) computes recipients and '
    'wording at send time. send-push sets sent_at, or bumps attempts and records last_error.';

-- 5e. The webhook secret lives only in Vault (random 32 bytes, hex). Created
--     once; re-running this file keeps the existing value.
do $$
begin
    if not exists (select 1 from vault.secrets where name = 'push_webhook_secret') then
        perform vault.create_secret(
            encode(extensions.gen_random_bytes(32), 'hex'),
            'push_webhook_secret',
            'Sent by enqueue_notification() as x-push-secret to the send-push Edge Function, '
            'which checks it with push_secret_matches(). Created by migration 0018.'
        );
    end if;
end $$;

-- push_secret_matches(provided): service role only (send-push). Compares
-- SHA-256 digests, so the comparison time doesn't depend on how much of the
-- secret a guess gets right. False when either side is missing or empty.
create or replace function public.push_secret_matches(provided text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_secret text;
begin
    if provided is null or provided = '' then
        return false;
    end if;

    select s.decrypted_secret
      into v_secret
      from vault.decrypted_secrets s
     where s.name = 'push_webhook_secret'
     limit 1;
    if v_secret is null or v_secret = '' then
        return false;
    end if;

    return sha256(convert_to(provided, 'UTF8')) = sha256(convert_to(v_secret, 'UTF8'));
end;
$$;

revoke execute on function public.push_secret_matches(text) from public, anon, authenticated;
grant  execute on function public.push_secret_matches(text) to service_role;

-- 5f. post_push_webhook(id): internal. Asks pg_net to POST {"id": id} to
--     send-push. Returns the pg_net request id, or null (and a warning in the
--     Postgres log) when the Vault secret is missing or pg_net fails; the row
--     then stays unsent for retry_notifications(). Never raises.
create or replace function public.post_push_webhook(queue_id bigint)
returns bigint
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    v_secret     text;
    v_request_id bigint;
begin
    select s.decrypted_secret
      into v_secret
      from vault.decrypted_secrets s
     where s.name = 'push_webhook_secret'
     limit 1;
    if v_secret is null or v_secret = '' then
        raise warning 'post_push_webhook: the Vault secret push_webhook_secret is missing; notification % stays queued', queue_id;
        return null;
    end if;

    select net.http_post(
               url                  := 'https://ofcgwdtgbfoeouckywwi.supabase.co/functions/v1/send-push',
               body                 := jsonb_build_object('id', queue_id),
               headers              := jsonb_build_object('Content-Type', 'application/json',
                                                          'x-push-secret', v_secret),
               timeout_milliseconds := 10000
           )
      into v_request_id;
    return v_request_id;
exception
    when others then
        raise warning 'post_push_webhook: could not post notification %: %', queue_id, sqlerrm;
        return null;
end;
$$;

-- enqueue_notification(kind, payload): internal. Inserts the queue row and
-- posts it. Returns the row id, or null if even the insert failed. Never
-- raises, so no trigger that calls it can fail the caller's write.
create or replace function public.enqueue_notification(kind text, payload jsonb)
returns bigint
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    v_id bigint;
begin
    insert into public.notification_queue (kind, payload)
    values (enqueue_notification.kind, coalesce(enqueue_notification.payload, '{}'::jsonb))
    returning id into v_id;

    perform public.post_push_webhook(v_id);
    return v_id;
exception
    when others then
        raise warning 'enqueue_notification(%): %', enqueue_notification.kind, sqlerrm;
        return null;
end;
$$;

-- 5g. Wording. push_snippet(): internal; collapses whitespace and caps the
--     text at 120 characters (119 + an ellipsis).
create or replace function public.push_snippet(content text)
returns text
language sql
immutable
security definer
set search_path = ''
as $$
    select case
               when char_length(s.t) <= 120 then s.t
               else rtrim(left(s.t, 119)) || '…'
           end
      from (select btrim(regexp_replace(coalesce(content, ''), '\s+', ' ', 'g')) as t) s;
$$;

-- notification_messages(queue_id): service role only (send-push). One row
-- per device that should get the push: token, environment, title, body,
-- data (a jsonb object merged into the APNs payload; data.type routes the
-- tap). Every recipient rule and all wording live here, evaluated at send
-- time, so a deleted event, comment or applicant (or one already approved)
-- sends nothing. Event pushes stop once the event has started. "Has access"
-- below is the access rule written inline.
--   member_approved   -> that member, always (if still approved)
--   admin_new_request -> admins with notify_admin, while the applicant is pending
--   admin_new_report  -> admins with notify_admin (not the reporter), while
--                        the reporter is still an approved member
--   new_event         -> members with access + notify_club_news (not the creator)
--   new_announcement  -> members with access + notify_club_news (not the author)
--   reply             -> the post's author, unless they wrote the reply, a
--                        block exists either way, or they lack access /
--                        notify_replies
--   waitlist_promoted -> that member, while still going, with access +
--                        notify_reminders
--   event_reminder    -> members going, with access + notify_reminders
--   trial_ending      -> that member while the trial runs, unless admin,
--                        comped or paying, if notify_reminders
create or replace function public.notification_messages(queue_id bigint)
returns table (
    token       text,
    environment text,
    title       text,
    body        text,
    data        jsonb
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_kind    text;
    v_payload jsonb;
    v_event   public.events%rowtype;
    v_local   timestamp;
    v_actor   uuid;
    v_target  uuid;
    v_post    uuid;
    v_name    text;
    v_title   text;
    v_body    text;
    v_trial   timestamptz;
    v_days    integer;
    v_today   date := (now() at time zone 'America/New_York')::date;
begin
    select q.kind, q.payload
      into v_kind, v_payload
      from public.notification_queue q
     where q.id = notification_messages.queue_id;
    if not found then
        return;
    end if;

    if v_kind = 'member_approved' then
        return query
            select d.token, d.environment,
                   'You''re in'::text,
                   'Welcome to Dukes Social Club. Your membership has been approved.'::text,
                   jsonb_build_object('type', 'membership')
              from public.device_tokens d
              join public.profiles p on p.id = d.profile_id
             where p.id = (v_payload ->> 'profile_id')::uuid
               and p.status = 'approved';

    elsif v_kind = 'admin_new_request' then
        select coalesce(nullif(btrim(p.first_name), ''), 'Someone')
          into v_name
          from public.profiles p
         where p.id = (v_payload ->> 'profile_id')::uuid
           and p.status = 'pending';
        if not found then
            return;
        end if;
        return query
            select d.token, d.environment,
                   'New membership request'::text,
                   v_name || ' wants to join Dukes.',
                   jsonb_build_object('type', 'admin_requests')
              from public.device_tokens d
              join public.profiles a on a.id = d.profile_id
             where a.is_admin
               and a.status = 'approved'
               and a.notify_admin;

    elsif v_kind = 'admin_new_report' then
        -- Checked again at send time (rows queued earlier, or re-posted by
        -- retry_notifications): only reports from approved members alert.
        select r.reporter_id
          into v_actor
          from public.reports r
          join public.profiles rp on rp.id = r.reporter_id and rp.status = 'approved'
         where r.id = (v_payload ->> 'report_id')::uuid;
        if not found then
            return;
        end if;
        return query
            select d.token, d.environment,
                   'New report'::text,
                   'A member reported something. Review it in the Admin Panel.'::text,
                   jsonb_build_object('type', 'admin_reports')
              from public.device_tokens d
              join public.profiles a on a.id = d.profile_id
             where a.is_admin
               and a.status = 'approved'
               and a.notify_admin
               and a.id is distinct from v_actor;

    elsif v_kind = 'new_event' then
        select e.* into v_event from public.events e where e.id = (v_payload ->> 'event_id')::uuid;
        if not found or v_event.starts_at <= now() then
            return;
        end if;
        v_actor := nullif(v_payload ->> 'actor_id', '')::uuid;
        v_local := v_event.starts_at at time zone 'America/New_York';
        v_title := 'New event: ' || v_event.title;
        v_body  := to_char(v_local, 'Dy, Mon FMDD') || ' at ' || to_char(v_local, 'FMHH12:MI AM')
                   || coalesce(' · ' || nullif(btrim(v_event.location), ''), '');
        return query
            select d.token, d.environment, v_title, v_body,
                   jsonb_build_object('type', 'event', 'id', v_event.id)
              from public.device_tokens d
              join public.profiles p on p.id = d.profile_id
             where p.status = 'approved'
               and p.accepted_guidelines_at is not null
               and (   p.is_admin
                    or p.membership_comped
                    or (p.trial_ends_at is not null and p.trial_ends_at > now())
                    or p.subscription_status in ('active', 'trialing', 'past_due'))
               and p.notify_club_news
               and p.id is distinct from v_actor;

    elsif v_kind = 'new_announcement' then
        select a.title, a.body
          into v_title, v_body
          from public.announcements a
         where a.id = (v_payload ->> 'announcement_id')::uuid;
        if not found then
            return;
        end if;
        v_actor := nullif(v_payload ->> 'actor_id', '')::uuid;
        return query
            select d.token, d.environment, v_title, public.push_snippet(v_body),
                   jsonb_build_object('type', 'home')
              from public.device_tokens d
              join public.profiles p on p.id = d.profile_id
             where p.status = 'approved'
               and p.accepted_guidelines_at is not null
               and (   p.is_admin
                    or p.membership_comped
                    or (p.trial_ends_at is not null and p.trial_ends_at > now())
                    or p.subscription_status in ('active', 'trialing', 'past_due'))
               and p.notify_club_news
               and p.id is distinct from v_actor;

    elsif v_kind = 'reply' then
        select c.body, c.post_id, c.author_id, po.author_id,
               coalesce(nullif(btrim(ca.first_name), ''), 'Someone')
          into v_body, v_post, v_actor, v_target, v_name
          from public.post_comments c
          join public.posts po on po.id = c.post_id
          join public.profiles ca on ca.id = c.author_id and ca.status = 'approved'
         where c.id = (v_payload ->> 'comment_id')::uuid;
        if not found or v_target = v_actor then
            return;
        end if;
        if exists (
            select 1 from public.member_blocks b
             where (b.blocker_id = v_target and b.blocked_id = v_actor)
                or (b.blocker_id = v_actor and b.blocked_id = v_target)
        ) then
            return;
        end if;
        return query
            select d.token, d.environment,
                   v_name || ' replied to your post',
                   public.push_snippet(v_body),
                   jsonb_build_object('type', 'post', 'id', v_post)
              from public.device_tokens d
              join public.profiles p on p.id = d.profile_id
             where p.id = v_target
               and p.status = 'approved'
               and p.accepted_guidelines_at is not null
               and (   p.is_admin
                    or p.membership_comped
                    or (p.trial_ends_at is not null and p.trial_ends_at > now())
                    or p.subscription_status in ('active', 'trialing', 'past_due'))
               and p.notify_replies;

    elsif v_kind = 'waitlist_promoted' then
        select e.* into v_event from public.events e where e.id = (v_payload ->> 'event_id')::uuid;
        if not found or v_event.starts_at <= now() then
            return;
        end if;
        v_target := (v_payload ->> 'profile_id')::uuid;
        return query
            select d.token, d.environment,
                   'You''re in for ' || v_event.title,
                   'A spot opened up, so you''re now going.'::text,
                   jsonb_build_object('type', 'event', 'id', v_event.id)
              from public.device_tokens d
              join public.profiles p on p.id = d.profile_id
              join public.event_rsvps r on r.profile_id = p.id
                                       and r.event_id = v_event.id
                                       and r.status = 'going'
             where p.id = v_target
               and p.status = 'approved'
               and p.accepted_guidelines_at is not null
               and (   p.is_admin
                    or p.membership_comped
                    or (p.trial_ends_at is not null and p.trial_ends_at > now())
                    or p.subscription_status in ('active', 'trialing', 'past_due'))
               and p.notify_reminders;

    elsif v_kind = 'event_reminder' then
        select e.* into v_event from public.events e where e.id = (v_payload ->> 'event_id')::uuid;
        if not found
           or v_event.starts_at <= now()
           or (v_event.starts_at at time zone 'America/New_York')::date <> v_today then
            return;
        end if;
        v_local := v_event.starts_at at time zone 'America/New_York';
        v_title := 'Today: ' || v_event.title;
        v_body  := 'Starts at ' || to_char(v_local, 'FMHH12:MI AM')
                   || coalesce(' at ' || nullif(btrim(v_event.location), ''), '');
        return query
            select d.token, d.environment, v_title, v_body,
                   jsonb_build_object('type', 'event', 'id', v_event.id)
              from public.device_tokens d
              join public.profiles p on p.id = d.profile_id
              join public.event_rsvps r on r.profile_id = p.id
                                       and r.event_id = v_event.id
                                       and r.status = 'going'
             where p.status = 'approved'
               and p.accepted_guidelines_at is not null
               and (   p.is_admin
                    or p.membership_comped
                    or (p.trial_ends_at is not null and p.trial_ends_at > now())
                    or p.subscription_status in ('active', 'trialing', 'past_due'))
               and p.notify_reminders;

    elsif v_kind = 'trial_ending' then
        v_target := (v_payload ->> 'profile_id')::uuid;
        select p.trial_ends_at
          into v_trial
          from public.profiles p
         where p.id = v_target
           and p.status = 'approved'
           and p.notify_reminders
           and not p.is_admin
           and not p.membership_comped
           and coalesce(p.subscription_status, '') not in ('active', 'trialing', 'past_due')
           and p.trial_ends_at > now();
        if not found then
            return;
        end if;
        v_days := (v_trial at time zone 'America/New_York')::date - v_today;
        if v_days < 1 then
            return;
        end if;
        v_title := case
                       when v_days = 1 then 'Your free trial ends tomorrow'
                       else 'Your free trial ends ' || to_char(v_trial at time zone 'America/New_York', 'Mon FMDD')
                   end;
        return query
            select d.token, d.environment, v_title,
                   'Add your membership to keep access to Dukes.'::text,
                   jsonb_build_object('type', 'membership')
              from public.device_tokens d
             where d.profile_id = v_target;
    end if;
end;
$$;

revoke execute on function public.notification_messages(bigint) from public, anon, authenticated;
grant  execute on function public.notification_messages(bigint) to service_role;

-- 5h. The triggers that queue pushes. Each one is an AFTER trigger whose
--     whole body is wrapped in an exception handler (and enqueue_notification
--     never raises), so a push problem can't fail the write that caused it.
--     actor_id is the signed-in caller, left out of their own news.

-- member_approved: any change of status to 'approved' (approve_member,
-- approve_applicant, the dashboard).
create or replace function public.profiles_notify_approved()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform public.enqueue_notification('member_approved', jsonb_build_object('profile_id', new.id));
    return null;
exception
    when others then
        raise warning 'profiles_notify_approved: %', sqlerrm;
        return null;
end;
$$;

drop trigger if exists profiles_notify_approved_trigger on public.profiles;
create trigger profiles_notify_approved_trigger
    after update of status on public.profiles
    for each row
    when (new.status = 'approved' and old.status is distinct from 'approved')
    execute function public.profiles_notify_approved();

-- admin_new_request: a new profile (sign-up, via handle_new_user) is pending.
create or replace function public.profiles_notify_new_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform public.enqueue_notification('admin_new_request', jsonb_build_object('profile_id', new.id));
    return null;
exception
    when others then
        raise warning 'profiles_notify_new_request: %', sqlerrm;
        return null;
end;
$$;

drop trigger if exists profiles_notify_new_request_trigger on public.profiles;
create trigger profiles_notify_new_request_trigger
    after insert on public.profiles
    for each row
    when (new.status = 'pending')
    execute function public.profiles_notify_new_request();

-- admin_new_report: a new report from an approved member, at most one push
-- per 10 minutes. The reports_insert policy (0004, unchanged because build 9
-- uses it) lets any signed-in account file a report, including a pending
-- applicant or a removed member, so without these checks a REST loop could
-- buzz every admin's phone once per row. The app only offers Report on
-- member screens, so nothing legitimate is dropped, and one push already
-- brings the admin to the Reports list, which shows every report.
create or replace function public.reports_notify_admins()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not exists (
        select 1 from public.profiles p
         where p.id = new.reporter_id
           and p.status = 'approved'
    ) then
        return null;
    end if;
    if exists (
        select 1 from public.notification_queue q
         where q.kind = 'admin_new_report'
           and q.created_at > now() - interval '10 minutes'
    ) then
        return null;
    end if;
    perform public.enqueue_notification(
        'admin_new_report',
        jsonb_build_object('report_id', new.id, 'reporter_id', new.reporter_id));
    return null;
exception
    when others then
        raise warning 'reports_notify_admins: %', sqlerrm;
        return null;
end;
$$;

drop trigger if exists reports_notify_admins_trigger on public.reports;
create trigger reports_notify_admins_trigger
    after insert on public.reports
    for each row execute function public.reports_notify_admins();

-- new_event: a new event that hasn't started yet.
create or replace function public.events_notify_new()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform public.enqueue_notification(
        'new_event',
        jsonb_build_object('event_id', new.id, 'actor_id', auth.uid()));
    return null;
exception
    when others then
        raise warning 'events_notify_new: %', sqlerrm;
        return null;
end;
$$;

drop trigger if exists events_notify_new_trigger on public.events;
create trigger events_notify_new_trigger
    after insert on public.events
    for each row
    when (new.starts_at > now())
    execute function public.events_notify_new();

-- new_announcement: any new announcement.
create or replace function public.announcements_notify_new()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform public.enqueue_notification(
        'new_announcement',
        jsonb_build_object('announcement_id', new.id, 'actor_id', auth.uid()));
    return null;
exception
    when others then
        raise warning 'announcements_notify_new: %', sqlerrm;
        return null;
end;
$$;

drop trigger if exists announcements_notify_new_trigger on public.announcements;
create trigger announcements_notify_new_trigger
    after insert on public.announcements
    for each row execute function public.announcements_notify_new();

-- reply: a reply on someone else's post (blocks and preferences are checked
-- at send time).
create or replace function public.post_comments_notify_reply()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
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
$$;

drop trigger if exists post_comments_notify_reply_trigger on public.post_comments;
create trigger post_comments_notify_reply_trigger
    after insert on public.post_comments
    for each row execute function public.post_comments_notify_reply();

-- 5i. The daily job and the retry job (pg_cron, below).
-- enqueue_daily_reminders(): one event_reminder per event that starts later
-- today (New York date) with someone going, and one trial_ending per member
-- whose trial ends 7 days or 1 day from today (New York dates), skipping
-- admins, comped and paying members. Safe to run twice on the same day: rows
-- already queued since midnight New York are not queued again.
create or replace function public.enqueue_daily_reminders()
returns integer
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    v_today     date        := (now() at time zone 'America/New_York')::date;
    v_day_start timestamptz := ((now() at time zone 'America/New_York')::date::timestamp) at time zone 'America/New_York';
    v_count     integer     := 0;
    v_row       record;
begin
    for v_row in
        select e.id
          from public.events e
         where (e.starts_at at time zone 'America/New_York')::date = v_today
           and e.starts_at > now()
           and exists (
               select 1 from public.event_rsvps r
                where r.event_id = e.id
                  and r.status = 'going')
           and not exists (
               select 1 from public.notification_queue q
                where q.kind = 'event_reminder'
                  and q.payload ->> 'event_id' = e.id::text
                  and q.created_at >= v_day_start)
         order by e.starts_at
    loop
        perform public.enqueue_notification('event_reminder', jsonb_build_object('event_id', v_row.id));
        v_count := v_count + 1;
    end loop;

    for v_row in
        select p.id,
               (p.trial_ends_at at time zone 'America/New_York')::date - v_today as days_left
          from public.profiles p
         where p.status = 'approved'
           and p.notify_reminders
           and not p.is_admin
           and not p.membership_comped
           and coalesce(p.subscription_status, '') not in ('active', 'trialing', 'past_due')
           and p.trial_ends_at > now()
           and (p.trial_ends_at at time zone 'America/New_York')::date - v_today in (7, 1)
           and not exists (
               select 1 from public.notification_queue q
                where q.kind = 'trial_ending'
                  and q.payload ->> 'profile_id' = p.id::text
                  and q.created_at >= v_day_start)
    loop
        perform public.enqueue_notification(
            'trial_ending',
            jsonb_build_object('profile_id', v_row.id, 'days_left', v_row.days_left));
        v_count := v_count + 1;
    end loop;

    return v_count;
end;
$$;

-- retry_notifications(): re-posts unsent rows with fewer than 5 attempts that
-- are older than 2 minutes (and younger than a day, so a row whose post can
-- never succeed, e.g. while send-push isn't deployed, stops being retried).
-- send-push skips rows that were sent meanwhile. Returns how many it posted.
create or replace function public.retry_notifications()
returns integer
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    v_id    bigint;
    v_count integer := 0;
begin
    for v_id in
        select q.id
          from public.notification_queue q
         where q.sent_at is null
           and q.attempts < 5
           and q.created_at < now() - interval '2 minutes'
           and q.created_at > now() - interval '1 day'
         order by q.id
         limit 200
    loop
        if public.post_push_webhook(v_id) is not null then
            v_count := v_count + 1;
        end if;
    end loop;
    return v_count;
end;
$$;

-- Internal functions and trigger functions: nobody calls these over the API
-- (triggers don't check EXECUTE; the cron jobs run as postgres, the owner).
revoke execute on function public.promote_waitlist(uuid)                       from public, anon, authenticated, service_role;
revoke execute on function public.event_rsvps_capacity_gate()                  from public, anon, authenticated, service_role;
revoke execute on function public.event_rsvps_promote_waitlist()               from public, anon, authenticated, service_role;
revoke execute on function public.events_capacity_promote()                    from public, anon, authenticated, service_role;
revoke execute on function public.allocate_member_number()                     from public, anon, authenticated, service_role;
revoke execute on function public.assert_member_number_free(integer, uuid)     from public, anon, authenticated, service_role;
revoke execute on function public.profiles_release_rsvps()                     from public, anon, authenticated, service_role;
revoke execute on function public.profiles_promote_on_access()                 from public, anon, authenticated, service_role;
revoke execute on function public.post_push_webhook(bigint)                    from public, anon, authenticated, service_role;
revoke execute on function public.enqueue_notification(text, jsonb)            from public, anon, authenticated, service_role;
revoke execute on function public.push_snippet(text)                           from public, anon, authenticated, service_role;
revoke execute on function public.profiles_notify_approved()                   from public, anon, authenticated, service_role;
revoke execute on function public.profiles_notify_new_request()                from public, anon, authenticated, service_role;
revoke execute on function public.reports_notify_admins()                      from public, anon, authenticated, service_role;
revoke execute on function public.events_notify_new()                          from public, anon, authenticated, service_role;
revoke execute on function public.announcements_notify_new()                   from public, anon, authenticated, service_role;
revoke execute on function public.post_comments_notify_reply()                 from public, anon, authenticated, service_role;
revoke execute on function public.enqueue_daily_reminders()                    from public, anon, authenticated, service_role;
revoke execute on function public.retry_notifications()                        from public, anon, authenticated, service_role;

-- 5j. Schedules (pg_cron runs in UTC here): the daily reminders at 14:00 UTC
--     (10 AM in New York in summer, 9 AM in winter) and the retry every 10
--     minutes. Existing jobs with these names are removed first.
select cron.unschedule(j.jobid)
  from cron.job j
 where j.jobname in ('dukes-daily-reminders', 'dukes-retry-notifications');

select cron.schedule('dukes-daily-reminders',     '0 14 * * *',   'select public.enqueue_daily_reminders();');
select cron.schedule('dukes-retry-notifications', '*/10 * * * *', 'select public.retry_notifications();');

-- ----------------------------------------------------------------------------
-- 6. delete_my_account(): the club's only admin can't delete their account
--    (spec section 6; the same rule and message as the delete-account Edge
--    Function: the caller is an admin and no other profile is). Signature and
--    everything else unchanged from 0016.
-- ----------------------------------------------------------------------------
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin)
       and not exists (select 1 from public.profiles p where p.is_admin and p.id <> auth.uid()) then
        raise exception 'You’re the club’s only admin. Make someone else an admin before deleting your account.';
    end if;

    if exists (
        select 1
          from public.profiles p
         where p.id = auth.uid()
           and p.subscription_status in ('active', 'trialing', 'past_due', 'incomplete', 'unpaid', 'paused')
    ) then
        raise exception 'Please update Dukes from TestFlight to delete your account.';
    end if;

    delete from auth.users where id = auth.uid();
end;
$$;

revoke execute on function public.delete_my_account() from public, anon;
grant  execute on function public.delete_my_account() to authenticated;

-- ============================================================================
-- Done. Checks (run as the dashboard / service role):
--   -- the two jobs:
--   select jobname, schedule, command, active from cron.job order by jobname;
--   -- the secret exists (never select decrypted_secret into a shared screen):
--   select name, created_at from vault.secrets where name = 'push_webhook_secret';
--   -- recent pushes and how they went:
--   select id, kind, payload, created_at, sent_at, attempts, last_error
--     from public.notification_queue order by id desc limit 20;
--   -- pg_net's answers from send-push (kept 6 hours):
--   select id, status_code, content, error_msg, created
--     from net._http_response order by created desc limit 20;
--   -- spots per upcoming event:
--   select e.title, e.capacity,
--          count(*) filter (where r.status = 'going')    as going,
--          count(*) filter (where r.status = 'waitlist') as waitlist
--     from public.events e
--     left join public.event_rsvps r on r.event_id = e.id
--    where e.starts_at > now() group by e.id order by e.starts_at;
-- ============================================================================
