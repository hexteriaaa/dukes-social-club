-- ============================================================================
-- Dukes — App Store compliance: in-app account deletion + content reporting.
-- Run once in the Supabase SQL Editor, after 0001–0003.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Account deletion (Apple Guideline 5.1.1(v)).
--    A member can permanently delete their OWN account. Deleting the auth user
--    cascades to their profile and all owned rows (RSVPs, reports, etc.).
--    SECURITY DEFINER so it runs as the owner (which can delete from auth.users);
--    auth.uid() guarantees a caller can only ever delete themselves.
-- ----------------------------------------------------------------------------
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    delete from auth.users where id = auth.uid();
end;
$$;

grant execute on function public.delete_my_account() to authenticated;

-- ----------------------------------------------------------------------------
-- 2. Content reports (Apple Guideline 1.2 — a mechanism to report objectionable
--    content / users). Any member can file a report; admins review them.
-- ----------------------------------------------------------------------------
create table if not exists public.reports (
    id uuid primary key default gen_random_uuid(),
    reporter_id uuid not null references public.profiles(id) on delete cascade,
    content_type text not null,          -- e.g. 'gallery_photo', 'profile', 'message'
    content_reference text,              -- URL or id of the reported item
    reason text not null,
    details text,
    resolved boolean not null default false,
    created_at timestamptz not null default now()
);

alter table public.reports enable row level security;

-- A member files reports as themselves.
drop policy if exists reports_insert on public.reports;
create policy reports_insert on public.reports
    for insert
    with check (auth.uid() = reporter_id);

-- A member can see their own reports; admins see all.
drop policy if exists reports_select on public.reports;
create policy reports_select on public.reports
    for select
    using (auth.uid() = reporter_id or public.is_admin());

-- Only admins can resolve (update) reports.
drop policy if exists reports_admin_update on public.reports;
create policy reports_admin_update on public.reports
    for update
    using (public.is_admin())
    with check (public.is_admin());

grant select, insert, update on public.reports to authenticated;

-- ============================================================================
-- Done. Members can delete their account and report content; admins review
-- reports in the app's Admin Panel.
-- ============================================================================
