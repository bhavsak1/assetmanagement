-- Story 12.8: automatic tickets for due services, the switch, and "Open ticket" (docs/data-model-goal12.md §6).
-- OWNER REVIEW (CLAUDE.md §9): the job, and every function here that is security definer. Nothing opens by itself
-- until an admin turns the switch on.
-- Lock order in every path: the service (obligation), then its ticket. As 12.6.

-- ---------------------------------------------------------------- The switch.
-- Null: off. Otherwise the tenant's own day it was switched on: a service due before that day gets no ticket.
alter table public.ticket_setting add column auto_create_from date null;
grant insert (auto_create_from) on public.ticket_setting to authenticated;
grant update (auto_create_from) on public.ticket_setting to authenticated;

-- Invoker: the 12.7 policies decide (ticket_config.manage). On while it is on keeps its day; off and on again
-- starts from today, so what fell overdue in between gets no ticket.
create function public.set_auto_tickets(p_on boolean)
returns date language plpgsql security invoker set search_path = '' as $$
declare
  v_from date;
begin
  if not (private.has_permission('ticket_config', 'manage') and private.tenant_can_write()) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  insert into public.ticket_setting as s (tenant_id, auto_create_from)
  values (private.current_tenant_id(), case when p_on then private.tenant_today() end)
  on conflict (tenant_id) do update
    set auto_create_from = case when p_on then coalesce(s.auto_create_from, excluded.auto_create_from) end
  returning s.auto_create_from into v_from;
  return v_from;
end;
$$;

-- ---------------------------------------------------------------- What the job and the button share.
-- The 5.1 paused rule, read from the rows and not from the stored state (as complete_obligation).
create function private.obligation_paused(o public.obligation)
returns boolean language sql stable set search_path = '' as $$
  select not o.is_active or not exists (
    select 1 from public.asset a where a.tenant_id = o.tenant_id and a.id = o.asset_id
      and a.deleted_at is null and a.status not in ('inactive', 'disposed'));
$$;

-- The ticket for this service's due date: a new one, or the one that date already has. The caller has locked the
-- service and checked that it is live and has no open ticket. A cancelled ticket is opened again if the system
-- cancelled it, or if the caller may reopen it (§3). Any other closed ticket comes back as it is.
-- auth.uid() is null in the job: then the system opened it.
create function private.put_planned_ticket(o public.obligation)
returns public.ticket language plpgsql volatile security definer set search_path = '' as $$
declare
  t    public.ticket;
  m    record;
  v_no bigint;
begin
  select k.* into t from public.ticket k
  where k.tenant_id = o.tenant_id and k.obligation_id = o.id and k.obligation_due_date = o.next_due_date and k.deleted_at is null
  for update;
  if found then
    if t.status = 'cancelled' and (t.cancelled_by_user_id is null or 'assign' = any (private.ticket_roles(t))) then
      -- As reopen_ticket: back to new in the group it had.
      update public.ticket set status = 'new', assignee_user_id = null, started_at = null, cancelled_by_user_id = null,
                               backup_at = null, updated_by = auth.uid()
      where tenant_id = t.tenant_id and id = t.id returning * into t;
      perform private.log_ticket_event(t, 'reopened');
    end if;
    return t;
  end if;

  select * into m from private.match_ticket_rule(o.tenant_id, 'planned', o.asset_id, o.obligation_type);
  -- As raise_ticket: the counter row is locked until commit.
  insert into private.ticket_counter as c (tenant_id, last_no) values (o.tenant_id, 1)
  on conflict (tenant_id) do update set last_no = c.last_no + 1
  returning c.last_no into v_no;
  insert into public.ticket (tenant_id, ticket_no, ticket_type, asset_id, title, priority, assignment_group_id,
                             obligation_id, obligation_due_date, reported_by_user_id, created_by, updated_by)
  select o.tenant_id, v_no, 'planned', o.asset_id, o.name,
         case a.criticality when 'A' then 'high' when 'C' then 'low' else 'medium' end,  -- T6
         m.assignment_group_id, o.id, o.next_due_date, auth.uid(), auth.uid(), auth.uid()
  from public.asset a where a.tenant_id = o.tenant_id and a.id = o.asset_id
  returning * into t;
  perform private.log_ticket_event(t, 'opened', p_data => jsonb_build_object('to', m.assignment_group_id, 'rule_id', m.rule_id));
  return t;
end;
$$;

-- "Open ticket" on Maintenance: any live service, also overdue or far ahead, with the switch on or off. Needs
-- ticket.create like any new ticket, and sight of the service. If the job or someone else was first, the caller
-- gets that ticket, with already_open. p_expected_due is the due date the caller saw, as in complete_obligation.
create function public.open_planned_ticket(p_obligation_id uuid, p_expected_due date default null)
returns table (ticket_id uuid, ticket_no bigint, status text, already_open boolean)
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_tenant uuid := private.current_tenant_id();
  o        public.obligation;
  t        public.ticket;
