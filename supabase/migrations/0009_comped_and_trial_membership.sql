-- ============================================================================
-- Dukes — complimentary memberships + free trials
-- Run this whole file once in the Supabase SQL Editor, AFTER 0008.
--
-- Two new ways to grant access without an immediate charge:
--   * membership_comped = true  -> permanent free membership (founding members
--     who already paid the club directly). Never sees the payment screen.
--   * trial_ends_at = <date>    -> free access until that moment, then the
--     payment screen appears as normal.
--
-- Members CANNOT set these on themselves: migration 0002 revoked UPDATE on
-- profiles and re-granted it only for the specific editable columns, so any
-- column added after that (these two included) is unwritable by `authenticated`.
-- Only the SECURITY DEFINER RPCs below can change them.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Columns
-- ----------------------------------------------------------------------------
alter table public.profiles
    add column if not exists membership_comped boolean not null default false,
    add column if not exists trial_ends_at     timestamptz;

comment on column public.profiles.membership_comped is
    'True = permanent complimentary membership; bypasses the payment gate forever.';
comment on column public.profiles.trial_ends_at is
    'Free access until this moment; after it passes the payment gate applies again.';

-- ----------------------------------------------------------------------------
-- 2. approve_member now takes membership terms.
--    The old single-argument version is dropped: keeping both would make the
--    one-argument call ambiguous against the new defaults.
-- ----------------------------------------------------------------------------
drop function if exists public.approve_member(uuid);

create function public.approve_member(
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
           member_number     = coalesce(member_number, nextval('public.member_number_seq')),
           membership_comped = comp,
           trial_ends_at     = case
                                   when trial_days is null then trial_ends_at
                                   else now() + make_interval(days => trial_days)
                               end
     where id = target;
end;
$$;

grant execute on function public.approve_member(uuid, boolean, integer) to authenticated;

-- ----------------------------------------------------------------------------
-- 3. Change the terms of an ALREADY-approved member.
--    comp       : null = leave as-is, true/false = set
--    trial_days : null = leave as-is, 0 = clear the trial, >0 = trial from now
-- ----------------------------------------------------------------------------
create or replace function public.set_membership_terms(
    target      uuid,
    comp        boolean default null,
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
    if trial_days is not null and (trial_days < 0 or trial_days > 3650) then
        raise exception 'trial_days must be between 0 and 3650';
    end if;

    perform set_config('app.bypass_profile_guard', 'on', true);

    update public.profiles
       set membership_comped = coalesce(comp, membership_comped),
           trial_ends_at     = case
                                   when trial_days is null then trial_ends_at
                                   when trial_days = 0     then null
                                   else now() + make_interval(days => trial_days)
                               end
     where id = target;
end;
$$;

grant execute on function public.set_membership_terms(uuid, boolean, integer) to authenticated;

-- ============================================================================
-- Done. Handy admin one-liners (run as the dashboard / service role):
--   -- comp an existing member for life:
--   update public.profiles set membership_comped = true where id = '<uuid>';
--   -- give an existing member 30 more free days:
--   update public.profiles set trial_ends_at = now() + interval '30 days' where id = '<uuid>';
--   -- see who is on what:
--   select first_name, member_number, membership_comped, trial_ends_at,
--          subscription_status, membership_activated_at
--     from public.profiles where status = 'approved' order by member_number;
-- ============================================================================
