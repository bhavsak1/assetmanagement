-- Story 12.11: email the vendor from a ticket. docs/data-model-goal12.md §8.
-- OWNER REVIEW (CLAUDE.md §9): company data leaves the system here. Every function is security definer except
-- plain_email, vendor_email_limits and ticket_timeline. The browser names a ticket, a vendor, a contact and a note;
-- the address and every other word of the email are read here, under the sender's rights. assetly_jobs gets two more
-- functions and still no table right. Contract value, rates and costs are not read anywhere in this file.

-- ---------------------------------------------------------------- The queue.
-- facts is what the email says, as the sender saw it: every try sends the same text. It is dropped once the email is
-- sent or given up, so no address, problem text or note stays here. RLS on, no policies: only the functions below.
create table private.vendor_email (
  id                uuid primary key default gen_random_uuid(),
  tenant_id         uuid not null references public.tenant (id),
  ticket_id         uuid not null,
  vendor_id         uuid not null,
  vendor_contact_id uuid not null,
  user_id           uuid not null references public.user_profile (id),
  facts             jsonb null,
  status            text not null default 'pending' check (status in ('pending', 'sending', 'sent', 'failed')),
  attempts          integer not null default 0,
  -- The service sends at once. The job takes over when that did not happen.
  next_try_at       timestamptz not null default now() + interval '2 minutes',
  claimed_at        timestamptz null,
  sent_at           timestamptz null,
  provider_id       text null,
  last_error        text null,
  created_at        timestamptz not null default now(),
  check ((status in ('pending', 'sending')) = (facts is not null)),
  foreign key (tenant_id, ticket_id) references public.ticket (tenant_id, id),
  foreign key (tenant_id, vendor_id) references public.vendor (tenant_id, id),
  foreign key (tenant_id, vendor_contact_id) references public.vendor_contact (tenant_id, id)
);
-- Whatever the code does: never two emails on their way for one ticket.
create unique index vendor_email_waiting_uq on private.vendor_email (tenant_id, ticket_id) where status in ('pending', 'sending');
create index vendor_email_due_idx on private.vendor_email (next_try_at) where status in ('pending', 'sending');
create index vendor_email_ticket_idx on private.vendor_email (tenant_id, ticket_id, created_at);
create index vendor_email_day_idx on private.vendor_email ((coalesce(sent_at, created_at)));
alter table private.vendor_email enable row level security;
revoke all on private.vendor_email from public, anon, authenticated;

-- The limits (L5), in one place. all_day is the vendor emails of all companies together, out of the 100 emails a day
-- of the Resend free plan; one company gets at most half of it. Raise all_day with the plan: from 100 on, tenant_day
-- is what counts.
create function private.vendor_email_limits(out ticket_gap interval, out tenant_day integer, out all_day integer)
language sql immutable set search_path = '' as $$ select interval '1 hour', 50, 20 $$;

-- One plain address: no list, no "Name <address>", nothing that could be read as a second recipient.
-- shortcut: ASCII addresses only, allow more when a vendor has an address in another script.
create function private.plain_email(p text)
returns boolean language sql immutable set search_path = '' as $$
  select coalesce(length(p) <= 254 and p ~ '^[A-Za-z0-9.!#$%&''*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'
                  and p !~* '\.invalid$', false)
$$;

-- The vendors that cover an asset today, each once with its best contract, in the order of T7: warranty (extended
-- too), AMC, other cover; then the latest end. Both days of a contract are covered, and "expiring" is still cover.
create function private.vendor_cover(p_tenant uuid, p_asset_id uuid)
returns table (place bigint, vendor_id uuid, coverage_type text, reference text, end_date date)
language sql stable security definer set search_path = '' as $$
  select row_number() over (order by b.rank, b.end_date desc, b.id), b.vendor_id, b.coverage_type, b.reference, b.end_date
  from (select distinct on (c.vendor_id) c.id, c.vendor_id, c.coverage_type, c.reference, c.end_date, r.rank
        from public.coverage_asset ca
        join public.coverage c on c.tenant_id = ca.tenant_id and c.id = ca.coverage_id and c.deleted_at is null
        join public.vendor v on v.tenant_id = c.tenant_id and v.id = c.vendor_id and v.deleted_at is null
        join public.tenant tn on tn.id = ca.tenant_id
        cross join lateral (select case when c.coverage_type in ('warranty', 'extended_warranty') then 1
                                        when c.coverage_type = 'amc' then 2 else 3 end) r (rank)
        where ca.tenant_id = p_tenant and ca.asset_id = p_asset_id and ca.deleted_at is null
          and (now() at time zone tn.time_zone)::date between c.start_date and c.end_date
        order by c.vendor_id, r.rank, c.end_date desc, c.id) b
