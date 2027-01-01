-- Story 12.3: the ticket actions (docs/data-model-goal12.md §3, §3.1). Finish and undo come in 12.6.
-- OWNER REVIEW (CLAUDE.md §9): every function here is security definer. Who may do what is decided in one
-- place, private.lock_ticket; each action names who it is for.

-- Locks one ticket and returns it, or refuses. The status is read after the lock, so of two people acting at
-- once the second sees what the first did. p_who, any one is enough, each with the asset in the caller's scope:
--   assign        ticket.manage, or the lead or backup of the ticket's group with ticket.work
--   assignee      the person who has the ticket, with ticket.work
--   member        anyone in the ticket's group, with ticket.work
--   worker        ticket.work or ticket.manage, in the group or not
--   reporter      the person who raised it, with ticket.create
--   reporter_new  the same, only while the ticket is new
-- p_statuses: where the action is possible. Default: any open status. Null: any status.
create function private.lock_ticket(p_ticket_id uuid, p_who text[],
                                    p_statuses text[] default '{new,assigned,in_progress,on_hold}')
returns public.ticket language plpgsql volatile security definer set search_path = '' as $$
declare
  t          public.ticket;
  v_user     uuid := auth.uid();
  v_role     text;
  v_work     boolean;
  v_manage   boolean;
  v_reporter boolean;
begin
  if not (private.has_permission('ticket', 'view') and private.tenant_can_write()) then
    raise exception 'not allowed to change tickets' using errcode = '42501';
  end if;

  select tk.* into t from public.ticket tk
  where tk.tenant_id = private.current_tenant_id() and tk.id = p_ticket_id and tk.deleted_at is null
  for update;
  if not found or not private.asset_in_scope('ticket', 'view', t.asset_id) then
    raise exception 'ticket not found' using errcode = 'P0002';
  end if;

  v_work     := private.asset_in_scope('ticket', 'work', t.asset_id);
  v_manage   := private.asset_in_scope('ticket', 'manage', t.asset_id);
  v_reporter := t.reported_by_user_id = v_user and private.asset_in_scope('ticket', 'create', t.asset_id);
  select m.role into v_role from public.assignment_group_member m
  where m.tenant_id = t.tenant_id and m.assignment_group_id = t.assignment_group_id and m.user_id = v_user
    and m.deleted_at is null;

  -- "is not true": a null (no assignee, no group, no reporter) is a refusal, never a pass.
  if ((   'assign'       = any (p_who) and (v_manage or (v_work and v_role in ('lead', 'backup'))))
      or ('assignee'     = any (p_who) and v_work and t.assignee_user_id = v_user)
      or ('member'       = any (p_who) and v_work and v_role is not null)
      or ('worker'       = any (p_who) and (v_work or v_manage))
      or ('reporter'     = any (p_who) and v_reporter)
      or ('reporter_new' = any (p_who) and v_reporter and t.status = 'new')) is not true then
    raise exception 'not allowed on this ticket' using errcode = '42501';
  end if;

  if t.status <> all (p_statuses) then
    raise exception 'not possible while the ticket is %', t.status using errcode = '22023';
  end if;
  return t;
end;
$$;

-- One timeline row and one outbox event for a step, t being the ticket after it. The outbox then holds two
-- families about a ticket, as for assets: ticket.insert and ticket.update from the audit trigger, one per row
-- changed, and ticket.<kind> from here, one per step, with ticket_event_id in the payload. A reader names the
-- kinds it wants (as fan_out_events does) and never matches 'ticket.%', or it counts an action twice.
-- The note stays out of the payload: a reader finds it by ticket_event_id.
create function private.log_ticket_event(t public.ticket, p_kind text, p_note text default null,
                                         p_data jsonb default '{}', p_actor uuid default auth.uid())
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  v_note text := nullif(btrim(p_note), '');
  v_id   uuid;
