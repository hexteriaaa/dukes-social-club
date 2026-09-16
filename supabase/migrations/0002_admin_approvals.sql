-- ============================================================================
-- Dukes — in-app admin approvals (approve / deny pending members)
-- Run this whole file once in the Supabase SQL Editor, AFTER 0001.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Allow a 'rejected' status (in addition to pending / approved)
-- ----------------------------------------------------------------------------
alter table public.profiles drop constraint if exists profiles_status_check;
alter table public.profiles
    add constraint profiles_status_check
    check (status in ('pending', 'approved', 'rejected'));

-- ----------------------------------------------------------------------------
-- 2. Admins can read every profile (needed to see pending applicants).
--    Regular members still only see their own row + approved members (0001).
--    Permissive policies are OR-combined, so this only widens admin reads.
-- ----------------------------------------------------------------------------
drop policy if exists profiles_admin_select on public.profiles;
create policy profiles_admin_select on public.profiles
    for select using (public.is_admin());

-- ----------------------------------------------------------------------------
-- 3. Re-define the profile update guard to additionally allow updates that
--    come through the approved admin RPCs below. Those RPCs set a transaction-
--    local flag; nothing a normal client can set. Everything else keeps the
--    0001 behavior exactly (members can't self-approve; dashboard/service-role
--    updates assign a member number on approval).
-- ----------------------------------------------------------------------------
create or replace function public.profiles_before_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    -- Allow privileged column changes ONLY when invoked via approve_member /
    -- deny_member (they set this transaction-local GUC just before updating).
    if coalesce(current_setting('app.bypass_profile_guard', true), '') = 'on' then
        return new;
    end if;

    if auth.uid() is not null then
        -- Regular authenticated member editing their own row: lock privileged columns.
        new.id            := old.id;
        new.status        := old.status;
        new.member_number := old.member_number;
        new.is_admin      := old.is_admin;
        new.created_at    := old.created_at;
    else
        -- Privileged update (dashboard / service role): assign member number on approval.
        if new.status = 'approved'
           and old.status is distinct from 'approved'
           and new.member_number is null then
            new.member_number := nextval('public.member_number_seq');
        end if;
    end if;
    return new;
end;
$$;

-- ----------------------------------------------------------------------------
-- 4. Approve / deny RPCs — admin-only, SECURITY DEFINER.
--    approve_member: sets status='approved' and assigns the next member number
--    if one isn't already set. deny_member: sets status='rejected'.
-- ----------------------------------------------------------------------------
create or replace function public.approve_member(target uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.is_admin() then
        raise exception 'Not authorized: admin only';
    end if;
    -- Temporarily lift the profile guard for this transaction only.
    perform set_config('app.bypass_profile_guard', 'on', true);
    update public.profiles
       set status = 'approved',
           member_number = coalesce(member_number, nextval('public.member_number_seq'))
     where id = target;
end;
$$;

create or replace function public.deny_member(target uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.is_admin() then
        raise exception 'Not authorized: admin only';
    end if;
    perform set_config('app.bypass_profile_guard', 'on', true);
    update public.profiles
       set status = 'rejected'
     where id = target;
end;
$$;

grant execute on function public.approve_member(uuid) to authenticated;
grant execute on function public.deny_member(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 5. Defense-in-depth: enforce the privileged-column lock with column-level
--    privileges, not only the trigger. After this, a direct authenticated/anon
--    UPDATE physically cannot write status / member_number / is_admin / id /
--    created_at — Postgres rejects it before RLS or the trigger even run.
--    Members can still edit their own editable fields; the SECURITY DEFINER
--    RPCs (which execute as the table owner) retain full write access.
-- ----------------------------------------------------------------------------
revoke update on public.profiles from anon, authenticated;
grant update (
    first_name,
    occupation,
    neighborhood,
    interests,
    instagram,
    bio,
    photo_url,
    show_occupation,
    show_neighborhood,
    show_instagram
) on public.profiles to authenticated;

-- ============================================================================
-- Done. Admins can now approve/deny from the app. Members still cannot
-- self-approve, and only these two RPCs can flip another member's status.
-- ============================================================================
