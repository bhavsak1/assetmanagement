-- Story 12.7: ticket rules and the default group (docs/data-model-goal12.md §4.4).
-- OWNER REVIEW (CLAUDE.md §9): RLS policies and the two definer trigger functions. The matching and the change to
-- raise_ticket are in 12_7_raise_by_rule.

-- The first active rule that fits a new ticket, by sort_order, picks its group. A null condition means any.
create table public.ticket_rule (
  id                  uuid primary key default gen_random_uuid(),
  tenant_id           uuid not null references public.tenant (id),
  sort_order          integer not null,
  is_active           boolean not null default true,
  ticket_type         text null check (ticket_type in ('breakdown', 'planned', 'request')),
  category_id         uuid null,       -- with its children
  location_id         uuid null,       -- with its children
  criticality         text null check (criticality in ('A', 'B', 'C')),
  obligation_type     text null check (obligation_type in ('service', 'calibration', 'inspection', 'certificate')),
  assignment_group_id uuid not null,
  lead_days           smallint null check (lead_days between 0 and 365),  -- null: the default. Used from 12.8
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  created_by          uuid null references public.user_profile (id),
  updated_by          uuid null references public.user_profile (id),
  deleted_at          timestamptz null,
  unique (tenant_id, id),
  foreign key (tenant_id, category_id) references public.asset_category (tenant_id, id),
  foreign key (tenant_id, location_id) references public.location (tenant_id, id),
  foreign key (tenant_id, assignment_group_id) references public.assignment_group (tenant_id, id),
  constraint ticket_rule_planned_only
    check (coalesce(ticket_type, 'planned') = 'planned' or (obligation_type is null and lead_days is null)),
  -- Unique among live rules. Deferrable, so it is checked at the end of the statement and one update can swap two.
  constraint ticket_rule_order_uq exclude using btree (tenant_id with =, sort_order with =)
    where (deleted_at is null) deferrable initially immediate
);
create index ticket_rule_group_idx on public.ticket_rule (tenant_id, assignment_group_id) where deleted_at is null;

-- One row per tenant; no row means the defaults. 12.8 adds the switch and 12.10 the SLA hours.
create table public.ticket_setting (
  id                uuid primary key default gen_random_uuid(),
  tenant_id         uuid not null unique references public.tenant (id),
  default_group_id  uuid null,         -- null: a ticket that fits no rule has no group
  default_lead_days smallint not null default 7 check (default_lead_days between 0 and 365),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  created_by        uuid null references public.user_profile (id),
  updated_by        uuid null references public.user_profile (id),
  deleted_at        timestamptz null,  -- never set: no grant
  foreign key (tenant_id, default_group_id) references public.assignment_group (tenant_id, id)
);

create trigger check_soft_delete before update of deleted_at on public.ticket_rule
  for each row execute function private.check_soft_delete('ticket_config', 'manage');
create trigger set_updated_at before update on public.ticket_rule
  for each row execute function private.set_updated_at();
create trigger audit after insert or update or delete on public.ticket_rule
  for each row execute function private.audit_row('data');
create trigger check_soft_delete before update of deleted_at on public.ticket_setting
  for each row execute function private.check_soft_delete('ticket_config', 'manage');
create trigger set_updated_at before update on public.ticket_setting
  for each row execute function private.set_updated_at();
create trigger audit after insert or update or delete on public.ticket_setting
  for each row execute function private.audit_row('data');

-- §4.1: what picks a group must name an active one. A switched-off rule may keep an inactive group (L28); it is
-- checked when it is switched on. Two sides: this one, and check_group_unused below. The share lock here and the
-- row lock of the group's own update make them wait for each other, so neither can slip past.
-- Definer, so the answer does not depend on what the caller may see. tg_argv[0] is the group column.
create function private.check_active_group()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.assignment_group g
  where g.tenant_id = new.tenant_id and g.id = (to_jsonb(new) ->> tg_argv[0])::uuid and g.is_active and g.deleted_at is null
  for share;
  if not found then
    raise exception 'assignment group is inactive or not found' using errcode = '23514';
  end if;
  return new;
end;
$$;
create trigger check_active_group before insert or update of assignment_group_id, is_active, deleted_at on public.ticket_rule
  for each row when (new.is_active and new.deleted_at is null)
  execute function private.check_active_group('assignment_group_id');
create trigger check_active_group before insert or update of default_group_id on public.ticket_setting
  for each row when (new.default_group_id is not null)
  execute function private.check_active_group('default_group_id');

