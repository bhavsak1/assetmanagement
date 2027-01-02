-- Story 12.10: respond and fix targets, late tickets, the hand-over to the backup when nobody has a ticket in time,
-- and tickets of people who left (docs/data-model-goal12.md §3.1, §4.2, §4.4, §6).
-- OWNER REVIEW (CLAUDE.md §9): the column grants on ticket_setting, the trigger that keeps the clocks, the three new
-- steps of the job, refuse_ticket, and who is told. No policy changes.

-- ---------------------------------------------------------------- The hours (T1). No row still means the defaults.
-- ticket_clocks below and SLA_DEFAULTS in TicketSla.tsx repeat these numbers for a company without a row.
alter table public.ticket_setting
  add column respond_breakdown_hours smallint not null default 4   check (respond_breakdown_hours between 1 and 2160),
  add column respond_planned_hours   smallint not null default 24  check (respond_planned_hours between 1 and 2160),
  add column respond_request_hours   smallint not null default 24  check (respond_request_hours between 1 and 2160),
  add column fix_high_hours          smallint not null default 24  check (fix_high_hours between 1 and 2160),
  add column fix_medium_hours        smallint not null default 72  check (fix_medium_hours between 1 and 2160),
  add column fix_low_hours           smallint not null default 168 check (fix_low_hours between 1 and 2160);
grant insert (respond_breakdown_hours, respond_planned_hours, respond_request_hours, fix_high_hours, fix_medium_hours, fix_low_hours)
  on public.ticket_setting to authenticated;
grant update (respond_breakdown_hours, respond_planned_hours, respond_request_hours, fix_high_hours, fix_medium_hours, fix_low_hours)
  on public.ticket_setting to authenticated;

-- "Save" on the SLA tab. Invoker, as save_ticket_default: the 12.7 policies decide (ticket_config.manage).
create function public.save_ticket_sla(p_respond_breakdown integer, p_respond_planned integer, p_respond_request integer,
                                       p_fix_high integer, p_fix_medium integer, p_fix_low integer)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if not (private.has_permission('ticket_config', 'manage') and private.tenant_can_write()) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  insert into public.ticket_setting (tenant_id, respond_breakdown_hours, respond_planned_hours, respond_request_hours,
                                     fix_high_hours, fix_medium_hours, fix_low_hours)
  values (private.current_tenant_id(), p_respond_breakdown, p_respond_planned, p_respond_request, p_fix_high, p_fix_medium, p_fix_low)
  on conflict (tenant_id) do update
    set respond_breakdown_hours = excluded.respond_breakdown_hours, respond_planned_hours = excluded.respond_planned_hours,
        respond_request_hours = excluded.respond_request_hours, fix_high_hours = excluded.fix_high_hours,
        fix_medium_hours = excluded.fix_medium_hours, fix_low_hours = excluded.fix_low_hours;
end;
$$;
revoke all on function public.save_ticket_sla(integer, integer, integer, integer, integer, integer) from public, anon;
grant execute on function public.save_ticket_sla(integer, integer, integer, integer, integer, integer) to authenticated;

-- ---------------------------------------------------------------- The clocks of one ticket.
alter table public.ticket
  add column respond_by        timestamptz null,  -- null: open before 12.10 and somebody had it already
  add column responded_at      timestamptz null,  -- since when somebody has it; null again when it goes back to new
  add column respond_missed_at timestamptz null,  -- set once per respond clock, so the job acts once
  add column fix_by            timestamptz null,  -- moved on by the time on hold
  add column fix_hours         smallint null,     -- the hours in fix_by, for a later priority change; null when planned
  add column fix_missed_at     timestamptz null;  -- set once per fix target, so the alert goes once
create index ticket_respond_due_idx on public.ticket (tenant_id, respond_by)
  where status = 'new' and respond_missed_at is null and deleted_at is null;
create index ticket_fix_due_idx on public.ticket (tenant_id, fix_by)
  where status in ('new', 'assigned', 'in_progress') and fix_missed_at is null and deleted_at is null;

