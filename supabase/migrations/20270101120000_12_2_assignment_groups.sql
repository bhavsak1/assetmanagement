-- Story 12.2: ticket security domains, the Reporter starter group and assignment groups.
-- Design: docs/data-model-goal12.md §1.3 (L1), §4.1, §10. OWNER REVIEW (CLAUDE.md §9): RLS policies,
-- helper functions and the starter group seed.

-- Domains, as data (CLAUDE.md §7.10). The ticket tables and actions come in 12.3.
--   ticket         view, create (raise), work (take, start, finish), manage (assign, cancel any)
--   ticket_config  view, manage (assignment groups; rules and SLA from 12.7 and 12.10)
insert into public.security_domain (code, entity, kind, description) values
  ('ticket',        'ticket', 'entity', 'Tickets and their timeline'),
  ('ticket_config', 'ticket', 'entity', 'Assignment groups, ticket rules and SLA')
on conflict (code) do nothing;
insert into public.domain_operation (security_domain_id, code, sort_order)
select d.id, o.code, o.sort_order
from (values ('ticket', 'view', 1), ('ticket', 'create', 2), ('ticket', 'work', 3), ('ticket', 'manage', 4),
             ('ticket_config', 'view', 1), ('ticket_config', 'manage', 2)) as o (domain_code, code, sort_order)
join public.security_domain d on d.code = o.domain_code
on conflict (security_domain_id, code) do nothing;

-- Same function as 5.2 with the two ticket rows, and the Reporter group and column (T9).
create or replace function private.seed_starter_groups(p_tenant_id uuid)
returns void language sql set search_path = '' as $$
  with grid (domain_code, tenant_admin, plant_manager, planner, technician, auditor, reporter) as (values
    --                     Tenant Admin                                  Plant Manager                                 Planner                               Technician                            Auditor                               Reporter
    ('asset_core',         '{view,create,update,delete,set_tag}'::text[], '{view,create,update,delete,set_tag}'::text[], '{view,update}'::text[],              '{view}'::text[],                     '{view}'::text[],                     '{view}'::text[]),
    ('asset_financials',   '{view,update}',                              '{view}',                                     '{}',                                 '{}',                                 '{view}',                             '{}'),
    ('asset_lifecycle',    '{execute,reopen}',                           '{execute}',                                  '{}',                                 '{}',                                 '{}',                                 '{}'),
    ('asset_attachment',   '{view,create,delete}',                       '{view,create,delete}',                       '{view,create}',                      '{view,create}',                      '{view}',                             '{}'),
    ('vendor_core',        '{view,create,update,delete}',                '{view,create,update}',                       '{view}',                             '{view}',                             '{view}',                             '{}'),
    ('vendor_tax_ids',     '{view,update}',                              '{view}',                                     '{}',                                 '{}',                                 '{view}',                             '{}'),
    ('coverage_contract',  '{view,create,update,delete}',                '{view,create,update}',                       '{view,create,update}',               '{view}',                             '{view}',                             '{}'),
    ('coverage_values',    '{view,update}',                              '{view}',                                     '{}',                                 '{}',                                 '{view}',                             '{}'),
    ('obligation',         '{view,create,update,complete}',              '{view,create,update,complete}',              '{view,create,update,complete}',      '{view,complete}',                    '{view}',                             '{}'),
    ('service_record',     '{view,create,update,complete}',              '{view,create,update,complete}',              '{view,create,update,complete}',      '{view,create,update,complete}',      '{view}',                             '{}'),
    ('service_values',     '{view,update}',                              '{view,update}',                              '{view,update}',                      '{}',                                 '{view}',                             '{}'),
    ('location_hierarchy', '{view,manage}',                              '{view,manage}',                              '{view}',                             '{view}',                             '{view}',                             '{view}'),
    ('category_config',    '{view,manage}',                              '{view}',                                     '{view}',                             '{view}',                             '{view}',                             '{view}'),
    ('excel_import',       '{run,review,commit}',                        '{run,review,commit}',                        '{run,review}',                       '{}',                                 '{}',                                 '{}'),
    ('import_undo',        '{undo}',                                     '{undo}',                                     '{}',                                 '{}',                                 '{}',                                 '{}'),
    ('users_security',     '{view,manage}',                              '{}',                                         '{}',                                 '{}',                                 '{view}',                             '{}'),
    ('api_keys',           '{view,manage}',                              '{}',                                         '{}',                                 '{}',                                 '{view}',                             '{}'),
    ('audit_log',          '{view}',                                     '{view}',                                     '{}',                                 '{}',                                 '{view}',                             '{}'),
    ('tenant_settings',    '{view,manage}',                              '{view}',                                     '{}',                                 '{}',                                 '{view}',                             '{}'),
    ('ai_usage',           '{view,manage}',                              '{view}',                                     '{}',                                 '{}',                                 '{view}',                             '{}'),
    ('insights_query',     '{ask}',                                      '{ask}',                                      '{ask}',                              '{}',                                 '{}',                                 '{}'),
    ('insights_widget',    '{save,share}',                               '{save,share}',                               '{save}',                             '{}',                                 '{}',                                 '{}'),
    ('ticket',             '{view,create,work,manage}',                  '{view,create,work,manage}',                  '{view,create,work,manage}',          '{view,create,work}',                 '{view}',                             '{view,create}'),
    ('ticket_config',      '{view,manage}',                              '{view,manage}',                              '{view}',                             '{}',                                 '{view}',                             '{}')
  ),
  starter (code, name, description) as (values
    ('tenant_admin',  'Tenant Admin',  'Users, security and tenant settings, plus full data access'),
    ('plant_manager', 'Plant Manager', 'Runs the asset register, vendors, contracts and imports for the plant'),
    ('planner',       'Planner',       'Plans maintenance: obligations, service records and contracts'),
    ('technician',    'Technician',    'Does the work: completes obligations and logs service records'),
    ('auditor',       'Auditor',       'Read-only everywhere it has access'),
    ('reporter',      'Reporter',      'Reports problems: sees assets and tickets, and raises tickets')
  ),
  -- Idempotent: a template already used in this tenant (even if since edited or soft-deleted) is skipped.
  new_group as (
    insert into public.security_group (tenant_id, code, name, template_code, description)
    select p_tenant_id, s.code, s.name, 'starter.' || s.code, s.description
    from starter s
    where not exists (select 1 from public.security_group g
                      where g.tenant_id = p_tenant_id and g.template_code = 'starter.' || s.code)
    returning id, code
  )
  insert into public.group_domain_policy (tenant_id, security_group_id, domain_operation_id)
  select p_tenant_id, ng.id, o.id
  from new_group ng
  cross join grid
  join public.security_domain d  on d.code = grid.domain_code
  join public.domain_operation o on o.security_domain_id = d.id
  -- The grid column named after the group holds its operations for that domain.
  where o.code in (select jsonb_array_elements_text(to_jsonb(grid) -> ng.code));
