-- ============================================================================
-- Dukes — optional link on partner perks (website, booking, menu)
-- Run this whole file once (Supabase SQL Editor or the Supabase connection).
-- It only touches public.partners, so it does not depend on 0016.
--
-- Apply it BEFORE uploading any app build after build 8 (the first with the
-- partner "Link" field): that build sends link_url on every partner save, and
-- PostgREST rejects a write to a column it doesn't know, so admin partner
-- edits would fail until this runs. Applying it early is safe: build 8 and
-- older never send link_url and ignore it when reading, and the new build
-- reads a missing link_url as no link.
--
-- Same rules as the event/announcement links in 0013: admin-written (the
-- existing partners_admin_write policy already restricts who can set it),
-- read through partners_select like every other partner column, and
-- constrained to http(s) so a link can't smuggle another URL scheme into the
-- app. No grant changes: partners only has table-level grants, which cover
-- new columns. Null means no link is shown, so existing partners are
-- unaffected.
-- ============================================================================

alter table public.partners add column if not exists link_url text;

alter table public.partners drop constraint if exists partners_link_url_scheme;
alter table public.partners add  constraint partners_link_url_scheme
    check (link_url is null or link_url ~* '^https?://[^[:space:]]+$');

comment on column public.partners.link_url is
    'Optional http(s) link shown on the perk (website, booking, menu). Null = no link shown.';