-- The one place that sets and moves the targets. A trigger, so that no action can forget it: the actions of 12.3 to
-- 12.8 only change the status, the group, the priority or the due date, as before.
-- A target that is null on an open ticket starts now, with today's hours. So changed hours are for clocks that start
-- later, and an action restarts a clock by setting its target to null.
create function private.ticket_clocks()
returns trigger language plpgsql set search_path = '' as $$
declare
  v_open  constant text[] := '{new,assigned,in_progress,on_hold}';
  v_at    timestamptz;  -- the moment the fix clock stands at: now, or since when it is on hold
  h       record;
begin
  -- On hold stops the fix clock (T2), however the hold ends: resumed, given to someone else, moved or finished.
  if old.status = 'on_hold' and new.status <> 'on_hold' then
    new.fix_by := new.fix_by + (now() - old.held_at);
  end if;

  if new.status = 'cancelled' then
    return new;
  elsif new.status = 'done' then
    if old.status is distinct from 'done' then
      new.responded_at := coalesce(new.responded_at, now());
      if new.respond_by < new.responded_at then new.respond_missed_at := coalesce(new.respond_missed_at, now()); end if;
      if new.fix_by < now() then new.fix_missed_at := coalesce(new.fix_missed_at, now()); end if;
    end if;
    return new;
  end if;

  if old.status = 'cancelled' then
    new.respond_by := null;  -- reopened: both clocks start again
    new.fix_by     := null;
  elsif old.status = 'done' then
    -- Undone: the fix clock goes on from where it stopped. A planned ticket keeps its service's due date.
    if new.ticket_type <> 'planned' then
      new.fix_by := new.fix_by + (now() - old.finished_at);
    end if;
    if new.status = 'new' then new.respond_by := null; end if;
  elsif new.assignment_group_id is distinct from old.assignment_group_id and tg_op = 'UPDATE' then
    new.respond_by := null;  -- moved
  end if;

  select case new.ticket_type when 'breakdown' then coalesce(s.respond_breakdown_hours, 4)
                              when 'planned'   then coalesce(s.respond_planned_hours, 24)
                              else coalesce(s.respond_request_hours, 24) end as respond,
         case when new.ticket_type = 'planned' then null
              when new.priority = 'high'       then coalesce(s.fix_high_hours, 24)
              when new.priority = 'medium'     then coalesce(s.fix_medium_hours, 72)
              else coalesce(s.fix_low_hours, 168) end as fix,
         -- T1: the last second of the due date where the company is.
         ((new.obligation_due_date + 1)::timestamp - interval '1 second') at time zone tn.time_zone as due_end,
         ((old.obligation_due_date + 1)::timestamp - interval '1 second') at time zone tn.time_zone as old_due_end
  into h
  from public.tenant tn left join public.ticket_setting s on s.tenant_id = tn.id
  where tn.id = new.tenant_id;

  if new.status = 'new' then
    if new.respond_by is null then
      new.respond_by := now() + make_interval(hours => h.respond);
      new.responded_at := null;
      new.respond_missed_at := null;
    elsif old.status <> 'new' then
      -- Refused, and no backup took it. The target stays. If it has passed, the lead hears of the refusal and not
      -- a second time from the job.
      new.responded_at := null;
      if new.respond_by <= now() then new.respond_missed_at := coalesce(new.respond_missed_at, now()); end if;
    end if;
  elsif new.respond_by is not null and new.responded_at is null then
    new.responded_at := now();
    if new.respond_by < now() then new.respond_missed_at := coalesce(new.respond_missed_at, now()); end if;
  end if;

  v_at := coalesce(new.held_at, now());
  if new.fix_by is null then
    new.fix_hours := h.fix;
    new.fix_by    := case when new.ticket_type = 'planned' then h.due_end else v_at + make_interval(hours => h.fix) end;
    -- Already past when it starts (a planned ticket for an overdue service): late at once, without an alert.
    new.fix_missed_at := case when new.fix_by <= v_at then now() end;
  elsif tg_op = 'UPDATE' then
    if new.ticket_type = 'planned' then
      new.fix_by := new.fix_by + (h.due_end - h.old_due_end);
    elsif new.priority <> old.priority then
      new.fix_by    := new.fix_by + make_interval(hours => h.fix - coalesce(new.fix_hours, h.fix));
      new.fix_hours := h.fix;
    end if;
    -- A later target that is not missed yet can be missed again, with a new alert.
    if new.fix_by is distinct from old.fix_by and new.fix_by > v_at then new.fix_missed_at := null; end if;
  end if;
  return new;
