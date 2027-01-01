-- Story 12.7: a new ticket gets its group from the rules (docs/data-model-goal12.md §4.4).
-- OWNER REVIEW (CLAUDE.md §9): raise_ticket is security definer and is replaced; match_ticket_rule runs inside it.

-- The rule and group for a ticket on this asset: the first active rule that fits, else the default. Always one
-- row. rule_id null: no rule fitted. assignment_group_id null: no default either. A category or location fits
-- its children too. A rule with a service type never fits a breakdown or request.
-- Not definer and granted to nobody: only definer functions and jobs call it, so it works for people who may not
-- see the rules and tells them nothing. The tenant is an argument because the job (12.8) has no signed-in user.
create function private.match_ticket_rule(p_tenant_id uuid, p_ticket_type text, p_asset_id uuid, p_obligation_type text default null)
returns table (rule_id uuid, assignment_group_id uuid, lead_days integer)
language sql stable set search_path = '' as $$
  with recursive a as (
    select s.category_id, s.location_id, s.criticality from public.asset s
    where s.tenant_id = p_tenant_id and s.id = p_asset_id
  ), cats as (
    select c.id, c.parent_id from public.asset_category c join a on c.id = a.category_id where c.tenant_id = p_tenant_id
    union
    select c.id, c.parent_id from public.asset_category c join cats on c.id = cats.parent_id where c.tenant_id = p_tenant_id
  )
  select r.id, coalesce(r.assignment_group_id, d.default_group_id), coalesce(r.lead_days, d.default_lead_days, 7)::integer
  from (select 1) one
  left join lateral (
    select t.id, t.assignment_group_id, t.lead_days
    from public.ticket_rule t cross join a
    where t.tenant_id = p_tenant_id and t.is_active and t.deleted_at is null
      and (t.ticket_type is null or t.ticket_type = p_ticket_type)
      and (t.obligation_type is null or (p_ticket_type = 'planned' and t.obligation_type = p_obligation_type))
      and (t.criticality is null or t.criticality = a.criticality)
      and (t.category_id is null or t.category_id in (select c.id from cats c))
      and (t.location_id is null or exists (select 1 from private.location_closure l
                                            where l.tenant_id = p_tenant_id and l.ancestor_id = t.location_id
                                              and l.descendant_id = a.location_id))
    order by t.sort_order limit 1) r on true
  left join public.ticket_setting d on d.tenant_id = p_tenant_id;
$$;
revoke all on function private.match_ticket_rule(uuid, text, uuid, text) from public, anon, authenticated;

-- As 12.3, with the group from the rules. The opened line keeps the group (to) and the rule that chose it
-- (rule_id, null when it was the default or nothing fitted). Nothing fitted: no group, and raising still works.
create or replace function public.raise_ticket(p_asset_id uuid, p_ticket_type text, p_title text, p_details text default null)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  v_tenant uuid := private.current_tenant_id();
  a        record;
  m        record;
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
  select * into m from private.match_ticket_rule(v_tenant, p_ticket_type, p_asset_id);

  -- The counter row is locked until commit, so two people raising at once get two numbers.
  insert into private.ticket_counter as c (tenant_id, last_no) values (v_tenant, 1)
  on conflict (tenant_id) do update set last_no = c.last_no + 1
  returning c.last_no into v_no;

  insert into public.ticket (tenant_id, ticket_no, ticket_type, asset_id, title, details, priority, assignment_group_id,
                             reported_by_user_id, created_by, updated_by)
  values (v_tenant, v_no, p_ticket_type, p_asset_id, btrim(p_title), nullif(btrim(p_details), ''),
          case a.criticality when 'A' then 'high' when 'C' then 'low' else 'medium' end,  -- T6
          m.assignment_group_id, auth.uid(), auth.uid(), auth.uid())
  returning * into t;
  perform private.log_ticket_event(t, 'opened', p_data => jsonb_build_object('to', m.assignment_group_id, 'rule_id', m.rule_id));
  return t.id;
end;
$$;

-- As 12.6, with the group's name on an opened line too.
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
              else private.member_name((e.data ->> 'to')::uuid) end,
         e.created_at
  from public.ticket_event e
  where e.ticket_id = p_ticket_id
  order by e.created_at desc, e.id;
$$;
