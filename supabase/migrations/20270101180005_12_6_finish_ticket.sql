-- Story 12.6: finish a ticket, and undo (docs/data-model-goal12.md §5).
-- OWNER REVIEW (CLAUDE.md §9): every function here that changes data is security definer.
-- Lock order in every path: the obligation, then its ticket. So finish, Record completion and undo of one
-- service queue, and cannot block each other for ever.

-- 5.2 S3: not in the future, at most 366 days back (catches a wrong year). Moved out of complete_obligation.
create function private.check_done_on(p_done_on date)
returns void language plpgsql stable set search_path = '' as $$
declare
  v_today date := private.tenant_today();
begin
  if p_done_on is null then
    raise exception 'done_on is required' using errcode = '23502';
  end if;
  if p_done_on > v_today or p_done_on < v_today - 366 then
    raise exception 'done_on must be within the last 366 days and not in the future' using errcode = '22023';
  end if;
end;
$$;

-- The four columns next_due_date is worked out from, to see whether the rule was edited between two moments.
create function private.obligation_rule(o public.obligation)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_array(o.anchor, o.interval_count, o.interval_unit, o.first_due_date);
$$;

-- As 6.1, plus: p_expected_due, closing the service's open ticket, and what undo needs (prev_next_due_date, prev_rule).
-- p_expected_due is the due date the caller saw. If it has moved, somebody else recorded this service first. Null
-- skips the check: a page loaded before 12.6 does not send it.
drop function public.complete_obligation(uuid, date, text, numeric, text, text, uuid, uuid, date);
create function public.complete_obligation(
  p_obligation_id      uuid,
  p_done_on            date,
  p_notes              text default null,
  p_cost               numeric default null,
  p_currency           text default null,
  p_outcome            text default null,
  p_vendor_id          uuid default null,
  p_done_by            uuid default null,
  p_certificate_expiry date default null,
  p_expected_due       date default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_tenant_id uuid := private.current_tenant_id();
  o           public.obligation;
  t           public.ticket;
  v_paused    boolean;
  v_advance   boolean;
  v_next      date;
  v_id        uuid;
begin
  -- S5: the action's own domain.
  if v_tenant_id is null or not private.has_permission('obligation', 'complete') or not private.tenant_can_write() then
    raise exception 'not allowed to complete obligation' using errcode = '42501';
  end if;

  -- Locked: two completions of one obligation queue, and the second sees the first's dates.
  select ob.* into o from public.obligation ob
  where ob.tenant_id = v_tenant_id and ob.id = p_obligation_id and ob.deleted_at is null
  for update;
  if not found or not private.asset_in_scope('obligation', 'complete', o.asset_id) then
    raise exception 'obligation not found' using errcode = 'P0002';
  end if;
  if p_expected_due <> o.next_due_date then
    raise exception 'already completed: the due date has moved' using errcode = '22023';
  end if;
  -- The §5 paused rule, read from the rows, not from the stored state.
  select not o.is_active or a.deleted_at is not null or a.status in ('inactive', 'disposed') into v_paused
  from public.asset a where a.tenant_id = v_tenant_id and a.id = o.asset_id;
  if v_paused then
    raise exception 'a paused obligation cannot be completed' using errcode = '22023';
  end if;
  perform private.check_done_on(p_done_on);

  -- S2: the latest date wins; a record dated before the last completion is history only.
  v_advance := o.last_done_date is null or p_done_on >= o.last_done_date;
  v_next    := case when v_advance then private.obligation_next_due(o.anchor, o.interval_count, o.interval_unit,
                                          o.first_due_date, o.last_done_date, o.next_due_date, p_done_on)
                    else o.next_due_date end;

  -- A completion that moves the due date does the work of the open ticket. One that does not leaves it open.
  if v_next <> o.next_due_date then
    select tk.* into t from public.ticket tk
    where tk.tenant_id = v_tenant_id and tk.obligation_id = o.id and tk.deleted_at is null
      and tk.status in ('new', 'assigned', 'in_progress', 'on_hold')
    for update;
  end if;

  -- The insert trigger checks the vendor, the person and the cost permission (no silent drop of a cost).
  insert into public.service_record (tenant_id, obligation_id, asset_id, done_on, done_by_user_id, vendor_id, outcome,
                                     certificate_expiry, notes, cost_amount, cost_currency, advanced, prev_last_done_date,
                                     prev_next_due_date, prev_rule, ticket_id, created_at)
  values (v_tenant_id, o.id, o.asset_id, p_done_on,
          -- S1: me by default; a contractor job may name only the vendor.
          case when p_vendor_id is null then coalesce(p_done_by, auth.uid()) else p_done_by end,
          p_vendor_id, p_outcome, p_certificate_expiry, p_notes, p_cost,
          case when p_cost is not null then coalesce(upper(nullif(btrim(p_currency), '')),
                                                     (select tn.currency_code from public.tenant tn where tn.id = v_tenant_id)) end,
          v_advance, o.last_done_date, o.next_due_date, private.obligation_rule(o), t.id,
          -- Not now(): undo reads the order of the records, and a call that waited for the lock began earlier.
          clock_timestamp())
  returning id into v_id;

  if v_advance then
    update public.obligation
    set last_done_date = p_done_on, next_due_date = v_next, updated_by = auth.uid()
    where tenant_id = v_tenant_id and id = o.id;
  end if;

  if t.id is not null then
    update public.ticket set status = 'done', finished_at = now(), held_at = null, updated_by = auth.uid()
    where tenant_id = t.tenant_id and id = t.id returning * into t;
    perform private.log_ticket_event(t, 'done', p_data => jsonb_build_object('service_record_id', v_id, 'done_on', p_done_on));
  end if;

  -- No cost in a payload: events reach systems that hold no service_values.
  insert into private.outbox_event (tenant_id, event_type, aggregate_type, aggregate_id, payload)
  values (v_tenant_id, 'obligation.completed', 'obligation', o.id,
          jsonb_build_object('asset_id', o.asset_id, 'service_record_id', v_id, 'done_on', p_done_on,
                             'outcome', p_outcome, 'next_due_date', v_next, 'advanced', v_advance));
  return v_id;
end;
$$;
revoke all on function public.complete_obligation(uuid, date, text, numeric, text, text, uuid, uuid, date, date) from public, anon;
grant execute on function public.complete_obligation(uuid, date, text, numeric, text, text, uuid, uuid, date, date) to authenticated;

-- Finish: one service record and a closed ticket. Returns the record's id, as complete_obligation does.
-- Besides the ticket right, a planned ticket needs obligation.complete and any other service_record.create.
create function public.finish_ticket(
  p_ticket_id          uuid,
  p_done_on            date,
  p_notes              text default null,
  p_cost               numeric default null,
  p_currency           text default null,
  p_outcome            text default null,
  p_vendor_id          uuid default null,
  p_certificate_expiry date default null)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  t         public.ticket;
  v_done_by uuid;
  v_id      uuid;
begin
  -- The obligation first (lock order). It never changes on a ticket. lock_ticket then makes every check.
  perform 1 from public.obligation o
  where o.tenant_id = private.current_tenant_id()
    and o.id = (select k.obligation_id from public.ticket k
                where k.tenant_id = private.current_tenant_id() and k.id = p_ticket_id)
  for update;
  t := private.lock_ticket(p_ticket_id, '{assignee,assign}', '{in_progress}');

  -- Done by the person who has the ticket, also when the lead presses Finish; by the caller if that person has
  -- left. A contractor job names only the vendor (5.2 S1).
  if p_vendor_id is null then
    v_done_by := coalesce((select m.user_id from public.tenant_membership m
                           where m.tenant_id = t.tenant_id and m.user_id = t.assignee_user_id and m.status = 'active'
                             and m.deleted_at is null), auth.uid());
  end if;

  if t.obligation_id is not null then
    v_id := public.complete_obligation(t.obligation_id, p_done_on, p_notes, p_cost, p_currency, p_outcome, p_vendor_id,
                                       v_done_by, p_certificate_expiry);
    if not exists (select 1 from public.ticket k where k.tenant_id = t.tenant_id and k.id = t.id and k.status = 'done') then
      raise exception 'done_on does not move the due date: the service has a later completion' using errcode = '22023';
    end if;
    return v_id;
  end if;

  if not private.asset_in_scope('service_record', 'create', t.asset_id) then
    raise exception 'not allowed to add a service record' using errcode = '42501';
  end if;
  perform private.check_done_on(p_done_on);
  insert into public.service_record (tenant_id, ticket_id, asset_id, done_on, done_by_user_id, vendor_id, outcome,
                                     certificate_expiry, notes, cost_amount, cost_currency, advanced)
  values (t.tenant_id, t.id, t.asset_id, p_done_on, v_done_by, p_vendor_id, p_outcome, p_certificate_expiry, p_notes, p_cost,
          case when p_cost is not null then coalesce(upper(nullif(btrim(p_currency), '')),
                                                     (select tn.currency_code from public.tenant tn where tn.id = t.tenant_id)) end,
          false)
  returning id into v_id;
  update public.ticket set status = 'done', finished_at = now(), updated_by = auth.uid()
  where tenant_id = t.tenant_id and id = t.id returning * into t;
  -- The notes go on the timeline too: the person who reported the problem reads there what was done.
  perform private.log_ticket_event(t, 'done', p_notes, jsonb_build_object('service_record_id', v_id, 'done_on', p_done_on));
  return v_id;
end;
$$;
revoke all on function public.finish_ticket(uuid, date, text, numeric, text, text, uuid, date) from public, anon;
grant execute on function public.finish_ticket(uuid, date, text, numeric, text, text, uuid, date) to authenticated;

-- As 6.1, plus: the due date a fixed rule had before, reopening the record's ticket, and records with no service.
create or replace function public.undo_completion(p_service_record_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_tenant_id uuid := private.current_tenant_id();
  r           public.service_record;
  o           public.obligation;
  t           public.ticket;
  n           public.ticket;
  v_latest    boolean := false;
  v_last      date;
  v_next      date;
begin
  if v_tenant_id is null or not private.has_permission('service_record', 'update') or not private.tenant_can_write() then
    raise exception 'not allowed to undo completion' using errcode = '42501';
  end if;

  select sr.* into r from public.service_record sr
  where sr.tenant_id = v_tenant_id and sr.id = p_service_record_id and sr.deleted_at is null;
  if not found or not private.asset_in_scope('service_record', 'update', r.asset_id) then
    raise exception 'service record not found' using errcode = 'P0002';
  end if;
  -- Same locks in the same order as complete_obligation, so an undo and a completion of one obligation queue.
  select ob.* into o from public.obligation ob where ob.tenant_id = v_tenant_id and ob.id = r.obligation_id for update;
  select tk.* into t from public.ticket tk where tk.tenant_id = v_tenant_id and tk.id = r.ticket_id for update;

  -- Is this the completion the service's dates come from now? The order the records were made in decides.
  if r.obligation_id is not null then
    v_latest := r.advanced and not exists (
      select 1 from public.service_record sr
      where sr.tenant_id = v_tenant_id and sr.obligation_id = o.id and sr.deleted_at is null and sr.advanced
        and (sr.created_at, sr.done_on) > (r.created_at, r.done_on));
  end if;
  if t.id is not null then
    if t.obligation_id is not null and not v_latest then
      -- The dates would stay with the later completion, so the ticket would reopen for a service already past.
      raise exception 'undo the later completion of this service first' using errcode = '22023';
    end if;
    -- As reopen_ticket.
    if not exists (select 1 from public.asset a where a.tenant_id = v_tenant_id and a.id = t.asset_id
                   and a.deleted_at is null and a.status <> 'disposed') then
      raise exception 'a disposed asset takes no new tickets' using errcode = '22023';
    end if;
  end if;

  -- Read again under the locks: of two people undoing one record, the second is told it is gone.
  update public.service_record set deleted_at = now(), updated_by = auth.uid()
  where tenant_id = v_tenant_id and id = r.id and deleted_at is null;
  if not found then
    raise exception 'service record not found' using errcode = 'P0002';
  end if;

  if r.obligation_id is not null then
    -- The baseline is the first record's prev_last_done_date. last_done never drops below it, so it is also the
    -- least prev over all records, undone ones included (null if any is null). No tie on created_at in a transaction.
    select greatest((select case when bool_or(sr.prev_last_done_date is null) then null else min(sr.prev_last_done_date) end
                     from public.service_record sr
                     where sr.tenant_id = v_tenant_id and sr.obligation_id = o.id),
                    (select max(sr.done_on) from public.service_record sr
                     where sr.tenant_id = v_tenant_id and sr.obligation_id = o.id and sr.deleted_at is null))
    into v_last;

    if v_latest or v_last is distinct from o.last_done_date then
      -- A fixed due date also depends on the due date before it (O5), so it cannot be worked out from v_last:
      -- take the one saved by the first completion made after the last one still standing. Not when the rule was
      -- edited since (S4: the new rule's date wins), nor on records from before 12.6.
      if v_latest and o.anchor = 'fixed' then
        select case when sr.prev_rule = private.obligation_rule(o) then sr.prev_next_due_date end into v_next
        from public.service_record sr
        where sr.tenant_id = v_tenant_id and sr.obligation_id = o.id and sr.advanced
          and not exists (select 1 from public.service_record k
                          where k.tenant_id = v_tenant_id and k.obligation_id = o.id and k.advanced and k.deleted_at is null
                            and (k.created_at, k.done_on) >= (sr.created_at, sr.done_on))
        order by sr.created_at, sr.done_on limit 1;
      end if;
      update public.obligation
      set last_done_date = v_last,
          next_due_date = coalesce(v_next, private.obligation_next_due(o.anchor, o.interval_count, o.interval_unit,
                                                                       o.first_due_date, v_last)),
          updated_by = auth.uid()
      where tenant_id = v_tenant_id and id = o.id
      returning next_due_date into o.next_due_date;
    end if;

    insert into private.outbox_event (tenant_id, event_type, aggregate_type, aggregate_id, payload)
    values (v_tenant_id, 'obligation.completion_undone', 'obligation', o.id,
            jsonb_build_object('asset_id', o.asset_id, 'service_record_id', r.id, 'done_on', r.done_on,
                               'next_due_date', o.next_due_date));
  end if;

  if t.id is null then
    return;
  end if;
  -- One open ticket per service: the next one, if it is open already, is cancelled by the system.
  if t.obligation_id is not null then
    update public.ticket set status = 'cancelled', cancelled_by_user_id = null, held_at = null, updated_by = auth.uid()
    where tenant_id = v_tenant_id and obligation_id = t.obligation_id and id <> t.id and deleted_at is null
      and status in ('new', 'assigned', 'in_progress', 'on_hold')
    returning * into n;
    if found then
      perform private.log_ticket_event(n, 'cancelled', p_data => jsonb_build_object('reopened_no', t.ticket_no), p_actor => null);
    end if;
  end if;
  -- The assignee stays and presses Start again; the backup can be used again (L8). The ticket follows the due date,
  -- unless another ticket already had that date (ticket_obligation_due_uq).
  update public.ticket k
  set status = case when k.assignee_user_id is null then 'new' else 'assigned' end,
      started_at = null, finished_at = null, backup_at = null, updated_by = auth.uid(),
      obligation_due_date = case when k.obligation_id is not null and not exists (
                                   select 1 from public.ticket x
                                   where x.tenant_id = k.tenant_id and x.obligation_id = k.obligation_id and x.id <> k.id
                                     and x.obligation_due_date = o.next_due_date and x.deleted_at is null)
                                 then o.next_due_date else k.obligation_due_date end
  where k.tenant_id = v_tenant_id and k.id = t.id returning * into t;
  perform private.log_ticket_event(t, 'undone', p_data => jsonb_build_object('service_record_id', r.id, 'done_on', r.done_on));
end;
$$;

-- As 12.4, plus finish. Finish also needs the right the service record needs (§5).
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
    and (a.code <> 'reopen' or exists (select 1 from public.asset s where s.tenant_id = t.tenant_id and s.id = t.asset_id
                                       and s.deleted_at is null and s.status <> 'disposed'));
$$;

revoke all on function private.check_done_on(date), private.obligation_rule(public.obligation) from public, anon, authenticated;
