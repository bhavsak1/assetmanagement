-- Story 12.4: what the Tickets list and the ticket page read (docs/data-model-goal12.md §3, §4.2, §4.3).
-- OWNER REVIEW (CLAUDE.md §9): ticket_roles, ticket_actions and ticket_assignees are security definer, and
-- lock_ticket is replaced. The list, the counts, the page and the timeline are invoker functions: the RLS of
-- ticket and ticket_event decides which rows they see.

-- What the caller is to this ticket. Moved out of 12.3 lock_ticket unchanged, so the actions and the buttons of
-- the page read the same rules. The words are explained at lock_ticket in 12_3_ticket_actions.
create function private.ticket_roles(t public.ticket)
returns text[] language plpgsql stable security definer set search_path = '' as $$
declare
  v_user     uuid    := auth.uid();
  v_work     boolean := private.asset_in_scope('ticket', 'work', t.asset_id);
  v_manage   boolean := private.asset_in_scope('ticket', 'manage', t.asset_id);
  v_reporter boolean := t.reported_by_user_id = v_user and private.asset_in_scope('ticket', 'create', t.asset_id);
  v_role     text    := (select m.role from public.assignment_group_member m
                         where m.tenant_id = t.tenant_id and m.assignment_group_id = t.assignment_group_id
                           and m.user_id = v_user and m.deleted_at is null);
begin
  -- A null condition (no assignee, no group, no reporter) gives no word, never a pass.
  return array_remove(array[
    case when v_manage or (v_work and v_role in ('lead', 'backup')) then 'assign' end,
    case when v_work and t.assignee_user_id = v_user then 'assignee' end,
    case when v_work and v_role is not null then 'member' end,
    case when v_work or v_manage then 'worker' end,
    case when v_reporter then 'reporter' end,
    case when v_reporter and t.status = 'new' then 'reporter_new' end], null);
end;
$$;

-- As 12.3, with the "who" part now in ticket_roles.
create or replace function private.lock_ticket(p_ticket_id uuid, p_who text[],
                                               p_statuses text[] default '{new,assigned,in_progress,on_hold}')
returns public.ticket language plpgsql volatile security definer set search_path = '' as $$
declare
  t public.ticket;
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

  if (p_who && private.ticket_roles(t)) is not true then
    raise exception 'not allowed on this ticket' using errcode = '42501';
  end if;

  if t.status <> all (p_statuses) then
    raise exception 'not possible while the ticket is %', t.status using errcode = '22023';
  end if;
  return t;
end;
$$;