begin
  if v_tenant is null or not private.tenant_can_write() or not private.has_permission('ticket', 'view')
     or not private.has_permission('ticket', 'create') or not private.has_permission('obligation', 'view') then
    raise exception 'not allowed to open a ticket for a service' using errcode = '42501';
  end if;
  select ob.* into o from public.obligation ob
  where ob.tenant_id = v_tenant and ob.id = p_obligation_id and ob.deleted_at is null
  for update;
  if not found or not private.asset_in_scope('obligation', 'view', o.asset_id)
     or not private.asset_in_scope('ticket', 'view', o.asset_id) or not private.asset_in_scope('ticket', 'create', o.asset_id) then
    raise exception 'obligation not found' using errcode = 'P0002';
  end if;
  if p_expected_due <> o.next_due_date then
    raise exception 'the due date has moved' using errcode = '22023';
  end if;
  if private.obligation_paused(o) then
    raise exception 'a paused obligation takes no ticket' using errcode = '22023';
  end if;

  select k.* into t from public.ticket k
  where k.tenant_id = v_tenant and k.obligation_id = o.id and k.deleted_at is null
    and k.status in ('new', 'assigned', 'in_progress', 'on_hold');
  if found then
    return query select t.id, t.ticket_no, t.status, true;
    return;
  end if;
  t := private.put_planned_ticket(o);
  if t.status in ('done', 'cancelled') then
    raise exception 'the ticket for this due date is %', t.status using errcode = '23505', detail = t.ticket_no::text;
  end if;
  return query select t.id, t.ticket_no, t.status, false;
end;
$$;

-- ---------------------------------------------------------------- The job.
-- It never waits for a service or an open ticket that someone is working with: skip locked, and the next run has it.
-- One bad row is rolled back alone and logged, and the rest go on. Both steps stop after p_batch changes or at
-- p_until. They return how many tickets they changed.

-- §6 step 1. An open planned ticket of a paused or removed service is cancelled by the system. One whose service has
-- a new due date follows it, unless another ticket already has that date (ticket_obligation_due_uq).
create function private.tidy_planned_tickets(p_tenant_id uuid, p_batch integer, p_until timestamptz)
returns integer language plpgsql volatile security definer set search_path = '' as $$
declare
  v_n integer := 0;
  r   record;
  o   public.obligation;
  t   public.ticket;
  v_old date;
begin
  for r in
    select k.id, k.obligation_id from public.ticket k
    join public.obligation s on s.tenant_id = k.tenant_id and s.id = k.obligation_id
    where k.tenant_id = p_tenant_id and k.deleted_at is null and k.status in ('new', 'assigned', 'in_progress', 'on_hold')
      and (s.deleted_at is not null or s.due_state = 'paused'
           or (s.next_due_date <> k.obligation_due_date and not exists (
                 select 1 from public.ticket x
                 where x.tenant_id = k.tenant_id and x.obligation_id = k.obligation_id
                   and x.obligation_due_date = s.next_due_date and x.deleted_at is null)))
  loop
    exit when v_n >= p_batch or clock_timestamp() > p_until;
    begin
      select s.* into o from public.obligation s
      where s.tenant_id = p_tenant_id and s.id = r.obligation_id for update skip locked;
      continue when not found;
      select k.* into t from public.ticket k
      where k.tenant_id = p_tenant_id and k.id = r.id and k.status in ('new', 'assigned', 'in_progress', 'on_hold')
      for update skip locked;
      continue when not found;

      if o.deleted_at is not null or private.obligation_paused(o) then
        update public.ticket set status = 'cancelled', cancelled_by_user_id = null, held_at = null, updated_by = null
        where tenant_id = t.tenant_id and id = t.id returning * into t;
        perform private.log_ticket_event(t, 'cancelled', p_actor => null,
          p_data => jsonb_build_object('reason', case when o.deleted_at is not null then 'removed' else 'paused' end));
      else
        v_old := t.obligation_due_date;
        update public.ticket k set obligation_due_date = o.next_due_date, updated_by = null
        where k.tenant_id = t.tenant_id and k.id = t.id and k.obligation_due_date <> o.next_due_date
          and not exists (select 1 from public.ticket x
                          where x.tenant_id = k.tenant_id and x.obligation_id = k.obligation_id
                            and x.obligation_due_date = o.next_due_date and x.deleted_at is null)
        returning * into t;
        continue when not found;
        perform private.log_ticket_event(t, 'edited', p_actor => null,
          p_data => jsonb_build_object('from_due', v_old, 'to_due', t.obligation_due_date));
      end if;
      v_n := v_n + 1;
    exception when others then
      raise warning 'assetly_ticket tidy, ticket %: % (%)', r.id, sqlerrm, sqlstate;
    end;
  end loop;
  return v_n;
end;
$$;

