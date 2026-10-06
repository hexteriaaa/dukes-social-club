-- ============================================================================
-- Dukes — server-side paywall + billing hardening (billing package)
-- Run this whole file once (Supabase SQL Editor or the Supabase connection),
-- AFTER 0015.
--
-- Apply it together with the billing Edge Functions, in this order:
--   1. deploy membership-price, delete-account, and the rewritten
--      create-subscription / stripe-webhook / create-portal-session
--      (the new webhook only ever writes the member's CURRENT subscription,
--      so a stale sibling can no longer knock a paying member's
--      subscription_status out of the access group);
--   2. apply this file;
--   3. ship the app build that calls delete-account (build 9), and move every
--      TestFlight tester onto it before anyone pays with the live Stripe keys
--      (see the build 8 caveat in section 5).
-- Installed build 8 apps keep working (they route on membership_activated_at,
-- which the new functions still mirror). Build 8's in-app account deletion
-- calls delete_my_account(), which cannot cancel Stripe billing: section 5
-- keeps it working for members with no live subscription, and makes it
-- refuse with "Please update Dukes from TestFlight to delete your account."
-- for members whose subscription could still charge.
--
-- THE ACCESS RULE (mirrored exactly in the Edge Functions and in the app):
--   a profile has membership access iff
--       status = 'approved'
--   and accepted_guidelines_at is not null
--   and (   is_admin
--        or membership_comped
--        or (trial_ends_at is not null and trial_ends_at > now())
--        or subscription_status in ('active', 'trialing', 'past_due'))
--   past_due is deliberately an access status: it is Stripe dunning (card
--   retries). Access ends when Stripe moves the subscription to canceled or
--   unpaid. membership_activated_at is a legacy mirror for build 8 only;
--   nothing here gates on it.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. has_active_membership(): the access rule for the signed-in caller.
--    SECURITY DEFINER because members can only read their own profile row
--    and anon can read none; it only ever looks at auth.uid()'s row.
--    Not callable by anon directly. RLS still reaches it for anon requests
--    through is_approved_member() (also SECURITY DEFINER, so the EXECUTE
--    check happens as the function owner), which keeps anon results an
--    empty set rather than a "permission denied" error (see 0010, section 4).
-- ----------------------------------------------------------------------------
create or replace function public.has_active_membership()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1
          from public.profiles p
         where p.id = auth.uid()
           and p.status = 'approved'
           and p.accepted_guidelines_at is not null
           and (   p.is_admin
                or p.membership_comped
                or (p.trial_ends_at is not null and p.trial_ends_at > now())
                or p.subscription_status in ('active', 'trialing', 'past_due'))
    );
$$;

comment on function public.has_active_membership() is
    'Membership access for auth.uid(): approved AND guidelines accepted AND '
    '(admin OR comped OR trial running OR Stripe status active/trialing/past_due). '
    'Mirrored in the billing Edge Functions and Profile.hasMembershipAccess in the app.';

revoke execute on function public.has_active_membership() from public, anon;
grant  execute on function public.has_active_membership() to authenticated;

-- ----------------------------------------------------------------------------
-- 2. is_approved_member() now means "has membership access".
--    The name is kept because every content policy and member RPC already
--    calls it: announcements / events / event_photos / gallery_photos /
--    partners SELECT; posts / post_comments / post_likes / member_blocks /
--    messages INSERT; the post-images storage INSERT (and, from section 4,
--    UPDATE); and directory_members(), feed_posts(), post_comments_for(),
--    event_attendees(). Replacing this one body enforces the paywall on all
--    of them at once, so an approved-but-unpaid account gets nothing back
--    through PostgREST either.
--    CREATE OR REPLACE keeps the existing grants (anon included, on purpose:
--    see 0010, section 4).
-- ----------------------------------------------------------------------------
create or replace function public.is_approved_member()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.has_active_membership();
$$;

comment on function public.is_approved_member() is
    'Legacy name kept because every content RLS policy and member RPC calls it. '
    'Since 0016 it is exactly has_active_membership() (approved + guidelines + paid/comped/trial/admin).';

-- ----------------------------------------------------------------------------
-- 3. event_rsvps: split the single own-row ALL policy so that only members
--    with access can create or change an RSVP. A member whose membership
--    lapsed can still see and withdraw their own RSVPs.
--    The app writes RSVPs with an upsert on (event_id, profile_id)
--    (EventService.setRSVP, returning the row), i.e.
--    INSERT ... ON CONFLICT DO UPDATE ... RETURNING, which needs the INSERT,
--    UPDATE and SELECT policies below — all of them pass for a member with
--    access writing their own row.
-- ----------------------------------------------------------------------------
drop policy if exists event_rsvps_own        on public.event_rsvps;
drop policy if exists event_rsvps_select_own on public.event_rsvps;
drop policy if exists event_rsvps_insert_own on public.event_rsvps;
drop policy if exists event_rsvps_update_own on public.event_rsvps;
drop policy if exists event_rsvps_delete_own on public.event_rsvps;

create policy event_rsvps_select_own on public.event_rsvps
    for select to authenticated
    using (auth.uid() = profile_id);

create policy event_rsvps_insert_own on public.event_rsvps
    for insert to authenticated
    with check (auth.uid() = profile_id and public.is_approved_member());