begin
  if v_note is null and p_kind in ('moved', 'held', 'refused', 'cancelled', 'commented') and p_actor is not null then
    raise exception 'a reason or comment is required' using errcode = '23502';
  end if;
  insert into public.ticket_event (tenant_id, ticket_id, asset_id, kind, actor_user_id, note, data)
  values (t.tenant_id, t.id, t.asset_id, p_kind, p_actor, v_note, p_data)
  returning id into v_id;
  insert into private.outbox_event (tenant_id, event_type, aggregate_type, aggregate_id, payload)
  values (t.tenant_id, 'ticket.' || p_kind, 'ticket', t.id,
          p_data || jsonb_build_object(
            'ticket_event_id', v_id, 'actor_user_id', p_actor, 'asset_id', t.asset_id, 'ticket_no', t.ticket_no,
            'title', t.title, 'status', t.status, 'assignment_group_id', t.assignment_group_id,
            'assignee_user_id', t.assignee_user_id, 'reported_by_user_id', t.reported_by_user_id));
end;
$$;
revoke all on function private.lock_ticket(uuid, text[], text[]),
  private.log_ticket_event(public.ticket, text, text, jsonb, uuid) from public, anon, authenticated;

-- Breakdown or request, by anyone with ticket.create on an asset in their scope. Planned tickets come from the
-- job or "Open ticket" (12.8). No group yet: the rules that pick one come in 12.7.
create function public.raise_ticket(p_asset_id uuid, p_ticket_type text, p_title text, p_details text default null)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  v_tenant uuid := private.current_tenant_id();
  a        record;
  v_no     bigint;
  t        public.ticket;
begin
  if not (private.has_permission('ticket', 'create') and private.tenant_can_write()) then
    raise exception 'not allowed to raise a ticket' using errcode = '42501';
  end if;
  select s.status, s.criticality into a from public.asset s
  where s.tenant_id = v_tenant and s.id = p_asset_id and s.deleted_at is null;
  if not found or not private.asset_in_scope('ticket', 'create', p_asset_id) then
    raise exception 'asset not found' using errcode = 'P0002';
  end if;
  if a.status = 'disposed' then
    raise exception 'a disposed asset takes no new tickets' using errcode = '22023';
  end if;
  if p_ticket_type = 'planned' then
    raise exception 'a planned ticket is opened from its service' using errcode = '22023';
  end if;

  -- The counter row is locked until commit, so two people raising at once get two numbers.
  insert into private.ticket_counter as c (tenant_id, last_no) values (v_tenant, 1)
  on conflict (tenant_id) do update set last_no = c.last_no + 1
  returning c.last_no into v_no;

  insert into public.ticket (tenant_id, ticket_no, ticket_type, asset_id, title, details, priority,
                             reported_by_user_id, created_by, updated_by)
  values (v_tenant, v_no, p_ticket_type, p_asset_id, btrim(p_title), nullif(btrim(p_details), ''),
          case a.criticality when 'A' then 'high' when 'C' then 'low' else 'medium' end,  -- T6
          auth.uid(), auth.uid(), auth.uid())
  returning * into t;
  perform private.log_ticket_event(t, 'opened');
  return t.id;
end;
$$;

