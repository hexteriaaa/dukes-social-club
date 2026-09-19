-- ============================================================================
-- Dukes — per-event control of who can see the RSVP list
-- Applied via the Supabase connection on 2026-09-19, after 0013.
--
-- Defaults to true (visible to every approved member), matching the two
-- events that already exist. An admin can switch any event to private, in
-- which case only admins can see who answered.
-- ============================================================================

alter table public.events
    add column if not exists rsvp_list_public boolean not null default true;

comment on column public.events.rsvp_list_public is
    'true = every approved member sees the attendee list; false = admins only.';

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
     order by case r.status when 'going' then 0 when 'maybe' then 1 else 2 end,
              p.first_name asc;
$$;
revoke execute on function public.event_attendees(uuid) from public, anon;
grant  execute on function public.event_attendees(uuid) to authenticated;