create policy event_rsvps_update_own on public.event_rsvps
    for update to authenticated
    using      (auth.uid() = profile_id and public.is_approved_member())
    with check (auth.uid() = profile_id and public.is_approved_member());

create policy event_rsvps_delete_own on public.event_rsvps
    for delete to authenticated
    using (auth.uid() = profile_id);

-- ----------------------------------------------------------------------------
-- 4. post-images storage UPDATE: members with access only.
--    0011 gated the INSERT policy on is_approved_member() but not UPDATE, so a
--    lapsed account could still overwrite the bytes of the photos on its old
--    posts (a Storage API PUT, or an upsert onto an existing name), and
--    feed_posts() keeps serving those posts to paying members. Same own-folder
--    rule as 0011, plus the gate, on both the existing and the new row.
--    StorageService uploads with upsert, which only needs this policy when
--    the name already exists (new names go through the INSERT policy).
--    Deleting stays open to the owner (post_images_delete is unchanged).
-- ----------------------------------------------------------------------------
drop policy if exists post_images_update_own on storage.objects;
create policy post_images_update_own on storage.objects
    for update to authenticated
    using (
        bucket_id = 'post-images'
        and (storage.foldername(name))[1] = auth.uid()::text
        and public.is_approved_member()
    )
    with check (
        bucket_id = 'post-images'
        and (storage.foldername(name))[1] = auth.uid()::text
        and public.is_approved_member()
    );

-- ----------------------------------------------------------------------------
-- 5. delete_my_account(): only while no Stripe subscription can charge.
--    It deletes the auth user but cannot cancel a Stripe subscription, so a
--    member who used it with a live subscription kept being charged. The app
--    (build 9 on) never calls it: the delete-account Edge Function replaces
--    it, cancelling every live subscription first, then removing the member's
--    storage files, then deleting the user. Installed build 8 apps still call
--    it, so it stays callable (signed-in users only, as in 0010; restated
--    below) and now refuses while subscription_status is a live status, one
--    that could still charge: active, trialing, past_due, incomplete, unpaid,
--    paused. Build 8 shows the exception message as is. Everyone else is
--    deleted exactly as before.
--    Build 8 caveat: it removes the member's photos from Storage BEFORE it
--    calls this, so a build 8 member with a live subscription has already
--    lost their post photos and avatar when the refusal comes back (the
--    account, posts and billing stay). Hence step 3 of the apply order.
-- ----------------------------------------------------------------------------
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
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

comment on function public.delete_my_account() is
    'Legacy account deletion for installed build 8 apps. Refuses while the caller''s '
    'subscription_status could still charge (active/trialing/past_due/incomplete/unpaid/paused); '
    'the app uses the delete-account Edge Function, which cancels Stripe billing first.';

revoke execute on function public.delete_my_account() from public, anon;
grant  execute on function public.delete_my_account() to authenticated;

-- ----------------------------------------------------------------------------
-- 6. No client inserts into profiles. The handle_new_user() trigger creates
--    every profile row (SECURITY DEFINER, so unaffected) and the app only ever
--    selects and updates its own row (ProfileService). The table-level INSERT
--    grant let a client supply any column on insert, billing and comp columns
--    included, guarded only by the profiles_insert policy; remove it.
--    (Revoking the table-level privilege also removes it from every column.)
-- ----------------------------------------------------------------------------
revoke insert on table public.profiles from anon, authenticated;

-- ----------------------------------------------------------------------------
-- 7. Billing columns: written only by the Edge Functions (service role).
--    authenticated has no UPDATE on them (0002 re-granted only the editable
--    columns) and, after section 6, no INSERT either.
-- ----------------------------------------------------------------------------
comment on column public.profiles.subscription_status is
    'Status of the member''s CURRENT Stripe subscription (best of all their subscriptions), '
    'written only by the stripe-webhook / create-subscription Edge Functions. '
    'active/trialing/past_due grant access.';
comment on column public.profiles.stripe_subscription_id is
    'Id of the member''s CURRENT Stripe subscription (see subscription_status). Edge Functions only.';
comment on column public.profiles.membership_activated_at is
    'LEGACY mirror for installed build 8 apps, which route on it: set while the current '
    'subscription is active/trialing/past_due, null otherwise. Nothing gates on it since 0016.';

-- ============================================================================
-- Done. approve_member() and set_membership_terms() are unchanged (same
-- signatures; comp and trial flags feed the access rule directly).
--
-- Check that every content read and member write goes through the gate
-- (run as the dashboard / service role). Anything marked OTHER needs a look:
--   select schemaname || '.' || tablename as object, policyname, cmd,
--          case when coalesce(qual, '') || coalesce(with_check, '') ~ 'is_approved_member\(\)' then 'paywalled'
--               when coalesce(qual, '') || coalesce(with_check, '') ~ 'is_admin\(\)'
--                and coalesce(qual, '') || coalesce(with_check, '') !~ 'auth\.uid\(\)'            then 'admin only'
--               when coalesce(qual, '') || coalesce(with_check, '') ~ 'auth\.uid\(\)'              then 'own rows'
--               else 'OTHER' end as gate
--     from pg_policies where schemaname in ('public', 'storage') order by 1, 3;
--
-- See who has access right now:
--   select first_name, member_number, is_admin, membership_comped, trial_ends_at,
--          subscription_status, membership_activated_at
--     from public.profiles where status = 'approved' order by member_number;
-- ============================================================================
