-- Story 12.9: alerts and emails for tickets. docs/data-model-goal12.md §7.
-- OWNER REVIEW (CLAUDE.md §9): every function here is security definer. ticket_alert_users decides who is told,
-- fan_out_events is replaced (last in 9.2), and the jobs role gets two more functions and still no table right.

-- ---------------------------------------------------------------- The email queue.
-- A row collects one person's ticket alerts in one company until it is claimed. From then on it is closed: a retry
-- sends the same text under the same id (the provider's idempotency key), and a newer alert starts the next row.
-- RLS on, no policies: only the definer functions below.
create table private.ticket_email (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null references public.tenant (id),
  user_id     uuid not null references public.user_profile (id),
  status      text not null default 'pending' check (status in ('pending', 'sending', 'sent', 'failed', 'skipped')),
  attempts    integer not null default 0,
  next_try_at timestamptz not null default now(),
  claimed_at  timestamptz null,
  sent_at     timestamptz null,
  provider_id text null,
  last_error  text null,
  created_at  timestamptz not null default now()
);
create unique index ticket_email_open_uq on private.ticket_email (tenant_id, user_id) where claimed_at is null;
create index ticket_email_due_idx on private.ticket_email (next_try_at) where status in ('pending', 'sending');
create index ticket_email_sent_idx on private.ticket_email (sent_at) where status = 'sent';
alter table private.ticket_email enable row level security;
revoke all on private.ticket_email from public, anon, authenticated;

alter table public.notification add column ticket_email_id uuid null references private.ticket_email (id);
create index notification_ticket_email_idx on public.notification (ticket_email_id) where ticket_email_id is not null;

-- ---------------------------------------------------------------- Who is told.
-- §7, and §3.1 for "no lead": holders of ticket.manage. A lead who may not see this ticket counts as no lead, so
-- somebody always knows. Never the person who did it, and only people who may see the ticket (user_can: an active
-- member, with the asset in scope). An event that is not named here tells nobody.
create function private.ticket_alert_users(e private.outbox_event)
returns setof uuid language plpgsql stable security definer set search_path = '' as $$
declare
  p          jsonb := e.payload;
  v_kind     text  := substr(e.event_type, length('ticket.') + 1);
  v_asset    uuid  := (p ->> 'asset_id')::uuid;
  v_assignee uuid  := (p ->> 'assignee_user_id')::uuid;
  v_users    uuid[];
begin
  if v_kind in ('opened', 'reopened', 'moved', 'refused', 'backup') or (v_kind = 'undone' and v_assignee is null) then
    select array_agg(m.user_id) into v_users from public.assignment_group_member m
    where m.tenant_id = e.tenant_id and m.assignment_group_id = (p ->> 'assignment_group_id')::uuid and m.role = 'lead'
      and m.deleted_at is null and private.user_can(e.tenant_id, m.user_id, 'ticket', 'view', v_asset);
    if v_users is null then
      -- user_can only for people who hold the right at all: it is slow for a whole company.
      select array_agg(h.user_id) into v_users
      from (select distinct u.user_id from private.user_effective_permission u
            join public.domain_operation o on o.id = u.domain_operation_id and o.code = 'manage'
            join public.security_domain d on d.id = o.security_domain_id and d.code = 'ticket'
            where u.tenant_id = e.tenant_id) h
      where private.user_can(e.tenant_id, h.user_id, 'ticket', 'manage', v_asset);
    end if;
  end if;
  if v_kind in ('assigned', 'backup') then
    v_users := v_users || (p ->> 'to')::uuid;
  elsif v_kind = 'undone' then
    v_users := v_users || v_assignee;
  elsif v_kind in ('done', 'cancelled') then
    v_users := v_users || (p ->> 'reported_by_user_id')::uuid;
  end if;

  return query
    select distinct x.id from unnest(v_users) x (id)
    join public.user_profile f on f.id = x.id and f.kind = 'person'
    where x.id is distinct from (p ->> 'actor_user_id')::uuid
      and private.user_can(e.tenant_id, x.id, 'ticket', 'view', v_asset);
end;
$$;
revoke all on function private.ticket_alert_users(private.outbox_event) from public, anon, authenticated;

-- ---------------------------------------------------------------- The fan-out.
-- As 9.2, plus the ticket events. Each ticket alert that is also emailed joins the person's open ticket_email row,
-- or starts one. The upsert waits if that row is being claimed right now and then starts a new one, so an alert is
-- never added to an email that is on its way.
create or replace function private.fan_out_events(p_batch integer default 500)
returns integer language plpgsql volatile security definer set search_path = '' as $$
declare
  -- Alert and email. 12.10 adds ticket.fix_missed.
  v_emailed text[] := array['ticket.opened', 'ticket.reopened', 'ticket.moved', 'ticket.assigned', 'ticket.refused',
                            'ticket.backup', 'ticket.undone'];
  v_types   text[] := v_emailed || array['ticket.done', 'ticket.cancelled',
                            'obligation.due_soon', 'obligation.overdue', 'coverage.expiring', 'coverage.expired'];
  v_total   integer := 0;
  v_domain  text;
  e         private.outbox_event;
begin
  update private.outbox_event set published_at = now()
  where id in (select id from private.outbox_event
               where published_at is null and event_type <> all (v_types)
               order by occurred_at limit 50000 for update skip locked);

  for e in select * from private.outbox_event
           where published_at is null and attempts < 5 and event_type = any (v_types)
           order by occurred_at limit p_batch for update skip locked loop
    begin
      if e.event_type like 'ticket.%' then
        with who as (
          select m.user_id, m.email_digest and e.event_type = any (v_emailed) as emailed
          from private.ticket_alert_users(e) u (id)
          join public.tenant_membership m on m.tenant_id = e.tenant_id and m.user_id = u.id
        ), mail as (
          insert into private.ticket_email as q (tenant_id, user_id)
          select e.tenant_id, w.user_id from who w where w.emailed
          on conflict (tenant_id, user_id) where claimed_at is null do update set user_id = excluded.user_id
          returning q.id, q.user_id
        )
        -- to_you: the ticket went to this reader (a backup and the lead read the same event).
        insert into public.notification (tenant_id, user_id, event_id, event_type, domain, asset_id, payload,
                                         ticket_email_id, emailed_on)
        select e.tenant_id, w.user_id, e.id, e.event_type, 'ticket', a.id,
               e.payload || jsonb_build_object('asset_name', a.name, 'asset_tag', a.tag, 'ticket_id', e.aggregate_id,
                                               'to_you', e.payload ->> 'to' is not distinct from w.user_id::text),
               mail.id, case when mail.id is not null then (now() at time zone t.time_zone)::date end
        from who w
        join public.asset a on a.tenant_id = e.tenant_id and a.id = (e.payload ->> 'asset_id')::uuid and a.deleted_at is null
        join public.tenant t on t.id = e.tenant_id
        left join mail on mail.user_id = w.user_id
        on conflict (event_id, user_id) do nothing;
      else
        v_domain := case when e.event_type like 'obligation.%' then 'obligation' else 'coverage_contract' end;
        insert into public.notification (tenant_id, user_id, event_id, event_type, domain, asset_id, payload)
        select e.tenant_id, m.user_id, e.id, e.event_type, v_domain, a.id,
               e.payload || jsonb_build_object('asset_name', a.name, 'asset_tag', a.tag)
        from public.asset a
        join public.tenant_membership m on m.tenant_id = a.tenant_id and m.status = 'active' and m.deleted_at is null
        join public.user_profile p on p.id = m.user_id and p.kind = 'person'
        where a.tenant_id = e.tenant_id and a.id = (e.payload ->> 'asset_id')::uuid and a.deleted_at is null
          and private.user_can(e.tenant_id, m.user_id, v_domain, 'update', a.id)
        on conflict (event_id, user_id) do nothing;
      end if;
      update private.outbox_event set published_at = now() where id = e.id;
      v_total := v_total + 1;
    exception when others then
      update private.outbox_event set attempts = attempts + 1, last_error = left(sqlerrm, 500) where id = e.id;
    end;
  end loop;
  return v_total;
end;
$$;

-- ---------------------------------------------------------------- Claim and finish.
-- One email at a time, so a run that stops (the provider's daily limit) leaves the other rows open and still
-- collecting. Nothing once p_daily_cap ticket emails went out today; the provider counts UTC days. Otherwise as
-- claim_emails: skip locked, a row stuck in sending for 10 minutes is taken again, rights and switch are checked
-- again, and a row with no line left is skipped.
create function private.claim_ticket_email(p_daily_cap integer default 60)
returns table (id uuid, email text, display_name text, tenant_name text, date_format text, lines jsonb)
language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
declare
  r private.ticket_email;
begin
  if (select count(*) from private.ticket_email s
      where s.status = 'sent' and s.sent_at >= date_trunc('day', now(), 'UTC')) >= p_daily_cap then
    if exists (select 1 from private.ticket_email w where w.status = 'pending' and w.next_try_at <= now()) then
      raise warning 'ticket emails: % sent today, the rest wait until 00:00 UTC', p_daily_cap;
    end if;
    return;
  end if;
  loop
    update private.ticket_email q set status = 'sending', claimed_at = now()
    where q.id = (select d.id from private.ticket_email d
                  where (d.status = 'pending' and d.next_try_at <= now())
                     or (d.status = 'sending' and d.claimed_at < now() - interval '10 minutes')
                  order by d.next_try_at limit 1 for update skip locked)
    returning q.* into r;
    exit when not found;

    select r.id, p.email, p.display_name, t.name, t.date_format into id, email, display_name, tenant_name, date_format
    from public.user_profile p, public.tenant t where p.id = r.user_id and t.id = r.tenant_id;
    select jsonb_agg(jsonb_build_object('event_type', n.event_type, 'asset_id', n.asset_id, 'payload', n.payload)
                     order by n.created_at, n.payload -> 'ticket_no')
      into lines
    from public.notification n
    join public.tenant_membership m on m.tenant_id = n.tenant_id and m.user_id = n.user_id and m.email_digest
    where n.ticket_email_id = r.id and private.user_can(n.tenant_id, n.user_id, n.domain, 'view', n.asset_id);
    if lines is not null then
      return next;
      return;
    end if;
    update private.ticket_email q set status = 'skipped' where q.id = r.id;
  end loop;
end;
$$;

-- As finish_email: null error is sent; else again after 15 min, 1 h, 4 h, 12 h, and failed after 5 tries.
create function private.finish_ticket_email(p_id uuid, p_provider_id text, p_error text)
returns void language sql volatile security definer set search_path = '' as $$
  update private.ticket_email set
    status      = case when p_error is null then 'sent' when attempts + 1 >= 5 then 'failed' else 'pending' end,
    attempts    = attempts + case when p_error is null then 0 else 1 end,
    sent_at     = case when p_error is null then now() end,
    provider_id = p_provider_id,
    last_error  = left(p_error, 500),
    next_try_at = case when p_error is null then next_try_at
                       else now() + ('{15 minutes,1 hour,4 hours,12 hours}'::interval[])[least(attempts + 1, 4)] end
  where id = p_id and status = 'sending';
$$;
revoke all on function private.claim_ticket_email(integer), private.finish_ticket_email(uuid, text, text) from public, anon, authenticated;
grant execute on function private.claim_ticket_email(integer), private.finish_ticket_email(uuid, text, text) to assetly_jobs;

-- ---------------------------------------------------------------- The daily summary leaves tickets out.
-- Same bodies as 9.1 plus one condition each: a ticket alert is emailed by the queue above or not at all.
-- claim_emails picks its lines by emailed_on, which ticket alerts now carry too.
create or replace function private.queue_email_digests(p_now timestamptz default now(), p_hour integer default 8)
returns integer language sql volatile security definer set search_path = '' as $$
  with c as (
    select distinct n.tenant_id, n.user_id, (p_now at time zone t.time_zone)::date as d
    from public.notification n
    join public.tenant t on t.id = n.tenant_id and t.deleted_at is null
    join public.tenant_membership m on m.tenant_id = n.tenant_id and m.user_id = n.user_id
                                   and m.status = 'active' and m.deleted_at is null and m.email_digest
    where n.emailed_on is null and n.read_at is null and n.domain <> 'ticket'
      and extract(hour from p_now at time zone t.time_zone) >= p_hour
  ), i as (
    insert into private.notification_email (tenant_id, user_id, digest_date)
    select tenant_id, user_id, d from c
    on conflict (tenant_id, user_id, digest_date) do nothing
    returning tenant_id, user_id, digest_date
  ), s as (
    update public.notification n set emailed_on = i.digest_date
    from i
    where n.tenant_id = i.tenant_id and n.user_id = i.user_id and n.emailed_on is null and n.read_at is null
      and n.domain <> 'ticket'
    returning 1
  )
  select count(*)::int from i;
$$;

create or replace function private.claim_emails(p_limit integer default 50)
returns table (id uuid, email text, display_name text, tenant_name text, date_format text, lines jsonb)
language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
declare
  r record;
begin
  for r in
    with c as (
      select e.id from private.notification_email e
      where (e.status = 'pending' and e.next_try_at <= now())
         or (e.status = 'sending' and e.claimed_at < now() - interval '10 minutes')
      order by e.next_try_at limit p_limit for update skip locked
    )
    update private.notification_email e set status = 'sending', claimed_at = now()
    from c where e.id = c.id
    returning e.id, e.tenant_id, e.user_id, e.digest_date
  loop
    id := r.id;
    select p.email, p.display_name, t.name, t.date_format into email, display_name, tenant_name, date_format
    from public.user_profile p, public.tenant t where p.id = r.user_id and t.id = r.tenant_id;
    select jsonb_agg(jsonb_build_object('event_type', n.event_type, 'asset_id', n.asset_id, 'payload', n.payload)
                     order by n.created_at)
      into lines
    from public.notification n
    join public.tenant_membership m on m.tenant_id = n.tenant_id and m.user_id = n.user_id and m.email_digest
    where n.tenant_id = r.tenant_id and n.user_id = r.user_id and n.emailed_on = r.digest_date and n.domain <> 'ticket'
      and private.user_can(n.tenant_id, n.user_id, n.domain, 'view', n.asset_id);
    if lines is null then
      update private.notification_email set status = 'skipped' where private.notification_email.id = r.id;
    else
      return next;
    end if;
  end loop;
end;
$$;

-- ---------------------------------------------------------------- Go-live.
-- Ticket events from before today tell nobody. The old fan-out has passed by all but the last minute's.
update private.outbox_event set published_at = now() where published_at is null and event_type like 'ticket.%';
