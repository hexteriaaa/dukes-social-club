-- ============================================================================
-- Dukes — member directory (Phase 2)
-- Run this whole file once in the Supabase SQL Editor, AFTER 0006.
--
-- Why this exists: until now every approved member could read every other
-- approved member's FULL profile row over the API — including fields they
-- chose to hide (occupation / neighborhood / instagram) and private billing
-- state (subscription_status, stripe_customer_id). The app honored the
-- show_* toggles, but the database did not.
--
-- After this migration:
--   * direct table reads are limited to your own row (admins keep full read)
--   * the directory is served by `directory_members()`, which returns only
--     the columns the directory needs and NULLs out anything the member has
--     switched off. The privacy toggles are now enforced server-side.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. The redacted directory feed.
--    SECURITY DEFINER so it can read profiles past RLS; the WHERE clause is
--    what gates access (approved members only, approved members returned).
-- ----------------------------------------------------------------------------
drop function if exists public.directory_members();

create function public.directory_members()
returns table (
    id            uuid,
    first_name    text,
    photo_url     text,
    member_number integer,
    bio           text,
    interests     text[],
    occupation    text,
    neighborhood  text,
    instagram     text,
    created_at    timestamptz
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
        p.created_at
    from public.profiles p
    where p.status = 'approved'
      and public.is_approved_member()   -- caller must be an approved member
    order by p.first_name asc, p.member_number asc nulls last;
$$;

revoke execute on function public.directory_members() from anon, public;
grant  execute on function public.directory_members() to authenticated;

-- ----------------------------------------------------------------------------
-- 2. Narrow the direct-read policy to your own row.
--    Admins keep full read through `profiles_admin_select` (0002), and the
--    SECURITY DEFINER RPCs (pending_applicants, approve_member, deny_member,
--    directory_members) are unaffected.
--
--    NOTE: the app must be on the build that calls directory_members() —
--    after this runs, `select * from profiles` no longer returns other members.
-- ----------------------------------------------------------------------------
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles
    for select
    using (auth.uid() = id);

-- ============================================================================
-- Done. Verify with:
--   select proname from pg_proc where proname = 'directory_members';
--   select policyname, qual from pg_policies
--     where tablename = 'profiles' and policyname = 'profiles_select';
-- ============================================================================