-- The actions the caller may do on this ticket now: the page shows a button for each and nothing else. Who and
-- in which status repeat what each action passes to lock_ticket; 12_4_ticket_screens.test.sql tries every action
-- as every kind of person in every status and fails if the two differ. A new action adds its line here.
create function private.ticket_actions(t public.ticket)
returns text[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(a.code order by a.code), '{}')
  from (values
    ('take',    '{member}'::text[],       '{new}'::text[]),
    ('assign',  '{assign}',               '{new,assigned,in_progress,on_hold}'),
    ('move',    '{worker}',               '{new,assigned,in_progress,on_hold}'),
    ('start',   '{assignee,assign}',      '{assigned}'),
    ('hold',    '{assignee,assign}',      '{in_progress}'),
    ('resume',  '{assignee,assign}',      '{on_hold}'),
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
    and (a.code <> 'reopen' or exists (select 1 from public.asset s where s.tenant_id = t.tenant_id and s.id = t.asset_id
                                       and s.deleted_at is null and s.status <> 'disposed'));
$$;

-- The filters of the list and the counts, on alias t (ticket). Values go in as literals, as in 3.2 and 5.3.
--   mine        assigned to me, or reported by me
--   my_groups   in a group I am in
--   unassigned  nobody has it yet, with or without a group: status new (a table check ties the two)
-- Without p_status: open tickets only.
create function private.ticket_where(p_view text, p_term text, p_type text, p_priority text, p_status text, p_group_id uuid)
returns text language plpgsql stable set search_path = '' as $$
declare
  v_term text := btrim(p_term);
  v_sql  text := 't.deleted_at is null' || case p_view
    when 'mine' then format(' and (t.assignee_user_id = %1$L::uuid or t.reported_by_user_id = %1$L::uuid)', auth.uid())
    when 'my_groups' then format(' and t.assignment_group_id = any (%L::uuid[])',
      array(select m.assignment_group_id from public.assignment_group_member m
            where m.user_id = auth.uid() and m.deleted_at is null))
    when 'unassigned' then ' and t.status = ''new'''
    when 'all' then '' end;
begin
  if v_sql is null then
    raise exception 'unknown view: %', p_view using errcode = '22023';
  end if;
  v_sql := v_sql || case when p_status is null then ' and t.status in (''new'', ''assigned'', ''in_progress'', ''on_hold'')'
                         else format(' and t.status = %L', p_status) end;
  if v_term <> '' then
    -- "T-131", "131", words of the title, or an asset by tag, name or serial (the 3.2 search).
    v_sql := v_sql || format(' and (t.title ilike %L or t.asset_id in (select private.search_asset_ids(%L))',
                             '%' || replace(replace(replace(v_term, '\', '\\'), '%', '\%'), '_', '\_') || '%', v_term)
                   || case when v_term ~* '^(t-)?[0-9]{1,18}$'
                           then format(' or t.ticket_no = %s', substring(v_term from '[0-9]+')::bigint) else '' end || ')';
  end if;
  return v_sql
    || case when p_type is not null then format(' and t.ticket_type = %L', p_type) else '' end
    || case when p_priority is not null then format(' and t.priority = %L', p_priority) else '' end
    || case when p_group_id is not null then format(' and t.assignment_group_id = %L::uuid', p_group_id) else '' end;
end;
$$;

-- One page. Open tickets: high priority first, then the oldest. Done or cancelled ones: the newest first.
-- The cursor is the last row's priority and number. The number is unique, so no row is shown twice or skipped.
-- Names are read for the page only. The asset's name needs asset_core.view; without it the ticket still shows.
create function public.list_tickets(
  p_view text, p_term text default null, p_type text default null, p_priority text default null,
  p_status text default null, p_group_id uuid default null,
  p_after_priority text default null, p_after_no bigint default null, p_limit integer default 50)
returns table (id uuid, ticket_no bigint, ticket_type text, title text, priority text, status text, asset_id uuid,
               asset_name text, tag text, group_name text, assignee_user_id uuid, assignee_name text)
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
    || ' t.assignee_user_id, private.member_name(t.assignee_user_id)'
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

-- The number on each view's tab, with the same filters. Exact, capped at 10,001 (the 3.2 rule).
create function public.ticket_counts(
  p_term text default null, p_type text default null, p_priority text default null,
  p_status text default null, p_group_id uuid default null)
returns table (mine integer, my_groups integer, unassigned integer, "all" integer)
language plpgsql stable set search_path = '' as $$
begin
  return query execute (
    select 'select ' || string_agg('(select count(*)::int from (select 1 from public.ticket t where '
                                   || private.ticket_where(x.v, p_term, p_type, p_priority, p_status, p_group_id)
                                   || ' limit 10001) c)', ', ' order by x.n)
    from unnest(array['mine', 'my_groups', 'unassigned', 'all']) with ordinality x (v, n));
end;
$$;

-- The ticket page: one ticket with its names and the actions open to the caller. A null name next to a user id
-- is someone who has left the company. The service name needs obligation.view.
create function public.ticket_detail(p_ticket_id uuid)
returns table (id uuid, ticket_no bigint, ticket_type text, title text, details text, priority text, status text,
               created_at timestamptz, asset_id uuid, asset_name text, tag text, location_id uuid,
               assignment_group_id uuid, group_name text, lead_name text, backup_name text,
               assignee_user_id uuid, assignee_name text, assignee_role text,
               reported_by_user_id uuid, reported_by_name text,
               obligation_name text, obligation_due_date date, actions text[])
language sql stable set search_path = '' as $$
  select t.id, t.ticket_no, t.ticket_type, t.title, t.details, t.priority, t.status,
         t.created_at, t.asset_id, v.name, v.tag, v.location_id,
         t.assignment_group_id, g.name, m.lead_name, m.backup_name,
         t.assignee_user_id, private.member_name(t.assignee_user_id), m.assignee_role,
         t.reported_by_user_id, private.member_name(t.reported_by_user_id),
         o.name, t.obligation_due_date, private.ticket_actions(t)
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

-- The timeline, newest first. to_name is the person or the group a step gave the ticket to.
create function public.ticket_timeline(p_ticket_id uuid)
returns table (id uuid, kind text, actor_user_id uuid, actor_name text, note text, data jsonb, to_name text,
               created_at timestamptz)
language sql stable set search_path = '' as $$
  select e.id, e.kind, e.actor_user_id, private.member_name(e.actor_user_id), e.note, e.data,
         case when e.kind = 'moved'
              then (select g.name from public.assignment_group g where g.tenant_id = e.tenant_id and g.id = (e.data ->> 'to')::uuid)
              else private.member_name((e.data ->> 'to')::uuid) end,
         e.created_at
  from public.ticket_event e
  where e.ticket_id = p_ticket_id
  order by e.created_at desc, e.id;
$$;

-- The Assign picker: live members of the ticket's group who may work on its asset, without the person who has it.
-- Definer because user_can reads other people's rights. Nothing for anyone who may not assign this ticket.
create function public.ticket_assignees(p_ticket_id uuid)
returns table (user_id uuid, display_name text, role text)
language sql stable security definer set search_path = '' as $$
  select m.user_id, private.member_name(m.user_id), m.role
  from public.ticket t
  join public.assignment_group_member m on m.tenant_id = t.tenant_id and m.assignment_group_id = t.assignment_group_id
                                       and m.deleted_at is null
  where t.tenant_id = private.current_tenant_id() and t.id = p_ticket_id and t.deleted_at is null
    and 'assign' = any (private.ticket_actions(t))
    and m.user_id is distinct from t.assignee_user_id
    and private.user_can(t.tenant_id, m.user_id, 'ticket', 'work', t.asset_id)
  order by 2, 1;
$$;

revoke all on function private.ticket_roles(public.ticket), private.ticket_actions(public.ticket)
  from public, anon, authenticated;
revoke all on function private.ticket_where(text, text, text, text, text, uuid),
  public.list_tickets(text, text, text, text, text, uuid, text, bigint, integer),
  public.ticket_counts(text, text, text, text, uuid), public.ticket_detail(uuid), public.ticket_timeline(uuid),
  public.ticket_assignees(uuid) from public, anon;
-- ticket_actions is called by ticket_detail as the user. It tells callers only what they themselves may do.
grant execute on function private.ticket_actions(public.ticket), private.ticket_where(text, text, text, text, text, uuid),
  public.list_tickets(text, text, text, text, text, uuid, text, bigint, integer),
  public.ticket_counts(text, text, text, text, uuid), public.ticket_detail(uuid), public.ticket_timeline(uuid),
  public.ticket_assignees(uuid) to authenticated;