-- Assign, or reassign. To a live member of the ticket's group who may work on this asset. Work that had
-- started goes back to assigned, so the new person presses Start.
create function public.assign_ticket(p_ticket_id uuid, p_user_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  t      public.ticket := private.lock_ticket(p_ticket_id, '{assign}');
  v_from uuid := t.assignee_user_id;
begin
  if v_from = p_user_id then
    raise exception 'this person already has the ticket' using errcode = '22023';
  end if;
  if not exists (select 1 from public.assignment_group_member m
                 where m.tenant_id = t.tenant_id and m.assignment_group_id = t.assignment_group_id
                   and m.user_id = p_user_id and m.deleted_at is null)
     or not private.user_can(t.tenant_id, p_user_id, 'ticket', 'work', t.asset_id) then
    raise exception 'assignee must be in the ticket''s group and able to work on this asset' using errcode = '23514';
  end if;

  update public.ticket set status = 'assigned', assignee_user_id = p_user_id, started_at = null, held_at = null,
                           updated_by = auth.uid()
  where tenant_id = t.tenant_id and id = t.id returning * into t;
  perform private.log_ticket_event(t, 'assigned', p_data => jsonb_build_object('from', v_from, 'to', p_user_id));
end;
$$;

-- The same event as assign, with the actor as the new assignee: that is how a reader knows it was taken.
create function public.take_ticket(p_ticket_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  t public.ticket := private.lock_ticket(p_ticket_id, '{member}', '{new}');
begin
  update public.ticket set status = 'assigned', assignee_user_id = auth.uid(), updated_by = auth.uid()
  where tenant_id = t.tenant_id and id = t.id returning * into t;
  perform private.log_ticket_event(t, 'assigned', p_data => jsonb_build_object('from', null, 'to', auth.uid()));
end;
$$;

-- To another active group. Back to new with nobody on it, and the new group's backup has not been used.
create function public.move_ticket(p_ticket_id uuid, p_assignment_group_id uuid, p_reason text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  t      public.ticket := private.lock_ticket(p_ticket_id, '{worker}');
  v_from uuid := t.assignment_group_id;
begin
  if v_from = p_assignment_group_id then
    raise exception 'the ticket is already in this group' using errcode = '22023';
  end if;
  -- Locked so it cannot be deactivated before this commits. Another tenant's id reads as not found.
  perform 1 from public.assignment_group g
  where g.tenant_id = t.tenant_id and g.id = p_assignment_group_id and g.is_active and g.deleted_at is null
  for share;
  if not found then
    raise exception 'assignment group is inactive or not found' using errcode = '23514';
  end if;

  update public.ticket set status = 'new', assignment_group_id = p_assignment_group_id, assignee_user_id = null,
                           started_at = null, held_at = null, backup_at = null, updated_by = auth.uid()
  where tenant_id = t.tenant_id and id = t.id returning * into t;
  perform private.log_ticket_event(t, 'moved', p_reason, jsonb_build_object('from', v_from, 'to', p_assignment_group_id));
end;
$$;

create function public.start_ticket(p_ticket_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  t public.ticket := private.lock_ticket(p_ticket_id, '{assignee,assign}', '{assigned}');
begin
  update public.ticket set status = 'in_progress', started_at = now(), updated_by = auth.uid()
  where tenant_id = t.tenant_id and id = t.id returning * into t;
  perform private.log_ticket_event(t, 'started');
end;
$$;

create function public.hold_ticket(p_ticket_id uuid, p_reason text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  t public.ticket := private.lock_ticket(p_ticket_id, '{assignee,assign}', '{in_progress}');
begin
  update public.ticket set status = 'on_hold', held_at = now(), updated_by = auth.uid()
  where tenant_id = t.tenant_id and id = t.id returning * into t;
  perform private.log_ticket_event(t, 'held', p_reason);
end;
$$;

create function public.resume_ticket(p_ticket_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  t public.ticket := private.lock_ticket(p_ticket_id, '{assignee,assign}', '{on_hold}');
begin
  update public.ticket set status = 'in_progress', held_at = null, updated_by = auth.uid()
  where tenant_id = t.tenant_id and id = t.id returning * into t;
  perform private.log_ticket_event(t, 'resumed');
end;
$$;

-- §3.1: to the group's backup once, if that is someone else who may work on this asset; otherwise back to new.
-- A hand-over is a second step, by the system, with its own timeline row and event.
create function public.refuse_ticket(p_ticket_id uuid, p_reason text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  t        public.ticket := private.lock_ticket(p_ticket_id, '{assignee}', '{assigned}');
  v_backup uuid;
begin
  if t.backup_at is null then
    select m.user_id into v_backup from public.assignment_group_member m
    where m.tenant_id = t.tenant_id and m.assignment_group_id = t.assignment_group_id and m.role = 'backup'
      and m.deleted_at is null and m.user_id <> auth.uid()
      and private.user_can(t.tenant_id, m.user_id, 'ticket', 'work', t.asset_id);
  end if;

  update public.ticket set status = case when v_backup is null then 'new' else 'assigned' end,
                           assignee_user_id = v_backup,
                           backup_at = case when v_backup is null then backup_at else now() end,
                           updated_by = auth.uid()
  where tenant_id = t.tenant_id and id = t.id returning * into t;
  perform private.log_ticket_event(t, 'refused', p_reason, jsonb_build_object('from', auth.uid()));
  if v_backup is not null then
    perform private.log_ticket_event(t, 'backup', p_data => jsonb_build_object('to', v_backup), p_actor => null);
  end if;
end;
$$;

-- Title, priority or both; null leaves one as it is. Nothing changed: nothing is written.
create function public.edit_ticket(p_ticket_id uuid, p_title text default null, p_priority text default null)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  t      public.ticket := private.lock_ticket(p_ticket_id, '{assign}');
  v_old  public.ticket := t;
begin
  t.title    := coalesce(btrim(p_title), t.title);
  t.priority := coalesce(p_priority, t.priority);
  if (t.title, t.priority) = (v_old.title, v_old.priority) then
    return;
  end if;
  update public.ticket set title = t.title, priority = t.priority, updated_by = auth.uid()
  where tenant_id = t.tenant_id and id = t.id returning * into t;
  perform private.log_ticket_event(t, 'edited', p_data => jsonb_strip_nulls(jsonb_build_object(
    'from_title',    case when t.title <> v_old.title then v_old.title end,
    'to_title',      case when t.title <> v_old.title then t.title end,
    'from_priority', case when t.priority <> v_old.priority then v_old.priority end,
    'to_priority',   case when t.priority <> v_old.priority then t.priority end)));
end;
$$;

-- The assignee stays on the ticket, so the page still shows who had it.
create function public.cancel_ticket(p_ticket_id uuid, p_reason text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  t public.ticket := private.lock_ticket(p_ticket_id, '{assign,reporter_new}');
begin
  update public.ticket set status = 'cancelled', cancelled_by_user_id = auth.uid(), held_at = null, updated_by = auth.uid()
  where tenant_id = t.tenant_id and id = t.id returning * into t;
  perform private.log_ticket_event(t, 'cancelled', p_reason);
end;
$$;

-- Back to new in the same group, with the backup unused. A disposed or removed asset takes no new tickets.
create function public.reopen_ticket(p_ticket_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  t public.ticket := private.lock_ticket(p_ticket_id, '{assign}', '{cancelled}');
begin
  if not exists (select 1 from public.asset a where a.tenant_id = t.tenant_id and a.id = t.asset_id
                 and a.deleted_at is null and a.status <> 'disposed') then
    raise exception 'a disposed asset takes no new tickets' using errcode = '22023';
  end if;
  update public.ticket set status = 'new', assignee_user_id = null, started_at = null, cancelled_by_user_id = null,
                           backup_at = null, updated_by = auth.uid()
  where tenant_id = t.tenant_id and id = t.id returning * into t;
  perform private.log_ticket_event(t, 'reopened');
end;
$$;

-- In any status, closed tickets included.
create function public.comment_ticket(p_ticket_id uuid, p_comment text)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.log_ticket_event(private.lock_ticket(p_ticket_id, '{worker,reporter}', null), 'commented', p_comment);
end;
$$;

revoke all on function public.raise_ticket(uuid, text, text, text), public.assign_ticket(uuid, uuid),
  public.take_ticket(uuid), public.move_ticket(uuid, uuid, text), public.start_ticket(uuid),
  public.hold_ticket(uuid, text), public.resume_ticket(uuid), public.refuse_ticket(uuid, text),
  public.edit_ticket(uuid, text, text), public.cancel_ticket(uuid, text), public.reopen_ticket(uuid),
  public.comment_ticket(uuid, text) from public, anon;
grant execute on function public.raise_ticket(uuid, text, text, text), public.assign_ticket(uuid, uuid),
  public.take_ticket(uuid), public.move_ticket(uuid, uuid, text), public.start_ticket(uuid),
  public.hold_ticket(uuid, text), public.resume_ticket(uuid), public.refuse_ticket(uuid, text),
  public.edit_ticket(uuid, text, text), public.cancel_ticket(uuid, text), public.reopen_ticket(uuid),
  public.comment_ticket(uuid, text) to authenticated;
