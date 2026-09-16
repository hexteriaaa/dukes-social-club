-- ============================================================================
-- Dukes — richer pending-applicant info for admins (includes email).
-- Run once in the Supabase SQL Editor, after 0001–0005.
-- ============================================================================

-- Emails live in auth.users, which the app can't read directly. This admin-only
-- SECURITY DEFINER function returns each pending applicant's profile fields plus
-- their email — so admins can vet requests — WITHOUT exposing emails to the
-- member directory (regular profile reads never include email).
create or replace function public.pending_applicants()
returns table (
    id uuid,
    first_name text,
    email text,
    occupation text,
    neighborhood text,
    instagram text,
    interests text[],
    bio text,
    photo_url text,
    created_at timestamptz
)
language plpgsql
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
               p.occupation,
               p.neighborhood,
               p.instagram,
               coalesce(p.interests, '{}'::text[]),
               p.bio,
               p.photo_url,
               p.created_at
        from public.profiles p
        join auth.users u on u.id = p.id
        where p.status = 'pending'
        order by p.created_at asc;
end;
$$;

grant execute on function public.pending_applicants() to authenticated;

-- ============================================================================
-- Done. Admins now see full applicant info (incl. email) on Pending Requests.
-- ============================================================================