$$;
revoke all on function private.seed_starter_groups(uuid) from public, anon, authenticated;

-- Backfill tenants that already have starter groups: first the two rows into their live groups (as 5.2;
-- the policy triggers rebuild each member's permissions), then the seed adds Reporter, which they lack.
insert into public.group_domain_policy (tenant_id, security_group_id, domain_operation_id)
select g.tenant_id, g.id, o.id
from (values ('starter.tenant_admin',  'ticket',        '{view,create,work,manage}'::text[]),
             ('starter.plant_manager', 'ticket',        '{view,create,work,manage}'),
             ('starter.planner',       'ticket',        '{view,create,work,manage}'),
             ('starter.technician',    'ticket',        '{view,create,work}'),
             ('starter.auditor',       'ticket',        '{view}'),
             ('starter.tenant_admin',  'ticket_config', '{view,manage}'),
             ('starter.plant_manager', 'ticket_config', '{view,manage}'),
             ('starter.planner',       'ticket_config', '{view}'),
             ('starter.auditor',       'ticket_config', '{view}')) as v (template_code, domain_code, ops)
join public.security_group g on g.template_code = v.template_code and g.deleted_at is null
join public.security_domain d on d.code = v.domain_code
join public.domain_operation o on o.security_domain_id = d.id and o.code = any (v.ops)
where not exists (select 1 from public.group_domain_policy p
                  where p.security_group_id = g.id and p.domain_operation_id = o.id);

select private.seed_starter_groups(g.tenant_id)
from (select distinct tenant_id from public.security_group where template_code like 'starter.%') g;

-- A group is deactivated, never deleted, so users get no grant on its deleted_at.
-- 12.7 adds the "used by a rule or the default" check to deactivation; there are no rules yet.
create table public.assignment_group (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null references public.tenant (id),
  name       text not null check (length(btrim(name)) between 1 and 80 and length(name) <= 80),
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid null references public.user_profile (id),
  updated_by uuid null references public.user_profile (id),
  deleted_at timestamptz null,
  unique (tenant_id, id)
);
create unique index assignment_group_name_uq on public.assignment_group (tenant_id, lower(name)) where deleted_at is null;

-- One live row per person per group; at most one live lead and one live backup.
create table public.assignment_group_member (
  id                  uuid primary key default gen_random_uuid(),
  tenant_id           uuid not null references public.tenant (id),
  assignment_group_id uuid not null,
  user_id             uuid not null,
  role                text not null check (role in ('lead', 'backup', 'member')),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  created_by          uuid null references public.user_profile (id),
  updated_by          uuid null references public.user_profile (id),
  deleted_at          timestamptz null,
  unique (tenant_id, id),
  foreign key (tenant_id, assignment_group_id) references public.assignment_group (tenant_id, id),
  foreign key (tenant_id, user_id) references public.tenant_membership (tenant_id, user_id)
);
create unique index assignment_group_member_person_uq on public.assignment_group_member (tenant_id, assignment_group_id, user_id)
  where deleted_at is null;
create unique index assignment_group_member_lead_uq on public.assignment_group_member (tenant_id, assignment_group_id)
  where role = 'lead' and deleted_at is null;
create unique index assignment_group_member_backup_uq on public.assignment_group_member (tenant_id, assignment_group_id)
  where role = 'backup' and deleted_at is null;
create index assignment_group_member_user_idx on public.assignment_group_member (tenant_id, user_id) where deleted_at is null;

create trigger check_soft_delete before update of deleted_at on public.assignment_group
  for each row execute function private.check_soft_delete('ticket_config', 'manage');
create trigger set_updated_at before update on public.assignment_group
  for each row execute function private.set_updated_at();
create trigger audit after insert or update or delete on public.assignment_group
  for each row execute function private.audit_row('data');
create trigger check_soft_delete before update of deleted_at on public.assignment_group_member
  for each row execute function private.check_soft_delete('ticket_config', 'manage');
create trigger set_updated_at before update on public.assignment_group_member
  for each row execute function private.set_updated_at();
create trigger audit after insert or update or delete on public.assignment_group_member
  for each row execute function private.audit_row('data');

-- RLS, 1.4 pattern. Read needs ticket.view or ticket_config.view: the ticket page names the group and its people.
alter table public.assignment_group enable row level security;
create policy assignment_group_select on public.assignment_group
  for select to authenticated
  using (tenant_id = (select private.current_tenant_id())
         and ((select private.has_permission('ticket', 'view')) or (select private.has_permission('ticket_config', 'view'))));
create policy assignment_group_insert on public.assignment_group
  for insert to authenticated
  with check (tenant_id = (select private.current_tenant_id())
              and (select private.has_permission('ticket_config', 'manage'))
              and (select private.tenant_can_write()));
create policy assignment_group_update on public.assignment_group
  for update to authenticated
  using (tenant_id = (select private.current_tenant_id())
         and (select private.has_permission('ticket_config', 'manage'))
         and (select private.tenant_can_write()))
  with check (tenant_id = (select private.current_tenant_id())
              and (select private.has_permission('ticket_config', 'manage'))
              and (select private.tenant_can_write()));

alter table public.assignment_group_member enable row level security;
create policy assignment_group_member_select on public.assignment_group_member
  for select to authenticated
  using (tenant_id = (select private.current_tenant_id())
         and ((select private.has_permission('ticket', 'view')) or (select private.has_permission('ticket_config', 'view'))));
create policy assignment_group_member_insert on public.assignment_group_member
  for insert to authenticated
  with check (tenant_id = (select private.current_tenant_id())
              and (select private.has_permission('ticket_config', 'manage'))
              and (select private.tenant_can_write()));
create policy assignment_group_member_update on public.assignment_group_member
  for update to authenticated
  using (tenant_id = (select private.current_tenant_id())
         and (select private.has_permission('ticket_config', 'manage'))
         and (select private.tenant_can_write()))
  with check (tenant_id = (select private.current_tenant_id())
              and (select private.has_permission('ticket_config', 'manage'))
              and (select private.tenant_can_write()));

-- Column grants: tenant_id, a member's group, person and role never change after insert (a new role is a new row).
revoke all on public.assignment_group, public.assignment_group_member from anon, authenticated;
grant select on public.assignment_group, public.assignment_group_member to authenticated;
grant insert (id, tenant_id, name, is_active, created_by, updated_by) on public.assignment_group to authenticated;
grant update (name, is_active, updated_by) on public.assignment_group to authenticated;
grant insert (id, tenant_id, assignment_group_id, user_id, role, created_by, updated_by)
  on public.assignment_group_member to authenticated;
grant update (updated_by, deleted_at) on public.assignment_group_member to authenticated;

-- The member picker: active people who hold ticket.work now, whatever their scope (each ticket action checks
-- scope itself). user_profile is own-row only, so this is a definer that gives ids and names to
-- ticket_config.manage and nothing to anyone else. Integration users are not people (9.2 A12).
create function public.ticket_people()
returns table (user_id uuid, display_name text)
language sql stable security definer set search_path = '' as $$
  select m.user_id, p.display_name
  from public.tenant_membership m
  join public.user_profile p on p.id = m.user_id and p.kind = 'person'
  where m.tenant_id = (select private.current_tenant_id()) and m.status = 'active' and m.deleted_at is null
    and (select private.has_permission('ticket_config', 'manage'))
    and exists (select 1
                from private.user_effective_permission uep
                join public.domain_operation o on o.id = uep.domain_operation_id and o.code = 'work'
                join public.security_domain d  on d.id = o.security_domain_id and d.code = 'ticket'
                where uep.tenant_id = m.tenant_id and uep.user_id = m.user_id
                  and uep.effective_from <= now() and (uep.effective_to is null or uep.effective_to > now()))
  order by p.display_name, m.user_id;
$$;
revoke all on function public.ticket_people() from public, anon;
grant execute on function public.ticket_people() to authenticated;

-- Live members with names for the screen. Invoker, so the RLS above decides. A null name has left the company.
create function public.assignment_group_people()
returns table (assignment_group_id uuid, user_id uuid, role text, display_name text)
language sql stable set search_path = '' as $$
  select m.assignment_group_id, m.user_id, m.role, private.member_name(m.user_id)
  from public.assignment_group_member m
  where m.deleted_at is null
  order by 4, 2;
$$;
revoke all on function public.assignment_group_people() from public, anon;
grant execute on function public.assignment_group_people() to authenticated;

-- "Save group": name, active, lead, backup and members in one transaction, so a swap of lead and backup never
-- leaves a half-saved group. Invoker, so the policies above still decide; the check up front only turns RLS's
-- silent no-op into an error (as 6.3 set_group_policies). p_id null makes a new group. Unchanged rows stay.
create function public.save_assignment_group(
  p_name text, p_is_active boolean, p_members uuid[],
  p_id uuid default null, p_lead uuid default null, p_backup uuid default null)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare
  v_tenant uuid := private.current_tenant_id();
  v_id     uuid;
begin
  if not (private.has_permission('ticket_config', 'manage') and private.tenant_can_write()) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if p_id is null then
    insert into public.assignment_group (tenant_id, name, is_active)
    values (v_tenant, btrim(p_name), p_is_active) returning id into v_id;
  else
    -- Locks the group, so two saves at once run one after the other.
    update public.assignment_group set name = btrim(p_name), is_active = p_is_active
    where id = p_id and tenant_id = v_tenant and deleted_at is null returning id into v_id;
    if v_id is null then
      raise exception 'assignment group not found' using errcode = 'P0002';
    end if;
  end if;

  update public.assignment_group_member m set deleted_at = now()
  where m.assignment_group_id = v_id and m.deleted_at is null
    and (case m.role when 'lead'   then m.user_id is not distinct from p_lead
                     when 'backup' then m.user_id is not distinct from p_backup
                     else m.user_id = any (p_members) end) is not true;
  -- One person named twice breaks assignment_group_member_person_uq.
  insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role)
  select v_tenant, v_id, w.user_id, w.role
  from (select p_lead, 'lead' union all select p_backup, 'backup'
        union all select distinct u, 'member' from unnest(p_members) u) w (user_id, role)
  where w.user_id is not null
    and not exists (select 1 from public.assignment_group_member m
                    where m.assignment_group_id = v_id and m.user_id = w.user_id and m.role = w.role and m.deleted_at is null);
  return v_id;
end;
$$;
revoke all on function public.save_assignment_group(text, boolean, uuid[], uuid, uuid, uuid) from public, anon;
grant execute on function public.save_assignment_group(text, boolean, uuid[], uuid, uuid, uuid) to authenticated;
