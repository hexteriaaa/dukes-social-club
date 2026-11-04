-- 0019_feed_post_push.sql
--
-- Push for new feed posts. Until now the feed only pushed a reply to the
-- post's author; a new post reached nobody. Now every member with access and
-- "Club news" on gets "New post from <name>" with the start of the post, except
-- the author and anyone with a block either way. Tapping opens the post
-- (data.type 'post', which builds 10+ already route).
--
-- To keep a burst of posts from buzzing every phone, one author queues at
-- most one post push per 10 minutes; their other posts still show in the feed.
--
-- Server only: no new app build is needed. Safe to re-run.

-- 1. Allow the new kind.
alter table public.notification_queue drop constraint if exists notification_queue_kind_check;
alter table public.notification_queue add  constraint notification_queue_kind_check
    check (kind in ('member_approved', 'admin_new_request', 'admin_new_report', 'new_event',
                    'new_announcement', 'reply', 'waitlist_promoted', 'event_reminder', 'trial_ending',
                    'new_post'));

-- 2. Recipients and wording: 0018's notification_messages, unchanged except
--    for the new_post branch at the end.
--      new_post -> members with access + notify_club_news, not the author,
--                  no block either way
create or replace function public.notification_messages(queue_id bigint)
returns table (
    token       text,
    environment text,
    title       text,
    body        text,
    data        jsonb
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_kind    text;
    v_payload jsonb;
    v_event   public.events%rowtype;
    v_local   timestamp;
    v_actor   uuid;
    v_target  uuid;
    v_post    uuid;
    v_name    text;
    v_title   text;
    v_body    text;
    v_trial   timestamptz;
    v_days    integer;
    v_today   date := (now() at time zone 'America/New_York')::date;
begin
    select q.kind, q.payload
      into v_kind, v_payload
      from public.notification_queue q
     where q.id = notification_messages.queue_id;
    if not found then
        return;
    end if;

    if v_kind = 'member_approved' then
        return query
            select d.token, d.environment,
                   'You''re in'::text,
                   'Welcome to Dukes Social Club. Your membership has been approved.'::text,
                   jsonb_build_object('type', 'membership')
              from public.device_tokens d
              join public.profiles p on p.id = d.profile_id
             where p.id = (v_payload ->> 'profile_id')::uuid
               and p.status = 'approved';

    elsif v_kind = 'admin_new_request' then
        select coalesce(nullif(btrim(p.first_name), ''), 'Someone')
          into v_name
          from public.profiles p
         where p.id = (v_payload ->> 'profile_id')::uuid
           and p.status = 'pending';
        if not found then
            return;
        end if;
        return query
            select d.token, d.environment,
                   'New membership request'::text,
                   v_name || ' wants to join Dukes.',
                   jsonb_build_object('type', 'admin_requests')
              from public.device_tokens d
              join public.profiles a on a.id = d.profile_id
             where a.is_admin
               and a.status = 'approved'
               and a.notify_admin;

    elsif v_kind = 'admin_new_report' then
        -- Checked again at send time (rows queued earlier, or re-posted by
        -- retry_notifications): only reports from approved members alert.
        select r.reporter_id
          into v_actor
          from public.reports r
          join public.profiles rp on rp.id = r.reporter_id and rp.status = 'approved'
         where r.id = (v_payload ->> 'report_id')::uuid;
        if not found then
            return;
        end if;
        return query
            select d.token, d.environment,
                   'New report'::text,
                   'A member reported something. Review it in the Admin Panel.'::text,
                   jsonb_build_object('type', 'admin_reports')
              from public.device_tokens d
              join public.profiles a on a.id = d.profile_id
             where a.is_admin
               and a.status = 'approved'
               and a.notify_admin
               and a.id is distinct from v_actor;

    elsif v_kind = 'new_event' then
        select e.* into v_event from public.events e where e.id = (v_payload ->> 'event_id')::uuid;
        if not found or v_event.starts_at <= now() then
            return;
        end if;
        v_actor := nullif(v_payload ->> 'actor_id', '')::uuid;
        v_local := v_event.starts_at at time zone 'America/New_York';
        v_title := 'New event: ' || v_event.title;
        v_body  := to_char(v_local, 'Dy, Mon FMDD') || ' at ' || to_char(v_local, 'FMHH12:MI AM')
                   || coalesce(' · ' || nullif(btrim(v_event.location), ''), '');
        return query
            select d.token, d.environment, v_title, v_body,
                   jsonb_build_object('type', 'event', 'id', v_event.id)
              from public.device_tokens d
              join public.profiles p on p.id = d.profile_id
             where p.status = 'approved'
               and p.accepted_guidelines_at is not null
               and (   p.is_admin
                    or p.membership_comped
                    or (p.trial_ends_at is not null and p.trial_ends_at > now())
                    or p.subscription_status in ('active', 'trialing', 'past_due'))
               and p.notify_club_news
               and p.id is distinct from v_actor;

    elsif v_kind = 'new_announcement' then
        select a.title, a.body
          into v_title, v_body
          from public.announcements a
         where a.id = (v_payload ->> 'announcement_id')::uuid;
        if not found then
            return;
        end if;
        v_actor := nullif(v_payload ->> 'actor_id', '')::uuid;
        return query
            select d.token, d.environment, v_title, public.push_snippet(v_body),
                   jsonb_build_object('type', 'home')
              from public.device_tokens d
              join public.profiles p on p.id = d.profile_id
             where p.status = 'approved'
               and p.accepted_guidelines_at is not null
               and (   p.is_admin
                    or p.membership_comped
                    or (p.trial_ends_at is not null and p.trial_ends_at > now())
                    or p.subscription_status in ('active', 'trialing', 'past_due'))
               and p.notify_club_news
               and p.id is distinct from v_actor;

    elsif v_kind = 'reply' then
        select c.body, c.post_id, c.author_id, po.author_id,
               coalesce(nullif(btrim(ca.first_name), ''), 'Someone')
          into v_body, v_post, v_actor, v_target, v_name
          from public.post_comments c
          join public.posts po on po.id = c.post_id
          join public.profiles ca on ca.id = c.author_id and ca.status = 'approved'
         where c.id = (v_payload ->> 'comment_id')::uuid;
        if not found or v_target = v_actor then
            return;
        end if;
        if exists (
            select 1 from public.member_blocks b
             where (b.blocker_id = v_target and b.blocked_id = v_actor)
                or (b.blocker_id = v_actor and b.blocked_id = v_target)
        ) then
            return;
        end if;
        return query
            select d.token, d.environment,
                   v_name || ' replied to your post',
                   public.push_snippet(v_body),
                   jsonb_build_object('type', 'post', 'id', v_post)
              from public.device_tokens d
              join public.profiles p on p.id = d.profile_id
             where p.id = v_target
               and p.status = 'approved'
               and p.accepted_guidelines_at is not null
               and (   p.is_admin
                    or p.membership_comped
                    or (p.trial_ends_at is not null and p.trial_ends_at > now())
                    or p.subscription_status in ('active', 'trialing', 'past_due'))
               and p.notify_replies;

    elsif v_kind = 'waitlist_promoted' then
        select e.* into v_event from public.events e where e.id = (v_payload ->> 'event_id')::uuid;
        if not found or v_event.starts_at <= now() then
            return;
        end if;
        v_target := (v_payload ->> 'profile_id')::uuid;
        return query
            select d.token, d.environment,
                   'You''re in for ' || v_event.title,
                   'A spot opened up, so you''re now going.'::text,
                   jsonb_build_object('type', 'event', 'id', v_event.id)
              from public.device_tokens d
              join public.profiles p on p.id = d.profile_id
              join public.event_rsvps r on r.profile_id = p.id
                                       and r.event_id = v_event.id
                                       and r.status = 'going'
             where p.id = v_target
               and p.status = 'approved'
               and p.accepted_guidelines_at is not null
               and (   p.is_admin
                    or p.membership_comped
                    or (p.trial_ends_at is not null and p.trial_ends_at > now())
                    or p.subscription_status in ('active', 'trialing', 'past_due'))
               and p.notify_reminders;

    elsif v_kind = 'event_reminder' then
        select e.* into v_event from public.events e where e.id = (v_payload ->> 'event_id')::uuid;
        if not found
           or v_event.starts_at <= now()
           or (v_event.starts_at at time zone 'America/New_York')::date <> v_today then
            return;
        end if;
        v_local := v_event.starts_at at time zone 'America/New_York';
        v_title := 'Today: ' || v_event.title;
        v_body  := 'Starts at ' || to_char(v_local, 'FMHH12:MI AM')
                   || coalesce(' at ' || nullif(btrim(v_event.location), ''), '');
        return query
            select d.token, d.environment, v_title, v_body,
                   jsonb_build_object('type', 'event', 'id', v_event.id)
              from public.device_tokens d
              join public.profiles p on p.id = d.profile_id
              join public.event_rsvps r on r.profile_id = p.id
                                       and r.event_id = v_event.id
                                       and r.status = 'going'
             where p.status = 'approved'
               and p.accepted_guidelines_at is not null
               and (   p.is_admin
                    or p.membership_comped
                    or (p.trial_ends_at is not null and p.trial_ends_at > now())
                    or p.subscription_status in ('active', 'trialing', 'past_due'))
               and p.notify_reminders;

    elsif v_kind = 'trial_ending' then
        v_target := (v_payload ->> 'profile_id')::uuid;
        select p.trial_ends_at
          into v_trial
          from public.profiles p
         where p.id = v_target
           and p.status = 'approved'
           and p.notify_reminders
           and not p.is_admin
           and not p.membership_comped
           and coalesce(p.subscription_status, '') not in ('active', 'trialing', 'past_due')
           and p.trial_ends_at > now();
        if not found then
            return;
        end if;
        v_days := (v_trial at time zone 'America/New_York')::date - v_today;
        if v_days < 1 then
            return;
        end if;
        v_title := case
                       when v_days = 1 then 'Your free trial ends tomorrow'
                       else 'Your free trial ends ' || to_char(v_trial at time zone 'America/New_York', 'Mon FMDD')
                   end;
        return query
            select d.token, d.environment, v_title,
                   'Add your membership to keep access to Dukes.'::text,
                   jsonb_build_object('type', 'membership')
              from public.device_tokens d
             where d.profile_id = v_target;

    elsif v_kind = 'new_post' then
        select po.id, po.author_id, po.body,
               coalesce(nullif(btrim(pa.first_name), ''), 'A member')
          into v_post, v_actor, v_body, v_name
          from public.posts po
          join public.profiles pa on pa.id = po.author_id and pa.status = 'approved'
         where po.id = (v_payload ->> 'post_id')::uuid;
        if not found then
            return;
        end if;
        return query
            select d.token, d.environment,
                   'New post from ' || v_name,
                   coalesce(nullif(public.push_snippet(v_body), ''), 'Shared a photo.'),
                   jsonb_build_object('type', 'post', 'id', v_post)
              from public.device_tokens d
              join public.profiles p on p.id = d.profile_id
             where p.status = 'approved'
               and p.accepted_guidelines_at is not null
               and (   p.is_admin
                    or p.membership_comped
                    or (p.trial_ends_at is not null and p.trial_ends_at > now())
                    or p.subscription_status in ('active', 'trialing', 'past_due'))
               and p.notify_club_news
               and p.id <> v_actor
               and not exists (
                   select 1 from public.member_blocks b
                    where (b.blocker_id = p.id and b.blocked_id = v_actor)
                       or (b.blocker_id = v_actor and b.blocked_id = p.id));
    end if;
end;
$$;

revoke execute on function public.notification_messages(bigint) from public, anon, authenticated;
grant  execute on function public.notification_messages(bigint) to service_role;

-- 3. Queue the push when a post is created (same shape as the 0018 triggers:
--    an AFTER trigger that can never fail the insert).
create or replace function public.posts_notify_new()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if exists (
        select 1 from public.notification_queue q
         where q.kind = 'new_post'
           and q.created_at > now() - interval '10 minutes'
           and q.payload ->> 'actor_id' = new.author_id::text
    ) then
        return null;
    end if;
    perform public.enqueue_notification(
        'new_post',
        jsonb_build_object('post_id', new.id, 'actor_id', new.author_id));
    return null;
exception
    when others then
        raise warning 'posts_notify_new: %', sqlerrm;
        return null;
end;
$$;

revoke execute on function public.posts_notify_new() from public, anon, authenticated, service_role;

drop trigger if exists posts_notify_new_trigger on public.posts;
create trigger posts_notify_new_trigger
    after insert on public.posts
    for each row execute function public.posts_notify_new();
