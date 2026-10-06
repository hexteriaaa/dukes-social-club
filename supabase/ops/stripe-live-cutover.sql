-- ============================================================================
-- Dukes — Stripe TEST -> LIVE cutover: clear test-mode billing data
--
--   *** DO NOT RUN until the Stripe LIVE keys are swapped in. ***
--
-- This is NOT a migration (it lives in supabase/ops/, never in migrations/).
-- Run it exactly once, at go-live, in the Supabase SQL Editor, AFTER all of:
--   * Supabase Edge Function secrets STRIPE_SECRET_KEY, STRIPE_WEBHOOK_SECRET
--     and STRIPE_PRICE_ID hold the LIVE values (sk_live_..., the live webhook
--     endpoint's whsec_..., the live price_...);
--   * the app's publishable key in Secrets.swift is pk_live_...;
-- and BEFORE members start paying with the live keys.
--
-- Why: every Stripe id stored today was created with the test keys. Stripe
-- ids look the same in both modes, so the database can't tell them apart, but
-- with the live keys every one of them answers "resource_missing". The Edge
-- Functions cope with a missing customer (create-subscription makes a new
-- one), but a leftover test status such as 'active' would keep granting
-- access to a member who has never paid for real. This clears all four billing
-- columns for every profile still holding test-mode data, so those members
-- see the payment screen and subscribe for real.
--
-- Who is affected: only members whose access came from a TEST subscription.
-- Admin, complimentary and free-trial access never depends on these columns
-- (see the access rule in migrations/0016_billing_paywall.sql), so they are
-- unaffected by construction. The test-mode customers and subscriptions in
-- Stripe are left alone (test mode never charges a real card).
--
-- How to run:
--   a) Highlight the STEP 1 query only and run it. Read the result: one row
--      per profile holding Stripe data, and whether it will be cleared. Save
--      that result somewhere (it's the only record of the old test ids).
--   b) If anyone has ALREADY paid with the live keys (for example your own
--      live smoke-test purchase), put their live cus_... id in the keep list
--      in BOTH STEP 1 and STEP 2 (search for KEEP LIST), then rerun STEP 1.
--   c) In STEP 2, set expected_rows to the number of rows STEP 1 marked
--      will_be_cleared = true. Then highlight and run everything from the
--      STEP 2 banner to the end of the file (STEP 2 + the after-report).
--
-- STEP 2 is a single DO block, so it is one transaction: it clears every
-- matching row or nothing. It refuses to change anything while expected_rows
-- is unset or doesn't match the rows it would clear (running the whole file
-- by accident therefore changes nothing). There is deliberately no explicit
-- BEGIN/COMMIT: an error after an explicit BEGIN would leave the SQL Editor's
-- session stuck in an aborted transaction.
-- ============================================================================


-- ============================================================================
-- STEP 1 — PREVIEW (read-only)
-- ============================================================================
with keep as (
    select array[]::text[] as customer_ids   -- KEEP LIST: e.g. array['cus_LiveId1']::text[]
)
select p.member_number,
       p.first_name,
       p.status,
       p.is_admin,
       p.membership_comped,
       p.trial_ends_at,
       p.stripe_customer_id,
       p.stripe_subscription_id,
       p.subscription_status,
       p.membership_activated_at,
       not coalesce(p.stripe_customer_id = any (k.customer_ids), false) as will_be_cleared,
       -- access after the cutover (the 0016 access rule without the Stripe term)
       coalesce(
           p.status = 'approved'
       and p.accepted_guidelines_at is not null
       and (   p.is_admin
            or p.membership_comped
            or (p.trial_ends_at is not null and p.trial_ends_at > now())),
       false) as keeps_access_without_stripe
  from public.profiles p
 cross join keep k
 where p.stripe_customer_id      is not null
    or p.stripe_subscription_id  is not null
    or p.subscription_status     is not null
    or p.membership_activated_at is not null
 order by p.member_number nulls last, p.created_at;


-- ============================================================================
-- STEP 2 — CUTOVER (writes; one transaction)
-- ============================================================================
do $cutover$
declare
    expected_rows integer := null;            -- SET THIS to STEP 1's will_be_cleared = true count
    keep_ids      text[]  := array[]::text[]; -- KEEP LIST: must match STEP 1
    cleared       integer;
begin
    if expected_rows is null then
        raise exception 'Not run: set expected_rows (the number of will_be_cleared = true rows from STEP 1) first. Nothing was changed.';
    end if;

    update public.profiles p
       set stripe_customer_id      = null,
           stripe_subscription_id  = null,
           subscription_status     = null,
           membership_activated_at = null
     where (   p.stripe_customer_id      is not null
            or p.stripe_subscription_id  is not null
            or p.subscription_status     is not null
            or p.membership_activated_at is not null)
       and not coalesce(p.stripe_customer_id = any (keep_ids), false);

    get diagnostics cleared = row_count;

    if cleared <> expected_rows then
        raise exception 'Not run: % rows matched but expected_rows is %. Rerun STEP 1 and check the keep list. Nothing was changed.',
            cleared, expected_rows;
    end if;

    raise notice 'Cleared test-mode billing data from % profile(s).', cleared;
end
$cutover$;

-- After-report: every profile's billing columns and access after the cutover.
-- Expect no Stripe ids except the keep list; admin/comped/trial rows still have access.
select p.member_number,
       p.first_name,
       p.status,
       p.is_admin,
       p.membership_comped,
       p.trial_ends_at,
       p.stripe_customer_id,
       p.stripe_subscription_id,
       p.subscription_status,
       p.membership_activated_at,
       coalesce(
           p.status = 'approved'
       and p.accepted_guidelines_at is not null
       and (   p.is_admin
            or p.membership_comped
            or (p.trial_ends_at is not null and p.trial_ends_at > now())
            or p.subscription_status in ('active', 'trialing', 'past_due')),
       false) as has_access_now
  from public.profiles p
 order by p.member_number nulls last, p.created_at;
