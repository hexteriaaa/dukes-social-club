-- ============================================================================
-- Dukes — optional end time on events
-- Applied via the Supabase connection on 2026-09-19, after 0014.
-- Null means no end time is shown, so existing events are unaffected.
-- ============================================================================

alter table public.events add column if not exists ends_at timestamptz;

alter table public.events drop constraint if exists events_ends_after_starts;
alter table public.events add  constraint events_ends_after_starts
    check (ends_at is null or ends_at > starts_at);

comment on column public.events.ends_at is
    'Optional end of the event; must be after starts_at. Null = no end time shown.';