end;
$$;
revoke all on function private.ticket_clocks() from public, anon, authenticated;
create trigger ticket_clocks before insert or update on public.ticket
  for each row execute function private.ticket_clocks();

-- Go-live: the clocks of the tickets that are open now start now, so nothing is handed over or alerted at once.
-- A planned ticket whose due date has passed shows as late, without an alert. Somebody who has a ticket has responded.
update public.ticket set respond_by = null where status in ('new', 'assigned', 'in_progress', 'on_hold');

-- ---------------------------------------------------------------- The backup (§3.1).
-- Who the system may hand this ticket to, or null: the group's backup, if not used on it yet and able to work on it.
create function private.ticket_backup(t public.ticket, p_not uuid default null)
returns uuid language sql stable security definer set search_path = '' as $$
  select m.user_id from public.assignment_group_member m
  where t.backup_at is null and m.tenant_id = t.tenant_id and m.assignment_group_id = t.assignment_group_id
    and m.role = 'backup' and m.deleted_at is null and m.user_id is distinct from p_not
    and private.user_can(t.tenant_id, m.user_id, 'ticket', 'work', t.asset_id);
$$;
revoke all on function private.ticket_backup(public.ticket, uuid) from public, anon, authenticated;

-- As 12.3, with the backup from ticket_backup. New: a backup who refuses counts as used, also when a person gave them
-- the ticket. Otherwise the timer would hand it back to them.
create or replace function public.refuse_ticket(p_ticket_id uuid, p_reason text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  t        public.ticket := private.lock_ticket(p_ticket_id, '{assignee}', '{assigned}');
  v_backup uuid := private.ticket_backup(t, auth.uid());
  v_used   boolean := v_backup is not null or exists (
    select 1 from public.assignment_group_member m
    where m.tenant_id = t.tenant_id and m.assignment_group_id = t.assignment_group_id and m.role = 'backup'
      and m.deleted_at is null and m.user_id = auth.uid());
begin
  update public.ticket set status = case when v_backup is null then 'new' else 'assigned' end,
                           assignee_user_id = v_backup,
                           backup_at = case when v_used then coalesce(backup_at, now()) else backup_at end,
                           updated_by = auth.uid()
  where tenant_id = t.tenant_id and id = t.id returning * into t;
  perform private.log_ticket_event(t, 'refused', p_reason, jsonb_build_object('from', auth.uid()));
  if v_backup is not null then
    perform private.log_ticket_event(t, 'backup', p_data => jsonb_build_object('to', v_backup), p_actor => null);
  end if;
end;
$$;

-- ---------------------------------------------------------------- The job.
-- New lines on the timeline, all by the system: respond_missed (nobody has it in time and no backup can take it),
-- fix_missed, and unassigned (the person who had it has left).
alter table public.ticket_event drop constraint ticket_event_kind_check;
alter table public.ticket_event add constraint ticket_event_kind_check
  check (kind in ('opened', 'assigned', 'moved', 'started', 'held', 'resumed', 'refused', 'backup', 'edited', 'cancelled',
                  'reopened', 'commented', 'done', 'undone', 'respond_missed', 'fix_missed', 'unassigned'));

-- The steps below work like the two of 12.8: skip locked, one bad row is rolled back alone and logged, and they stop
-- after p_batch changes or at p_until. They lock the ticket only, so the lock order (service, then ticket) holds.

-- L4. Tickets of someone who is no longer an active member go back to new in the same group. The respond clock starts
-- again, so the backup gets their turn.
create function private.return_left_tickets(p_tenant_id uuid, p_batch integer, p_until timestamptz)
returns integer language plpgsql volatile security definer set search_path = '' as $$
declare
  v_n    integer := 0;
  v_from uuid;
  r      record;
  t      public.ticket;
begin
  for r in
    select k.id from public.ticket k
    where k.tenant_id = p_tenant_id and k.deleted_at is null and k.status in ('assigned', 'in_progress', 'on_hold')
      and not exists (select 1 from public.tenant_membership m where m.tenant_id = k.tenant_id and m.user_id = k.assignee_user_id
                        and m.status = 'active' and m.deleted_at is null)
    limit p_batch
  loop
    exit when clock_timestamp() > p_until;
    begin
      select k.* into t from public.ticket k
      where k.tenant_id = p_tenant_id and k.id = r.id and k.status in ('assigned', 'in_progress', 'on_hold')
        and not exists (select 1 from public.tenant_membership m where m.tenant_id = k.tenant_id and m.user_id = k.assignee_user_id
                          and m.status = 'active' and m.deleted_at is null)
      for update skip locked;
      continue when not found;
      v_from := t.assignee_user_id;
      update public.ticket set status = 'new', assignee_user_id = null, started_at = null, held_at = null, respond_by = null,
                               updated_by = null
      where tenant_id = t.tenant_id and id = t.id returning * into t;
      perform private.log_ticket_event(t, 'unassigned', p_actor => null, p_data => jsonb_build_object('from', v_from));
      v_n := v_n + 1;
    exception when others then
      raise warning 'assetly_ticket left, ticket %: % (%)', r.id, sqlerrm, sqlstate;
    end;
  end loop;
  return v_n;
end;
$$;

-- §6 step 3. Nobody has it in time: to the backup once, else it stays new. The lead is told either way.
create function private.hand_over_late_tickets(p_tenant_id uuid, p_now timestamptz, p_batch integer, p_until timestamptz)
returns integer language plpgsql volatile security definer set search_path = '' as $$
declare
  v_n      integer := 0;
  v_backup uuid;
  r        record;
  t        public.ticket;
begin
  for r in
    select k.id from public.ticket k
    where k.tenant_id = p_tenant_id and k.status = 'new' and k.respond_missed_at is null and k.deleted_at is null
      and k.respond_by <= p_now
    order by k.respond_by limit p_batch
  loop
    exit when clock_timestamp() > p_until;
    begin
      select k.* into t from public.ticket k
      where k.tenant_id = p_tenant_id and k.id = r.id and k.status = 'new' and k.respond_missed_at is null and k.respond_by <= p_now
      for update skip locked;
      continue when not found;
      v_backup := private.ticket_backup(t);
      update public.ticket set status = case when v_backup is null then 'new' else 'assigned' end, assignee_user_id = v_backup,
                               backup_at = case when v_backup is null then backup_at else now() end,
                               respond_missed_at = now(), updated_by = null
      where tenant_id = t.tenant_id and id = t.id returning * into t;
      if v_backup is null then
        perform private.log_ticket_event(t, 'respond_missed', p_actor => null);
      else
        perform private.log_ticket_event(t, 'backup', p_actor => null, p_data => jsonb_build_object('to', v_backup, 'reason', 'late'));
      end if;
      v_n := v_n + 1;
    exception when others then
      raise warning 'assetly_ticket respond, ticket %: % (%)', r.id, sqlerrm, sqlstate;
    end;
  end loop;
  return v_n;
end;
$$;

-- §6 step 4. Not while on hold.
create function private.mark_late_tickets(p_tenant_id uuid, p_now timestamptz, p_batch integer, p_until timestamptz)
returns integer language plpgsql volatile security definer set search_path = '' as $$
declare
  v_n integer := 0;
  r   record;
  t   public.ticket;
begin
  for r in
    select k.id from public.ticket k
    where k.tenant_id = p_tenant_id and k.status in ('new', 'assigned', 'in_progress') and k.fix_missed_at is null
      and k.deleted_at is null and k.fix_by <= p_now
    order by k.fix_by limit p_batch
  loop
    exit when clock_timestamp() > p_until;
    begin
      select k.* into t from public.ticket k
      where k.tenant_id = p_tenant_id and k.id = r.id and k.status in ('new', 'assigned', 'in_progress')
        and k.fix_missed_at is null and k.fix_by <= p_now
      for update skip locked;
      continue when not found;
      update public.ticket set fix_missed_at = now(), updated_by = null
      where tenant_id = t.tenant_id and id = t.id returning * into t;
      perform private.log_ticket_event(t, 'fix_missed', p_actor => null);
      v_n := v_n + 1;
    exception when others then
      raise warning 'assetly_ticket fix, ticket %: % (%)', r.id, sqlerrm, sqlstate;
    end;
  end loop;
  return v_n;
end;
$$;

-- As 12.8, plus the three steps above. They come after the tidying, so a service that is paused or has moved makes no
-- false alert, and before the opening, so a backlog of new tickets cannot use up their time.
create or replace function private.run_ticket_job(p_now timestamptz default now(), p_batch integer default 500,
                                                  p_budget interval default '4 seconds')
returns integer language plpgsql volatile security definer set search_path = '' as $$
declare
  v_until timestamptz := clock_timestamp() + p_budget;
  v_total integer := 0;
  tn      record;
begin
  for tn in
    select t.id, t.time_zone, s.auto_create_from from public.tenant t
    left join public.ticket_setting s on s.tenant_id = t.id
    where t.status = 'active' and t.deleted_at is null order by random()
  loop
    exit when clock_timestamp() > v_until;
    begin
      v_total := v_total + private.tidy_planned_tickets(tn.id, p_batch, v_until);
    exception when others then
      raise warning 'assetly_ticket tidy, tenant %: % (%)', tn.id, sqlerrm, sqlstate;
    end;
    begin
      v_total := v_total + private.return_left_tickets(tn.id, p_batch, v_until);
    exception when others then
      raise warning 'assetly_ticket left, tenant %: % (%)', tn.id, sqlerrm, sqlstate;
    end;
    begin
      v_total := v_total + private.hand_over_late_tickets(tn.id, p_now, p_batch, v_until);
    exception when others then
      raise warning 'assetly_ticket respond, tenant %: % (%)', tn.id, sqlerrm, sqlstate;
    end;
    begin
      v_total := v_total + private.mark_late_tickets(tn.id, p_now, p_batch, v_until);
    exception when others then
      raise warning 'assetly_ticket fix, tenant %: % (%)', tn.id, sqlerrm, sqlstate;
    end;
    begin
      if tn.auto_create_from is not null then
        v_total := v_total + private.open_due_tickets(tn.id, tn.auto_create_from, (p_now at time zone tn.time_zone)::date,
                                                      p_batch, v_until);
      end if;
    exception when others then
      raise warning 'assetly_ticket open, tenant %: % (%)', tn.id, sqlerrm, sqlstate;
    end;
  end loop;
  return v_total;
end;
$$;
revoke all on function private.return_left_tickets(uuid, integer, timestamptz),
  private.hand_over_late_tickets(uuid, timestamptz, integer, timestamptz),
  private.mark_late_tickets(uuid, timestamptz, integer, timestamptz) from public, anon, authenticated;

-- ---------------------------------------------------------------- Who is told.
-- As 12.9, plus: fix_missed to the lead and the assignee (T3), respond_missed and unassigned to the lead. No lead: the
-- managers, as for the others.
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
  if v_kind in ('assigned', 'backup') then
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

-- As 12.9, plus the three new events, each with an email.
create or replace function private.fan_out_events(p_batch integer default 500)
returns integer language plpgsql volatile security definer set search_path = '' as $$
declare
  -- Alert and email.
  v_emailed text[] := array['ticket.opened', 'ticket.reopened', 'ticket.moved', 'ticket.assigned', 'ticket.refused',
                            'ticket.backup', 'ticket.undone', 'ticket.respond_missed', 'ticket.fix_missed', 'ticket.unassigned'];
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

-- ---------------------------------------------------------------- What the screens read.
-- As 12.4, with the targets at the end. A new column needs a drop, so the grants come again.
drop function public.list_tickets(text, text, text, text, text, uuid, text, bigint, integer);
drop function public.ticket_detail(uuid);
create function public.list_tickets(
  p_view text, p_term text default null, p_type text default null, p_priority text default null,
  p_status text default null, p_group_id uuid default null,
  p_after_priority text default null, p_after_no bigint default null, p_limit integer default 50)
returns table (id uuid, ticket_no bigint, ticket_type text, title text, priority text, status text, asset_id uuid,
               asset_name text, tag text, group_name text, assignee_user_id uuid, assignee_name text,
               respond_by timestamptz, fix_by timestamptz, held_at timestamptz)
language plpgsql stable set search_path = '' as $$
declare
  v_closed boolean := coalesce(p_status in ('done', 'cancelled'), false);
  v_rank   text := '(case %s when ''high'' then 1 when ''medium'' then 2 else 3 end)';
  v_order  text := case when v_closed then 't.ticket_no desc' else format(v_rank, 't.priority') || ', t.ticket_no' end;
begin
  if p_limit is null or p_limit not between 1 and 100 then
    raise exception 'limit must be 1 to 100' using errcode = '22023';
  end if;
  return query execute
    'select t.id, t.ticket_no, t.ticket_type, t.title, t.priority, t.status, t.asset_id, v.name, v.tag, g.name,'
    || ' t.assignee_user_id, private.member_name(t.assignee_user_id), t.respond_by, t.fix_by, t.held_at'
    || ' from (select * from public.ticket t where '
    || private.ticket_where(p_view, p_term, p_type, p_priority, p_status, p_group_id)
    || case when p_after_no is null then ''
            when v_closed then format(' and t.ticket_no < %s', p_after_no)
            else format(' and (%s, t.ticket_no) > (%s, %s)', format(v_rank, 't.priority'),
                        format(v_rank, quote_nullable(p_after_priority)), p_after_no) end
    || format(' order by %s limit %s) t', v_order, p_limit)
    || ' left join public.asset_view v on v.tenant_id = t.tenant_id and v.id = t.asset_id'
    || ' left join public.assignment_group g on g.tenant_id = t.tenant_id and g.id = t.assignment_group_id'
    || ' order by ' || v_order;
end;
$$;

create function public.ticket_detail(p_ticket_id uuid)
returns table (id uuid, ticket_no bigint, ticket_type text, title text, details text, priority text, status text,
               created_at timestamptz, asset_id uuid, asset_name text, tag text, location_id uuid,
               assignment_group_id uuid, group_name text, lead_name text, backup_name text,
               assignee_user_id uuid, assignee_name text, assignee_role text,
               reported_by_user_id uuid, reported_by_name text,
               obligation_name text, obligation_due_date date, actions text[],
               respond_by timestamptz, responded_at timestamptz, fix_by timestamptz, held_at timestamptz,
               finished_at timestamptz)
language sql stable set search_path = '' as $$
  select t.id, t.ticket_no, t.ticket_type, t.title, t.details, t.priority, t.status,
         t.created_at, t.asset_id, v.name, v.tag, v.location_id,
         t.assignment_group_id, g.name, m.lead_name, m.backup_name,
         t.assignee_user_id, private.member_name(t.assignee_user_id), m.assignee_role,
         t.reported_by_user_id, private.member_name(t.reported_by_user_id),
         o.name, t.obligation_due_date, private.ticket_actions(t),
         t.respond_by, t.responded_at, t.fix_by, t.held_at, t.finished_at
  from public.ticket t
  left join public.asset_view v on v.tenant_id = t.tenant_id and v.id = t.asset_id
  left join public.assignment_group g on g.tenant_id = t.tenant_id and g.id = t.assignment_group_id
  left join public.obligation o on o.tenant_id = t.tenant_id and o.id = t.obligation_id
  left join lateral (
    select max(private.member_name(p.user_id)) filter (where p.role = 'lead') as lead_name,
           max(private.member_name(p.user_id)) filter (where p.role = 'backup') as backup_name,
           max(p.role) filter (where p.user_id = t.assignee_user_id) as assignee_role
    from public.assignment_group_member p
    where p.tenant_id = t.tenant_id and p.assignment_group_id = t.assignment_group_id and p.deleted_at is null) m on true
  where t.id = p_ticket_id and t.deleted_at is null;
$$;

revoke all on function public.list_tickets(text, text, text, text, text, uuid, text, bigint, integer), public.ticket_detail(uuid) from public, anon;
grant execute on function public.list_tickets(text, text, text, text, text, uuid, text, bigint, integer), public.ticket_detail(uuid) to authenticated;
