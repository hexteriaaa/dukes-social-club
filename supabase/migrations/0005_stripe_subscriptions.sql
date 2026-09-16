-- ============================================================================
-- Dukes — Stripe subscription tracking.
-- Run once in the Supabase SQL Editor, after 0001–0004.
-- ============================================================================

-- Columns the Stripe webhook writes (via the service role) to track membership.
-- membership_activated_at already exists (0003) and is what gates app access.
alter table public.profiles add column if not exists stripe_customer_id text;
alter table public.profiles add column if not exists stripe_subscription_id text;
alter table public.profiles add column if not exists subscription_status text;

-- The webhook looks members up by their Stripe customer id.
create index if not exists profiles_stripe_customer_idx
    on public.profiles(stripe_customer_id);

-- Note: these columns are NOT in the authenticated UPDATE grant from 0002, so a
-- member can never write them from the app — only the Edge Functions (service
-- role) can. Access stays gated by membership_activated_at, which the webhook
-- sets when the subscription becomes active.
-- ============================================================================
