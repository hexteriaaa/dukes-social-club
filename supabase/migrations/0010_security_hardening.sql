-- ============================================================================
-- Dukes — pre-launch security hardening
-- Applied directly via the Supabase connection on 2026-09-16, after 0004.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Remove the pre-Stripe placeholder. It set membership_activated_at for the
--    caller, so any signed-in member could mark themselves paid with one
--    request to /rest/v1/rpc/activate_membership_placeholder. The app now
--    activates memberships only through the Stripe webhook.
-- ----------------------------------------------------------------------------
drop function if exists public.activate_membership_placeholder();

-- ----------------------------------------------------------------------------
-- 2. RPCs the app calls: signed-in users only.
--    Postgres grants EXECUTE to PUBLIC by default, so revoking from `anon`
--    alone would change nothing — PUBLIC has to go too. Each function still
--    enforces its own rules (auth.uid(), is_admin()).
-- ----------------------------------------------------------------------------
revoke execute on function public.accept_guidelines()                            from public, anon;
revoke execute on function public.approve_member(uuid, boolean, integer)         from public, anon;
revoke execute on function public.deny_member(uuid)                              from public, anon;
revoke execute on function public.pending_applicants()                           from public, anon;
revoke execute on function public.set_membership_terms(uuid, boolean, integer)   from public, anon;
revoke execute on function public.delete_my_account()                            from public, anon;

grant execute on function public.accept_guidelines()                             to authenticated;
grant execute on function public.approve_member(uuid, boolean, integer)          to authenticated;
grant execute on function public.deny_member(uuid)                               to authenticated;
grant execute on function public.pending_applicants()                            to authenticated;
grant execute on function public.set_membership_terms(uuid, boolean, integer)    to authenticated;
grant execute on function public.delete_my_account()                             to authenticated;

-- ----------------------------------------------------------------------------
-- 3. Trigger functions: nobody needs to call these over the API.
--    Postgres does not check EXECUTE when a trigger fires (verified on this
--    project before applying), so sign-up and profile edits keep working.
-- ----------------------------------------------------------------------------
revoke execute on function public.handle_new_user()        from public, anon, authenticated;
revoke execute on function public.profiles_before_update() from public, anon, authenticated;
revoke execute on function public.messages_before_update() from public, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 4. Deliberately NOT changed: is_admin() and is_approved_member().
--    RLS policies call them for every query, and EXECUTE *is* checked there.
--    Revoking from anon would turn a harmless empty result into a
--    "permission denied" error for any request that goes out without a
--    session (e.g. mid token refresh). They only return false for anon.
-- ============================================================================