$$;

-- What the sender must be allowed to see, as all of it is in the email. Nobody gets a right through this screen.
create function private.may_email_vendor(p_asset_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.has_permission('vendor_core', 'view') and private.asset_in_scope('asset_core', 'view', p_asset_id)
     and private.asset_in_scope('coverage_contract', 'view', p_asset_id)
$$;
revoke all on function private.vendor_email_limits(), private.plain_email(text), private.vendor_cover(uuid, uuid),
  private.may_email_vendor(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- The draft: what the screen shows.
-- vendors: to choose from, in T7 order, each with its contacts that have an email (primary first).
-- blocked: why nothing can be sent now; null when it can. next_at: when it can again, where that is known.
-- facts: the words of the email, without the note. seen: their fingerprint, which send_vendor_email asks back.
-- No vendor or contact named: the first. One that is not in the list is refused (23514).
create function private.vendor_email_draft(p_ticket_id uuid, p_vendor_id uuid default null, p_contact_id uuid default null)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  t         public.ticket := private.lock_ticket(p_ticket_id, '{assignee,assign}');
  v_lim     record;
  v_day     timestamptz := date_trunc('day', now(), 'UTC');  -- the provider counts UTC days
  v_vendors jsonb;
  v         jsonb;
  c         jsonb;
  s         record;
  v_last    record;
  v_mine    bigint;
  v_all     bigint;
  v_blocked text;
  v_next    timestamptz;
  v_facts   jsonb;
begin
  if not private.may_email_vendor(t.asset_id) then
    raise exception 'not allowed to see the vendor or the cover of this asset' using errcode = '42501';
  end if;

  select jsonb_agg(jsonb_build_object('id', w.vendor_id, 'name', n.name, 'coverage_type', w.coverage_type,
           'reference', w.reference, 'end_date', w.end_date, 'contacts', coalesce(k.list, '[]')) order by w.place)
    into v_vendors
  from private.vendor_cover(t.tenant_id, t.asset_id) w
  join public.vendor n on n.tenant_id = t.tenant_id and n.id = w.vendor_id
  left join lateral (
    select jsonb_agg(jsonb_build_object('id', o.id, 'name', o.name, 'email', o.email, 'is_primary', o.is_primary)
                     order by o.is_primary desc, lower(o.name), o.id) as list
    from public.vendor_contact o
    where o.tenant_id = t.tenant_id and o.vendor_id = w.vendor_id and o.deleted_at is null and private.plain_email(o.email)) k on true;

  select e into v from jsonb_array_elements(v_vendors) with ordinality x (e, n)
  where p_vendor_id is null or e ->> 'id' = p_vendor_id::text order by n limit 1;
  if v is null and p_vendor_id is not null then
    raise exception 'this vendor does not cover the asset now' using errcode = '23514';
  end if;
  select e into c from jsonb_array_elements(v -> 'contacts') with ordinality x (e, n)
  where p_contact_id is null or e ->> 'id' = p_contact_id::text order by n limit 1;
  if c is null and p_contact_id is not null then
    raise exception 'this contact is not available' using errcode = '23514';
  end if;

  select p.display_name, case when p.kind = 'person' and private.plain_email(p.email) then p.email end as email into s
  from public.user_profile p where p.id = auth.uid();
  select e.status, e.sent_at, coalesce(e.sent_at, e.created_at) as at into v_last from private.vendor_email e
  where e.tenant_id = t.tenant_id and e.ticket_id = t.id and e.status <> 'failed' order by e.created_at desc limit 1;
  select * into v_lim from private.vendor_email_limits();
  -- Failed ones count here: each was a try. An email still waiting from yesterday counts for today.
  select count(*) filter (where e.tenant_id = t.tenant_id), count(*) into v_mine, v_all from private.vendor_email e
  where coalesce(e.sent_at, e.created_at) >= v_day or e.status in ('pending', 'sending');

  if v is null then v_blocked := 'no_cover';
  elsif s.email is null then v_blocked := 'no_sender_email';
  elsif v_last.status in ('pending', 'sending') then v_blocked := 'waiting';
  elsif v_last.at > now() - v_lim.ticket_gap then
    v_blocked := 'ticket_limit';
    v_next := v_last.at + v_lim.ticket_gap;
  elsif v_mine >= least(v_lim.tenant_day, v_lim.all_day / 2) then
    v_blocked := 'tenant_limit';
    v_next := v_day + interval '1 day';
  elsif v_all >= v_lim.all_day then
    v_blocked := 'all_limit';
    v_next := v_day + interval '1 day';
  elsif c is null then v_blocked := 'no_contact';
  end if;

  if v_blocked is null then
    select jsonb_strip_nulls(jsonb_build_object(
             'to', c ->> 'email', 'sender_name', s.display_name, 'sender_email', s.email,
             'tenant_name', tn.name, 'date_format', tn.date_format, 'ticket_no', t.ticket_no, 'title', t.title, 'details', t.details,
             'asset_name', a.name, 'asset_tag', a.tag, 'serial', a.serial_number, 'model', a.model,
             'location', case when private.has_permission('location_hierarchy', 'view') then (
               with recursive up as (
                 select l.name, l.parent_id, 1 as n from public.location l where l.tenant_id = t.tenant_id and l.id = a.location_id
                 union all
                 select l.name, l.parent_id, up.n + 1 from up join public.location l on l.tenant_id = t.tenant_id and l.id = up.parent_id)
               select string_agg(up.name, ', ' order by up.n) from up) end,
             'coverage_type', v ->> 'coverage_type', 'reference', v ->> 'reference', 'end_date', v ->> 'end_date'))
      into v_facts
    from public.asset a join public.tenant tn on tn.id = a.tenant_id
    where a.tenant_id = t.tenant_id and a.id = t.asset_id;
  end if;

  return jsonb_build_object('ticket_no', t.ticket_no, 'vendors', coalesce(v_vendors, '[]'),
    'vendor_id', v ->> 'id', 'contact_id', c ->> 'id', 'blocked', v_blocked, 'next_at', v_next, 'last_at', v_last.at,
    'facts', v_facts, 'seen', md5(v_facts::text));
end;
$$;

-- ---------------------------------------------------------------- Send.
-- Puts the email in the queue and returns {id}, or {blocked, next_at} and does nothing. "changed": the ticket, asset,
-- contract or contact is not what the sender saw in the preview. Called straight from a database connection it still
-- sends only what this file writes, to a contact of a vendor that covers the asset.
-- The ticket lock settles two taps, the advisory lock the limits across tickets. Always in this order.
create function private.send_vendor_email(p_ticket_id uuid, p_vendor_id uuid, p_contact_id uuid, p_seen text, p_note text default null)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  t      public.ticket := private.lock_ticket(p_ticket_id, '{assignee,assign}');
  v_note text := nullif(btrim(p_note, E' \t\r\n'), '');
  d      jsonb;
  v_id   uuid;
begin
  if length(v_note) > 1000 then
    raise exception 'the note is longer than 1000 characters' using errcode = '22001';
  end if;
  perform pg_advisory_xact_lock(hashtext('private.vendor_email'));
  d := private.vendor_email_draft(p_ticket_id, p_vendor_id, p_contact_id);
  if d ->> 'blocked' is not null then
    return jsonb_build_object('blocked', d -> 'blocked', 'next_at', d -> 'next_at');
  end if;
  if d ->> 'seen' is distinct from p_seen then
    return jsonb_build_object('blocked', 'changed', 'next_at', null);
  end if;
  insert into private.vendor_email (tenant_id, ticket_id, vendor_id, vendor_contact_id, user_id, facts)
  values (t.tenant_id, t.id, (d ->> 'vendor_id')::uuid, (d ->> 'contact_id')::uuid, auth.uid(),
          (d -> 'facts') || jsonb_strip_nulls(jsonb_build_object('note', v_note)))
  returning id into v_id;
  return jsonb_build_object('id', v_id);
end;
$$;
revoke all on function private.vendor_email_draft(uuid, uuid, uuid), private.send_vendor_email(uuid, uuid, uuid, text, text)
  from public, anon;
grant execute on function private.vendor_email_draft(uuid, uuid, uuid), private.send_vendor_email(uuid, uuid, uuid, text, text)
  to authenticated;

-- ---------------------------------------------------------------- Claim and finish, for the service.
-- Given up: the text goes, the timeline says so and the sender is told (ticket_alert_users, by "to").
-- p_reason: closed (the ticket), changed (the contact, the cover or the sender), failed (the provider).
create function private.give_up_vendor_email(r private.vendor_email, p_reason text, p_error text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  t public.ticket;
begin
  update private.vendor_email set status = 'failed', facts = null, last_error = left(p_error, 500) where id = r.id;
  select * into t from public.ticket where tenant_id = r.tenant_id and id = r.ticket_id;
  perform private.log_ticket_event(t, 'vendor_email_failed',
    p_data => jsonb_build_object('vendor_id', r.vendor_id, 'to', r.user_id, 'reason', p_reason), p_actor => null);
end;
$$;

-- With an id: that new email, for the send right after the tap. Without: the next one that is due, as
-- claim_ticket_email. Before every try the ticket must be open, the contact live with the same address and its vendor
-- covering the asset, and the sender still able to see the ticket. Not after 23 hours: the provider forgets an
-- idempotency key after 24, and a later retry could be a second email.
create function private.claim_vendor_email(p_id uuid default null)
returns table (id uuid, facts jsonb) language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
declare
  r        private.vendor_email;
  v_open   boolean;
  v_asset  uuid;
begin
  loop
    update private.vendor_email q set status = 'sending', claimed_at = now()
    where q.id = (select e.id from private.vendor_email e
                  where case when p_id is not null then e.id = p_id and e.status = 'pending' and e.attempts = 0
                             else (e.status = 'pending' and e.next_try_at <= now())
                               or (e.status = 'sending' and e.claimed_at < now() - interval '10 minutes') end
                  order by e.next_try_at limit 1 for update skip locked)
    returning q.* into r;
    exit when not found;

    select t.status in ('new', 'assigned', 'in_progress', 'on_hold') and t.deleted_at is null, t.asset_id into v_open, v_asset
    from public.ticket t where t.tenant_id = r.tenant_id and t.id = r.ticket_id;
    if not v_open then
      perform private.give_up_vendor_email(r, 'closed', 'the ticket is closed');
    elsif r.created_at < now() - interval '23 hours' then
      perform private.give_up_vendor_email(r, 'failed', coalesce(r.last_error, 'not accepted within 23 hours'));
    elsif not exists (select 1 from public.vendor_contact c
                      join private.vendor_cover(r.tenant_id, v_asset) w on w.vendor_id = c.vendor_id
                      where c.tenant_id = r.tenant_id and c.id = r.vendor_contact_id and c.deleted_at is null
                        and c.email = r.facts ->> 'to')
          or not private.user_can(r.tenant_id, r.user_id, 'ticket', 'view', v_asset) then
      perform private.give_up_vendor_email(r, 'changed', 'the contact, the cover or the sender changed');
    else
      return query select r.id, r.facts;
      return;
    end if;
    exit when p_id is not null;
  end loop;
end;
$$;

-- Null error: sent, and only now the timeline says so. Else again after 15 min, 1 h and 4 h, and given up after 4
-- tries, or at once when the provider says the email itself is wrong (p_final). Returns {status, at}.
create function private.finish_vendor_email(p_id uuid, p_provider_id text, p_error text, p_final boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  r private.vendor_email;
  t public.ticket;
begin
  select * into r from private.vendor_email where id = p_id and status = 'sending' for update;
  if not found then
    return null;
  end if;
  if p_error is null then
    update private.vendor_email set status = 'sent', sent_at = now(), provider_id = p_provider_id, facts = null, last_error = null
    where id = p_id;
    select * into t from public.ticket where tenant_id = r.tenant_id and id = r.ticket_id;
    perform private.log_ticket_event(t, 'vendor_emailed', p_data => jsonb_build_object('vendor_id', r.vendor_id), p_actor => r.user_id);
    return jsonb_build_object('status', 'sent', 'at', now());
  end if;
  update private.vendor_email set attempts = attempts + 1 where id = p_id;
  if p_final or r.attempts + 1 >= 4 then
    perform private.give_up_vendor_email(r, 'failed', p_error);
    return jsonb_build_object('status', 'failed');
  end if;
  update private.vendor_email set status = 'pending', last_error = left(p_error, 500),
    next_try_at = now() + ('{15 minutes,1 hour,4 hours}'::interval[])[r.attempts + 1]
  where id = p_id;
  return jsonb_build_object('status', 'waiting');
end;
$$;
revoke all on function private.give_up_vendor_email(private.vendor_email, text, text), private.claim_vendor_email(uuid),
  private.finish_vendor_email(uuid, text, text, boolean) from public, anon, authenticated;
grant execute on function private.claim_vendor_email(uuid), private.finish_vendor_email(uuid, text, text, boolean) to assetly_jobs;

-- ---------------------------------------------------------------- The shared daily share.
-- As 12.9, except that vendor emails sent today are part of the same p_daily_cap (L41): alerts give way to them.
create or replace function private.claim_ticket_email(p_daily_cap integer default 60)
returns table (id uuid, email text, display_name text, tenant_name text, date_format text, lines jsonb)
language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
declare
  r private.ticket_email;
begin
  if (select count(*) from private.ticket_email s
      where s.status = 'sent' and s.sent_at >= date_trunc('day', now(), 'UTC'))
     + (select count(*) from private.vendor_email s
        where s.status = 'sent' and coalesce(s.sent_at, s.created_at) >= date_trunc('day', now(), 'UTC')) >= p_daily_cap then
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

-- ---------------------------------------------------------------- Timeline, alert and button.
-- vendor_emailed: by the sender, when it was sent. vendor_email_failed: by the system. Both carry the vendor's id only.
alter table public.ticket_event drop constraint ticket_event_kind_check;
alter table public.ticket_event add constraint ticket_event_kind_check
  check (kind in ('opened', 'assigned', 'moved', 'started', 'held', 'resumed', 'refused', 'backup', 'edited', 'cancelled',
                  'reopened', 'commented', 'done', 'undone', 'respond_missed', 'fix_missed', 'unassigned',
                  'vendor_emailed', 'vendor_email_failed'));

-- As 12.7, plus the vendor's name as to_name. The function runs as the reader, so RLS gives the name only to people
-- who may see vendors; for the others it is null.
create or replace function public.ticket_timeline(p_ticket_id uuid)
returns table (id uuid, kind text, actor_user_id uuid, actor_name text, note text, data jsonb, to_name text,
               created_at timestamptz)
language sql stable set search_path = '' as $$
  select e.id, e.kind, e.actor_user_id, private.member_name(e.actor_user_id),
         coalesce(e.note, (select r.notes from public.service_record r
                           where e.kind = 'done' and r.tenant_id = e.tenant_id and r.id = (e.data ->> 'service_record_id')::uuid)),
         e.data,
         case when e.kind in ('opened', 'moved')
              then (select g.name from public.assignment_group g where g.tenant_id = e.tenant_id and g.id = (e.data ->> 'to')::uuid)
              when e.kind in ('vendor_emailed', 'vendor_email_failed')
              then (select v.name from public.vendor v where v.tenant_id = e.tenant_id and v.id = (e.data ->> 'vendor_id')::uuid)
              else private.member_name((e.data ->> 'to')::uuid) end,
         e.created_at
  from public.ticket_event e
  where e.ticket_id = p_ticket_id
  order by e.created_at desc, e.id;
$$;

-- As 12.10, plus the sender of a vendor email that could not be sent.
create or replace function private.ticket_alert_users(e private.outbox_event)
returns setof uuid language plpgsql stable security definer set search_path = '' as $$
declare
  p          jsonb := e.payload;
  v_kind     text  := substr(e.event_type, length('ticket.') + 1);
  v_asset    uuid  := (p ->> 'asset_id')::uuid;
  v_assignee uuid  := (p ->> 'assignee_user_id')::uuid;
  v_users    uuid[];
begin
  if v_kind in ('opened', 'reopened', 'moved', 'refused', 'backup', 'respond_missed', 'fix_missed', 'unassigned')
     or (v_kind = 'undone' and v_assignee is null) then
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
  if v_kind in ('assigned', 'backup', 'vendor_email_failed') then
    v_users := v_users || (p ->> 'to')::uuid;
  elsif v_kind in ('undone', 'fix_missed') then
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

-- As 12.10, plus ticket.vendor_email_failed (alert and email). A sent vendor email alerts nobody.
create or replace function private.fan_out_events(p_batch integer default 500)
returns integer language plpgsql volatile security definer set search_path = '' as $$
declare
  -- Alert and email.
  v_emailed text[] := array['ticket.opened', 'ticket.reopened', 'ticket.moved', 'ticket.assigned', 'ticket.refused',
                            'ticket.backup', 'ticket.undone', 'ticket.respond_missed', 'ticket.fix_missed', 'ticket.unassigned',
                            'ticket.vendor_email_failed'];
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

-- As 12.6, plus email_vendor: only with the rights above and a vendor that covers the asset today.
create or replace function private.ticket_actions(t public.ticket)
returns text[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(a.code order by a.code), '{}')
  from (values
    ('take',    '{member}'::text[],       '{new}'::text[]),
    ('assign',  '{assign}',               '{new,assigned,in_progress,on_hold}'),
    ('move',    '{worker}',               '{new,assigned,in_progress,on_hold}'),
    ('start',   '{assignee,assign}',      '{assigned}'),
    ('hold',    '{assignee,assign}',      '{in_progress}'),
    ('resume',  '{assignee,assign}',      '{on_hold}'),
    ('finish',  '{assignee,assign}',      '{in_progress}'),
    ('refuse',  '{assignee}',             '{assigned}'),
    ('edit',    '{assign}',               '{new,assigned,in_progress,on_hold}'),
    ('cancel',  '{assign,reporter_new}',  '{new,assigned,in_progress,on_hold}'),
    ('reopen',  '{assign}',               '{cancelled}'),
    ('email_vendor', '{assignee,assign}', '{new,assigned,in_progress,on_hold}'),
    ('comment', '{worker,reporter}',      '{new,assigned,in_progress,on_hold,done,cancelled}')
  ) a (code, who, statuses)
  where (select private.has_permission('ticket', 'view')) and (select private.tenant_can_write())
    and (select private.asset_in_scope('ticket', 'view', t.asset_id))
    and t.status = any (a.statuses)
    and a.who && (select private.ticket_roles(t))
    -- Without a group there is nobody to assign, and a disposed or removed asset takes no reopen.
    and (a.code <> 'assign' or t.assignment_group_id is not null)
    and (a.code <> 'finish' or case when t.obligation_id is null
                                    then (select private.asset_in_scope('service_record', 'create', t.asset_id))
                                    else (select private.asset_in_scope('obligation', 'complete', t.asset_id)) end)
    and (a.code <> 'email_vendor' or ((select private.may_email_vendor(t.asset_id))
                                      and exists (select 1 from private.vendor_cover(t.tenant_id, t.asset_id))))
    and (a.code <> 'reopen' or exists (select 1 from public.asset s where s.tenant_id = t.tenant_id and s.id = t.asset_id
                                       and s.deleted_at is null and s.status <> 'disposed'));
$$;