create function private.check_group_unused()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.ticket_rule r
             where r.tenant_id = new.tenant_id and r.assignment_group_id = new.id and r.is_active and r.deleted_at is null)
     or exists (select 1 from public.ticket_setting s where s.tenant_id = new.tenant_id and s.default_group_id = new.id) then
    raise exception 'a ticket rule or the default uses this group' using errcode = '23503';
  end if;
  return new;
end;
$$;
create trigger check_group_unused before update of is_active on public.assignment_group
  for each row when (old.is_active and not new.is_active) execute function private.check_group_unused();
revoke all on function private.check_active_group(), private.check_group_unused() from public, anon, authenticated;

-- RLS, 1.4 pattern. Read needs ticket_config.view: someone who only raises tickets does not see the rules.
alter table public.ticket_rule enable row level security;
create policy ticket_rule_select on public.ticket_rule
  for select to authenticated
  using (tenant_id = (select private.current_tenant_id()) and (select private.has_permission('ticket_config', 'view')));
create policy ticket_rule_insert on public.ticket_rule
  for insert to authenticated
  with check (tenant_id = (select private.current_tenant_id())
              and (select private.has_permission('ticket_config', 'manage'))
              and (select private.tenant_can_write()));
create policy ticket_rule_update on public.ticket_rule
  for update to authenticated
  using (tenant_id = (select private.current_tenant_id())
         and (select private.has_permission('ticket_config', 'manage'))
         and (select private.tenant_can_write()))
  with check (tenant_id = (select private.current_tenant_id())
              and (select private.has_permission('ticket_config', 'manage'))
              and (select private.tenant_can_write()));

alter table public.ticket_setting enable row level security;
create policy ticket_setting_select on public.ticket_setting
  for select to authenticated
  using (tenant_id = (select private.current_tenant_id()) and (select private.has_permission('ticket_config', 'view')));
create policy ticket_setting_insert on public.ticket_setting
  for insert to authenticated
  with check (tenant_id = (select private.current_tenant_id())
              and (select private.has_permission('ticket_config', 'manage'))
              and (select private.tenant_can_write()));
create policy ticket_setting_update on public.ticket_setting
  for update to authenticated
  using (tenant_id = (select private.current_tenant_id())
         and (select private.has_permission('ticket_config', 'manage'))
         and (select private.tenant_can_write()))
  with check (tenant_id = (select private.current_tenant_id())
              and (select private.has_permission('ticket_config', 'manage'))
              and (select private.tenant_can_write()));

revoke all on public.ticket_rule, public.ticket_setting from anon, authenticated;
grant select on public.ticket_rule, public.ticket_setting to authenticated;
grant insert (id, tenant_id, sort_order, is_active, ticket_type, category_id, location_id, criticality, obligation_type,
              assignment_group_id, lead_days, created_by, updated_by) on public.ticket_rule to authenticated;
grant update (sort_order, is_active, ticket_type, category_id, location_id, criticality, obligation_type,
              assignment_group_id, lead_days, updated_by, deleted_at) on public.ticket_rule to authenticated;
grant insert (id, tenant_id, default_group_id, default_lead_days, created_by, updated_by) on public.ticket_setting to authenticated;
grant update (default_group_id, default_lead_days, updated_by) on public.ticket_setting to authenticated;

-- The functions below are invoker, so the policies above decide. The check up front only turns RLS's silent
-- no-op into an error (as 12.2 save_assignment_group).

-- "Save rule". p_id null makes a new rule, last in the order. An edit keeps its place.
create function public.save_ticket_rule(
  p_assignment_group_id uuid, p_is_active boolean, p_id uuid default null, p_ticket_type text default null,
  p_category_id uuid default null, p_location_id uuid default null, p_criticality text default null,
  p_obligation_type text default null, p_lead_days integer default null)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare
  v_tenant uuid := private.current_tenant_id();
  v_id     uuid;
begin
  if not (private.has_permission('ticket_config', 'manage') and private.tenant_can_write()) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if p_id is null then
    -- One change of the order at a time per tenant, here and in swap_ticket_rules.
    perform pg_advisory_xact_lock(hashtextextended('ticket_rule:' || v_tenant::text, 0));
    insert into public.ticket_rule (tenant_id, sort_order, is_active, ticket_type, category_id, location_id, criticality,
                                    obligation_type, assignment_group_id, lead_days)
    values (v_tenant,
            (select coalesce(max(r.sort_order), 0) + 1 from public.ticket_rule r
             where r.tenant_id = v_tenant and r.deleted_at is null),
            p_is_active, p_ticket_type, p_category_id, p_location_id, p_criticality,
            p_obligation_type, p_assignment_group_id, p_lead_days)
    returning id into v_id;
  else
    update public.ticket_rule
    set is_active = p_is_active, ticket_type = p_ticket_type, category_id = p_category_id, location_id = p_location_id,
        criticality = p_criticality, obligation_type = p_obligation_type, assignment_group_id = p_assignment_group_id,
        lead_days = p_lead_days
    where id = p_id and tenant_id = v_tenant and deleted_at is null returning id into v_id;
    if v_id is null then
      raise exception 'ticket rule not found' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
