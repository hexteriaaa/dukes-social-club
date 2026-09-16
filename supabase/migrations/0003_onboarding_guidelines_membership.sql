-- ============================================================================
-- Dukes — post-approval onboarding: community guidelines + membership gate.
-- Run once in the Supabase SQL Editor, after 0001 and 0002.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Track where each member is in onboarding.
--    accepted_guidelines_at: set when they accept the community guidelines.
--    membership_activated_at: set when membership is active (PLACEHOLDER for
--    Stripe — currently set by activate_membership_placeholder(); will be driven
--    by a Stripe webhook once payments are wired up).
-- ----------------------------------------------------------------------------
alter table public.profiles add column if not exists accepted_guidelines_at timestamptz;
alter table public.profiles add column if not exists membership_activated_at timestamptz;

-- ----------------------------------------------------------------------------
-- 2. RPCs that let a member advance their OWN onboarding. They run as the table
--    owner (SECURITY DEFINER) so they bypass the column-level UPDATE lock from
--    0002, and they only ever touch the caller's own row (auth.uid()). The
--    profiles_before_update trigger still re-locks id/status/member_number/
--    is_admin/created_at, so these RPCs can't escalate anything.
-- ----------------------------------------------------------------------------
create or replace function public.accept_guidelines()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.profiles
       set accepted_guidelines_at = now()
     where id = auth.uid();
end;
$$;

-- PLACEHOLDER: stands in for a successful Stripe payment. When Stripe is wired
-- up, delete this and set membership_activated_at from the Stripe webhook (using
-- the service role) instead of letting the client self-activate.
create or replace function public.activate_membership_placeholder()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.profiles
       set membership_activated_at = now()
     where id = auth.uid();
end;
$$;

grant execute on function public.accept_guidelines() to authenticated;
grant execute on function public.activate_membership_placeholder() to authenticated;

-- ============================================================================
-- Done. Approved members now pass through: guidelines -> membership -> app.
-- ============================================================================