-- §6 step 2, for a tenant with the switch on: live services due from p_from until today plus the lead days of the
-- rule that fits. L2: the lead is never more than half the interval before the due date (weekly: 3 days).
-- No ticket if the service has an open one, or if this date's ticket is done or a person cancelled it.
create function private.open_due_tickets(p_tenant_id uuid, p_from date, p_today date, p_batch integer, p_until timestamptz)
returns integer language plpgsql volatile security definer set search_path = '' as $$
declare
  v_n    integer := 0;
  v_lead integer;
  r      record;
  o      public.obligation;
begin
  -- The longest lead in use, so that services further ahead are not even looked at.
  select greatest(coalesce(max(u.lead_days), 0),
                  coalesce((select d.default_lead_days from public.ticket_setting d where d.tenant_id = p_tenant_id), 7))
  into v_lead
  from public.ticket_rule u where u.tenant_id = p_tenant_id and u.is_active and u.deleted_at is null;

  for r in
    with c as materialized (
      -- like_asset_id: one asset for all that the rules cannot tell apart. match_ticket_rule reads only these three of
      -- an asset, so it runs once per kind and not once per service. A new rule condition on assets belongs here too.
      select s.id, s.obligation_type, s.next_due_date, h.days as half,
             first_value(s.asset_id) over (partition by a.category_id, a.location_id, a.criticality) as like_asset_id
      from public.obligation s
      join public.asset a on a.tenant_id = s.tenant_id and a.id = s.asset_id
      cross join lateral (select (s.next_due_date
        - (s.next_due_date - private.obligation_step(s.interval_count, s.interval_unit))::date) / 2 as days) h
      where s.tenant_id = p_tenant_id and s.deleted_at is null and s.due_state in ('scheduled', 'due_soon', 'overdue')
        and s.next_due_date between p_from and p_today + v_lead and s.next_due_date - h.days <= p_today
        -- offset 0 keeps this an index lookup per service. As a join it read every ticket for every service when
        -- the table statistics were old.
        and not exists (select 1 from public.ticket k
                        where k.tenant_id = s.tenant_id and k.obligation_id = s.id and k.deleted_at is null
                          and (k.status in ('new', 'assigned', 'in_progress', 'on_hold')
                               or (k.obligation_due_date = s.next_due_date
                                   and (k.status = 'done' or k.cancelled_by_user_id is not null)))
                        offset 0)
    ), m as materialized (
      select d.like_asset_id, d.obligation_type, x.lead_days
      from (select distinct c.like_asset_id, c.obligation_type from c) d
      cross join lateral private.match_ticket_rule(p_tenant_id, 'planned', d.like_asset_id, d.obligation_type) x
    )
    select c.id, c.next_due_date from c join m on m.like_asset_id = c.like_asset_id and m.obligation_type = c.obligation_type
    where c.next_due_date - least(m.lead_days, c.half) <= p_today
    order by c.next_due_date, c.id
  loop
    exit when v_n >= p_batch or clock_timestamp() > p_until;
    begin
      select s.* into o from public.obligation s
      where s.tenant_id = p_tenant_id and s.id = r.id and s.next_due_date = r.next_due_date and s.deleted_at is null
      for update skip locked;
      continue when not found;
      -- Again under the lock: the list is as old as the start of this loop. A due date that moved waits for the next run.
      continue when private.obligation_paused(o) or exists (
        select 1 from public.ticket k
        where k.tenant_id = o.tenant_id and k.obligation_id = o.id and k.deleted_at is null
          and (k.status in ('new', 'assigned', 'in_progress', 'on_hold')
               or (k.obligation_due_date = o.next_due_date and (k.status = 'done' or k.cancelled_by_user_id is not null))));
      perform private.put_planned_ticket(o);
      v_n := v_n + 1;
    exception when others then
      raise warning 'assetly_ticket open, service %: % (%)', r.id, sqlerrm, sqlstate;
    end;
  end loop;
  return v_n;
end;
$$;

-- Every 5 minutes, active tenants only. A run is one transaction and holds the tenant's ticket counter until it ends,
-- so someone raising a ticket meanwhile waits: the budget stays well under the 8 second limit of a web request.
-- What does not fit is done by the next run. Random order, so a tenant with a backlog cannot keep the others waiting.
-- 12.10 adds the late steps. BL-1 must cover this job.
create function private.run_ticket_job(p_now timestamptz default now(), p_batch integer default 500,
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

revoke all on function private.obligation_paused(public.obligation), private.put_planned_ticket(public.obligation),
  private.tidy_planned_tickets(uuid, integer, timestamptz),
  private.open_due_tickets(uuid, date, date, integer, timestamptz),
  private.run_ticket_job(timestamptz, integer, interval) from public, anon, authenticated;
revoke all on function public.set_auto_tickets(boolean), public.open_planned_ticket(uuid, date) from public, anon;
grant execute on function public.set_auto_tickets(boolean), public.open_planned_ticket(uuid, date) to authenticated;

select cron.schedule('assetly_ticket', '*/5 * * * *', 'select private.run_ticket_job()');