end;
$$;

-- Up and down: two rules that are next to each other change places. The caller names both, so a click on a list
-- that someone else has reordered meanwhile is refused and never moves a rule past one the caller did not see.
create function public.swap_ticket_rules(p_upper_id uuid, p_lower_id uuid)
returns void language plpgsql security invoker set search_path = '' as $$
declare
  v_tenant uuid := private.current_tenant_id();
  v_upper  integer;
  v_lower  integer;
begin
  if not (private.has_permission('ticket_config', 'manage') and private.tenant_can_write()) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('ticket_rule:' || v_tenant::text, 0));
  select u.sort_order, l.sort_order into v_upper, v_lower
  from public.ticket_rule u
  join public.ticket_rule l on l.tenant_id = u.tenant_id and l.id = p_lower_id and l.deleted_at is null
                           and l.sort_order > u.sort_order
  where u.tenant_id = v_tenant and u.id = p_upper_id and u.deleted_at is null
    and not exists (select 1 from public.ticket_rule b
                    where b.tenant_id = v_tenant and b.deleted_at is null
                      and b.sort_order > u.sort_order and b.sort_order < l.sort_order);
  if not found then
    raise exception 'the order of the rules has changed' using errcode = '22023';
  end if;
  update public.ticket_rule set sort_order = case id when p_upper_id then v_lower else v_upper end
  where tenant_id = v_tenant and id in (p_upper_id, p_lower_id);
end;
$$;

-- The default row: the group for a ticket that fits no rule (null: none), and the days for rules without their own.
create function public.save_ticket_default(p_default_lead_days integer, p_default_group_id uuid default null)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if not (private.has_permission('ticket_config', 'manage') and private.tenant_can_write()) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  insert into public.ticket_setting (tenant_id, default_group_id, default_lead_days)
  values (private.current_tenant_id(), p_default_group_id, p_default_lead_days)
  on conflict (tenant_id) do update
    set default_group_id = excluded.default_group_id, default_lead_days = excluded.default_lead_days;
end;
$$;

-- How many live services fit these conditions now: the rule's own matches, so a rule above it may win some.
-- Live means not paused (O6: an inactive service, or an inactive, disposed or removed asset). RLS limits it to what
-- the caller may see. Null, not 0, for someone who may not see services or assets.
create function public.count_rule_services(
  p_category_id uuid default null, p_location_id uuid default null, p_criticality text default null,
  p_obligation_type text default null)
returns integer language plpgsql stable security invoker set search_path = '' as $$
declare
  v_cats uuid[] := case when p_category_id is not null then private.category_subtree_ids(p_category_id) end;
  v_locs uuid[] := case when p_location_id is not null then private.location_subtree_ids(p_location_id) end;
begin
  if not (private.has_permission('ticket_config', 'view') and private.has_permission('obligation', 'view')
          and private.has_permission('asset_core', 'view')) then
    return null;
  end if;
  return (select count(*) from public.obligation o
          join public.asset_view v on v.tenant_id = o.tenant_id and v.id = o.asset_id
          where o.deleted_at is null and o.due_state <> 'paused'
            and (p_obligation_type is null or o.obligation_type = p_obligation_type)
            and (v_cats is null or v.category_id = any (v_cats))
            and (v_locs is null or v.location_id = any (v_locs))
            and (p_criticality is null or v.criticality = p_criticality));
end;
$$;

revoke all on function public.save_ticket_rule(uuid, boolean, uuid, text, uuid, uuid, text, text, integer),
  public.swap_ticket_rules(uuid, uuid), public.save_ticket_default(integer, uuid),
  public.count_rule_services(uuid, uuid, text, text) from public, anon;
grant execute on function public.save_ticket_rule(uuid, boolean, uuid, text, uuid, uuid, text, text, integer),
  public.swap_ticket_rules(uuid, uuid), public.save_ticket_default(integer, uuid),
  public.count_rule_services(uuid, uuid, text, text) to authenticated;
