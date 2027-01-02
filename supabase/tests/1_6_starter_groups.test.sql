-- Story 1.6: starter groups, the permission test matrix, and the Goal 1 review point:
-- tenant A cannot see tenant B, and an Auditor cannot write anything.
-- Uses the seed: tenants A (active) and B (read_only), each with the starter groups and one user per group
-- (id ...0000000<a|b>000<n>: 1 admin, 2 plant manager, 3 planner, 4 technician, 5 auditor, 6 reporter).
-- `npm run db:report` prints this file's test names into docs/goal1-test-report.txt.
begin;
select plan(50);

-- The expected grid, kept apart from the migration on purpose: the two must agree.
-- Same as docs/data-model-goal1.md §2.7a. A domain not listed (rls_sample) is granted to no group.
create temp table expected (domain_code, tenant_admin, plant_manager, planner, technician, auditor, reporter) as values
  ('asset_core',         '{view,create,update,delete,set_tag}'::text[], '{view,create,update,delete,set_tag}'::text[], '{view,update}'::text[], '{view}'::text[], '{view}'::text[], '{view}'::text[]),
  ('asset_financials',   '{view,update}',                 '{view}',                         '{}',                             '{}',                             '{view}', '{}'),
  ('asset_lifecycle',    '{execute,reopen}',              '{execute}',                      '{}',                             '{}',                             '{}', '{}'),
  ('asset_attachment',   '{view,create,delete}',          '{view,create,delete}',           '{view,create}',                  '{view,create}',                  '{view}', '{}'),
  ('vendor_core',        '{view,create,update,delete}',   '{view,create,update}',           '{view}',                         '{view}',                         '{view}', '{}'),
  ('vendor_tax_ids',     '{view,update}',                 '{view}',                         '{}',                             '{}',                             '{view}', '{}'),
  ('coverage_contract',  '{view,create,update,delete}',   '{view,create,update}',           '{view,create,update}',           '{view}',                         '{view}', '{}'),
  ('coverage_values',    '{view,update}',                 '{view}',                         '{}',                             '{}',                             '{view}', '{}'),
  ('obligation',         '{view,create,update,complete}', '{view,create,update,complete}',  '{view,create,update,complete}',  '{view,complete}',                '{view}', '{}'),
  ('service_record',     '{view,create,update,complete}', '{view,create,update,complete}',  '{view,create,update,complete}',  '{view,create,update,complete}',  '{view}', '{}'),
  ('service_values',     '{view,update}',                 '{view,update}',                  '{view,update}',                  '{}',                             '{view}', '{}'),
  ('location_hierarchy', '{view,manage}',                 '{view,manage}',                  '{view}',                         '{view}',                         '{view}', '{view}'),
  ('category_config',    '{view,manage}',                 '{view}',                         '{view}',                         '{view}',                         '{view}', '{view}'),
  ('excel_import',       '{run,review,commit}',           '{run,review,commit}',            '{run,review}',                   '{}',                             '{}', '{}'),
  ('import_undo',        '{undo}',                        '{undo}',                         '{}',                             '{}',                             '{}', '{}'),
  ('users_security',     '{view,manage}',                 '{}',                             '{}',                             '{}',                             '{view}', '{}'),
  ('api_keys',           '{view,manage}',                 '{}',                             '{}',                             '{}',                             '{view}', '{}'),
  ('audit_log',          '{view}',                        '{view}',                         '{}',                             '{}',                             '{view}', '{}'),
  ('tenant_settings',    '{view,manage}',                 '{view}',                         '{}',                             '{}',                             '{view}', '{}'),
  ('ai_usage',           '{view,manage}',                 '{view}',                         '{}',                             '{}',                             '{view}', '{}'),
  ('insights_query',     '{ask}',                         '{ask}',                          '{ask}',                          '{}',                             '{}', '{}'),
  ('insights_widget',    '{save,share}',                  '{save,share}',                   '{save}',                         '{}',                             '{}', '{}'),
  ('ticket',             '{view,create,work,manage}',     '{view,create,work,manage}',      '{view,create,work,manage}',      '{view,create,work}',             '{view}', '{view,create}'),
  ('ticket_config',      '{view,manage}',                 '{view,manage}',                  '{view}',                         '{}',                             '{view}', '{}');

-- Every catalog operation where has_permission disagrees with the grid for this user. Empty = match.
create function pg_temp.matrix_diff(p_user uuid, p_tenant uuid, p_group text) returns text[] language plpgsql as $$
declare
  v text[];
begin
  perform tests.act_as(p_user, p_tenant);
  -- The claims stay; back to postgres only to read the catalog, which RLS limits to security admins.
  execute 'reset role';
  select coalesce(array_agg(d.code || '.' || o.code order by d.code, o.sort_order), '{}') into v
  from public.domain_operation o
  join public.security_domain d on d.id = o.security_domain_id
  left join expected e on e.domain_code = d.code
  where private.has_permission(d.code, o.code)
        is distinct from (o.code in (select jsonb_array_elements_text(to_jsonb(e) -> p_group)));
  return v;
end;
$$;

-- Public tenant_id tables, and a row count under the current role.
-- A table, not a view: a view lets the planner run count_rows on pg_class rows before the join filters.
create temp table tenant_table as
  select format('%I.%I', 'public', c.relname) as name from pg_class c
  join pg_attribute a on a.attrelid = c.oid and a.attname = 'tenant_id' and not a.attisdropped
  where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p');
grant select on tenant_table to authenticated;
create function pg_temp.count_rows(p_table text, p_where text) returns int language plpgsql as $$
declare
  n int;
begin
  execute format('select count(*) from %s where %s', p_table, p_where) into n;
  return n;
end;
$$;

-- Run as the Auditor: reads work, update, soft delete and hard delete do not. 4 tests.
create function pg_temp.read_only(p_table text) returns setof text language plpgsql as $$
begin
  return next isnt_empty(format('select 1 from %s', p_table), 'Auditor reads ' || p_table);
  return next is_empty(format('update %s set deleted_at = deleted_at returning 1', p_table), 'Auditor cannot update ' || p_table);
  return next is_empty(format('update %s set deleted_at = now() returning 1', p_table), 'Auditor cannot soft delete ' || p_table);
  return next throws_ok(format('delete from %s', p_table), '42501', null, 'Auditor cannot hard delete ' || p_table);
end;
$$;

-- Provisioning function.
select ok(not has_function_privilege('authenticated', 'private.seed_starter_groups(uuid)', 'execute'), 'users cannot run the starter group seed');
select results_eq(
  $$select t.slug, g.code, g.template_code from public.security_group g join public.tenant t on t.id = g.tenant_id
    where g.template_code like 'starter.%' order by 1, 2$$,
  $$values ('test-tenant-a', 'auditor', 'starter.auditor'), ('test-tenant-a', 'planner', 'starter.planner'),
           ('test-tenant-a', 'plant_manager', 'starter.plant_manager'), ('test-tenant-a', 'reporter', 'starter.reporter'),
           ('test-tenant-a', 'technician', 'starter.technician'),
           ('test-tenant-a', 'tenant_admin', 'starter.tenant_admin'),
           ('test-tenant-b', 'auditor', 'starter.auditor'), ('test-tenant-b', 'planner', 'starter.planner'),
           ('test-tenant-b', 'plant_manager', 'starter.plant_manager'), ('test-tenant-b', 'reporter', 'starter.reporter'),
           ('test-tenant-b', 'technician', 'starter.technician'),
           ('test-tenant-b', 'tenant_admin', 'starter.tenant_admin')$$,
  'both test tenants have the six starter groups'
);

create temp table before_rerun as
  select (select count(*) from public.security_group) as groups, (select count(*) from public.group_domain_policy) as policies;
select private.seed_starter_groups('00000000-0000-0000-0000-00000000000a');
select private.seed_starter_groups('00000000-0000-0000-0000-00000000000a');
select is((select count(*) from public.security_group), (select groups from before_rerun), 'running the seed again adds no groups');
select is((select count(*) from public.group_domain_policy), (select policies from before_rerun), 'running the seed again adds no policies');

insert into public.tenant (id, name, slug, currency_code, locale, time_zone, date_format, fiscal_year_start_month) values
  ('00000000-0000-0000-0000-00000000000c', 'TEST Tenant C', 'test-tenant-c', 'EUR', 'en-GB', 'Europe/London', 'dd/MM/yyyy', 1);
select private.seed_starter_groups('00000000-0000-0000-0000-00000000000c');
select results_eq(
  $$select g.code, count(*) from public.security_group g join public.group_domain_policy p on p.security_group_id = g.id
    where g.tenant_id = '00000000-0000-0000-0000-00000000000c' group by 1 order by 1$$,
  $$select g.code, count(*) from public.security_group g join public.group_domain_policy p on p.security_group_id = g.id
    where g.tenant_id = '00000000-0000-0000-0000-00000000000a' and g.template_code like 'starter.%' group by 1 order by 1$$,
  'a new tenant gets the same starter groups and grants'
);

-- The permission test matrix: every starter group by every catalog domain and operation, in both tenants.
select is(pg_temp.matrix_diff(('00000000-0000-0000-0000-0000000' || t || '000' || n)::uuid,
                              ('00000000-0000-0000-0000-00000000000' || t)::uuid, g),
          '{}', format('tenant %s %s: has_permission matches the matrix', upper(t), g))
from (values ('a'), ('b')) tt (t)
cross join (values (1, 'tenant_admin'), (2, 'plant_manager'), (3, 'planner'), (4, 'technician'), (5, 'auditor'), (6, 'reporter')) gg (n, g)
order by t, n;

select is_empty(
  $$select 1 from public.group_domain_policy p join public.security_group g on g.id = p.security_group_id
    join public.domain_operation o on o.id = p.domain_operation_id
    where g.template_code = 'starter.auditor' and o.code <> 'view'$$,
  'Auditor holds view operations only'
);

-- Review point 1: a user of tenant A sees no tenant B row in any public tenant_id table.
insert into public.rls_sample (tenant_id, name) values
  ('00000000-0000-0000-0000-00000000000a', 'a-row'), ('00000000-0000-0000-0000-00000000000b', 'b-row');
insert into public.asset_category (tenant_id, name) values
  ('00000000-0000-0000-0000-00000000000a', 'a-row'), ('00000000-0000-0000-0000-00000000000b', 'b-row');
insert into public.field_definition (tenant_id, entity, key, label, type, security_domain_id)
select t, 'asset', 'row_key', 'row', 'text', (select id from public.security_domain where code = 'asset_core')
from unnest(array['00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b']::uuid[]) t;
insert into public.location (tenant_id, name) values
  ('00000000-0000-0000-0000-00000000000a', 'a-site'), ('00000000-0000-0000-0000-00000000000b', 'b-site');
insert into public.asset (tenant_id, name, category_id)
select c.tenant_id, c.name, c.id from public.asset_category c where c.name in ('a-row', 'b-row');
insert into public.saved_view (tenant_id, user_id, entity, name)
select t, '00000000-0000-0000-0000-0000000000a1', 'asset', 'row'
from unnest(array['00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b']::uuid[]) t;
-- 3.6: an attachment needs its stored file first. No user claims, so the uploader check does not apply.
select set_config('request.jwt.claims', '', true);
insert into storage.objects (bucket_id, name, metadata)
select 'attachments', a.tenant_id || '/asset/' || a.id || '/' || a.id, '{"size": 1, "mimetype": "text/plain"}'
from public.asset a where a.name in ('a-row', 'b-row');
insert into public.asset_attachment (id, tenant_id, asset_id, file_name)
select a.id, a.tenant_id, a.id, 'row' from public.asset a where a.name in ('a-row', 'b-row');
insert into public.vendor (tenant_id, name) values
  ('00000000-0000-0000-0000-00000000000a', 'a-row'), ('00000000-0000-0000-0000-00000000000b', 'b-row');
insert into public.vendor_contact (tenant_id, vendor_id, name)
select v.tenant_id, v.id, 'row' from public.vendor v where v.name in ('a-row', 'b-row');
insert into public.coverage (id, tenant_id, coverage_type, vendor_id, start_date, end_date)
select v.id, v.tenant_id, 'amc', v.id, '2026-01-01', '2026-12-31' from public.vendor v where v.name in ('a-row', 'b-row');
insert into public.coverage_asset (tenant_id, coverage_id, asset_id)
select a.tenant_id, v.id, a.id from public.asset a join public.vendor v on v.tenant_id = a.tenant_id and v.name = a.name
where a.name in ('a-row', 'b-row');
insert into public.obligation (tenant_id, asset_id, name, obligation_type, interval_count, interval_unit, anchor, first_due_date)
select a.tenant_id, a.id, 'row', 'service', 3, 'month', 'completion', '2026-12-31' from public.asset a where a.name in ('a-row', 'b-row');
insert into public.service_record (tenant_id, obligation_id, asset_id, done_on, advanced)
select o.tenant_id, o.id, o.asset_id, '2026-10-01', true from public.obligation o where o.name = 'row';
-- 5.2b: a service record file, stored first like 3.6.
insert into storage.objects (bucket_id, name, metadata)
select 'attachments', r.tenant_id || '/service_record/' || r.id || '/' || r.id, '{"size": 1, "mimetype": "text/plain"}'
from public.service_record r;
insert into public.service_record_attachment (id, tenant_id, service_record_id, file_name)
select r.id, r.tenant_id, r.id, 'row' from public.service_record r;
-- 6.1: a scope profile with one location rule.
insert into public.scope_profile (id, tenant_id, name)
select l.id, l.tenant_id, 'row' from public.location l where l.name in ('a-site', 'b-site');
insert into public.scope_profile_rule (tenant_id, scope_profile_id, dimension, location_id)
select l.tenant_id, l.id, 'location', l.id from public.location l where l.name in ('a-site', 'b-site');
-- 6.4: a closed change set with one item.
insert into public.policy_change_set (id, tenant_id, status)
select id, tenant_id, 'discarded' from public.security_group where code = 'tenant_admin';
insert into public.policy_change_set_item (tenant_id, policy_change_set_id, security_group_id, operation_ids)
select tenant_id, id, id, '{}' from public.security_group where code = 'tenant_admin';
-- 8.2: a staged import batch with one row.
insert into public.import_batch (id, tenant_id, file_name, file_size, file_sha256, sheet_name, sheet_names, header_row, columns, row_count)
select id, tenant_id, 'row.xlsx', 1, repeat('a', 64), 'S', '{S}', 1, '{A}', 1 from public.security_group where code = 'tenant_admin';
insert into public.import_row (tenant_id, batch_id, row_number, cells)
select tenant_id, id, 2, '["row"]' from public.security_group where code = 'tenant_admin';
-- 8.3: a mapping template.
insert into public.import_mapping_template (tenant_id, name, headers, targets)
select tenant_id, 'row', '{a}', '{}' from public.security_group where code = 'tenant_admin';
-- 9.1: one alert per tenant, for its tenant admin (...a0001, ...b0001).
insert into public.notification (tenant_id, user_id, event_id, event_type, domain, asset_id, payload)
select tenant_id, ('00000000-0000-0000-0000-0000000' || left(name, 1) || '0001')::uuid, gen_random_uuid(),
       'obligation.overdue', 'obligation', id, '{}'
from public.asset where name in ('a-row', 'b-row');
-- 10.1: one AI call per tenant, by its tenant admin.
insert into public.ai_call (tenant_id, user_id, feature, est_micro_usd)
select id, ('00000000-0000-0000-0000-0000000' || right(id::text, 1) || '0001')::uuid, 'check', 0
from public.tenant where id in ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b');
-- 10.8: one shared widget per tenant, by its tenant admin.
insert into public.insight_widget (tenant_id, name, query, shared, created_by)
select id, 'row', '{"subject":"asset"}', true, ('00000000-0000-0000-0000-0000000' || right(id::text, 1) || '0001')::uuid
from public.tenant where id in ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b');
-- 12.2: one assignment group per tenant, led by its tenant admin.
insert into public.assignment_group (id, tenant_id, name)
select id, id, 'row' from public.tenant where id in ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b');
insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role)
select id, id, ('00000000-0000-0000-0000-0000000' || right(id::text, 1) || '0001')::uuid, 'lead'
from public.tenant where id in ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b');
-- 12.7: one rule and the default row per tenant.
delete from public.ticket_rule;
delete from public.ticket_setting;
insert into public.ticket_rule (tenant_id, sort_order, assignment_group_id)
select id, 1, id from public.tenant where id in ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b');
insert into public.ticket_setting (tenant_id)
select id from public.tenant where id in ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b');
-- 12.3: one ticket per tenant with one timeline row.
insert into public.ticket (id, tenant_id, ticket_no, ticket_type, asset_id, title, priority)
select id, tenant_id, 999999, 'request', id, 'row', 'low' from public.asset where name in ('a-row', 'b-row');
insert into public.ticket_event (tenant_id, ticket_id, asset_id, kind)
select tenant_id, id, asset_id, 'opened' from public.ticket where title = 'row';
-- 12.12: one photo on that ticket, stored first like 3.6.
insert into storage.objects (bucket_id, name, metadata)
select 'attachments', k.tenant_id || '/ticket/' || k.id || '/' || k.id, '{"size": 1, "mimetype": "image/jpeg"}'
from public.ticket k where k.title = 'row';
insert into public.ticket_attachment (id, tenant_id, ticket_id, file_name)
select k.id, k.tenant_id, k.id, 'row' from public.ticket k where k.title = 'row';
select is(array(select name from tenant_table where pg_temp.count_rows(name, $$tenant_id = '00000000-0000-0000-0000-00000000000b'$$) = 0 order by 1),
          '{}', 'every public tenant_id table holds tenant B rows to hide');
-- One test per tenant A user, each acting as that user over every table. Plain queries, so RLS decides.
select tests.act_as('00000000-0000-0000-0000-0000000a0001', '00000000-0000-0000-0000-00000000000a');
select is(array(select name from tenant_table where pg_temp.count_rows(name, $$tenant_id <> '00000000-0000-0000-0000-00000000000a'$$) > 0 order by 1),
          '{}', 'tenant A tenant_admin sees no tenant B row in any public tenant_id table');
select tests.act_as('00000000-0000-0000-0000-0000000a0002', '00000000-0000-0000-0000-00000000000a');
select is(array(select name from tenant_table where pg_temp.count_rows(name, $$tenant_id <> '00000000-0000-0000-0000-00000000000a'$$) > 0 order by 1),
          '{}', 'tenant A plant_manager sees no tenant B row in any public tenant_id table');
select tests.act_as('00000000-0000-0000-0000-0000000a0003', '00000000-0000-0000-0000-00000000000a');
select is(array(select name from tenant_table where pg_temp.count_rows(name, $$tenant_id <> '00000000-0000-0000-0000-00000000000a'$$) > 0 order by 1),
          '{}', 'tenant A planner sees no tenant B row in any public tenant_id table');
select tests.act_as('00000000-0000-0000-0000-0000000a0004', '00000000-0000-0000-0000-00000000000a');
select is(array(select name from tenant_table where pg_temp.count_rows(name, $$tenant_id <> '00000000-0000-0000-0000-00000000000a'$$) > 0 order by 1),
          '{}', 'tenant A technician sees no tenant B row in any public tenant_id table');
select tests.act_as('00000000-0000-0000-0000-0000000a0005', '00000000-0000-0000-0000-00000000000a');
select is(array(select name from tenant_table where pg_temp.count_rows(name, $$tenant_id <> '00000000-0000-0000-0000-00000000000a'$$) > 0 order by 1),
          '{}', 'tenant A auditor sees no tenant B row in any public tenant_id table');
select tests.act_as('00000000-0000-0000-0000-0000000a0006', '00000000-0000-0000-0000-00000000000a');
select is(array(select name from tenant_table where pg_temp.count_rows(name, $$tenant_id <> '00000000-0000-0000-0000-00000000000a'$$) > 0 order by 1),
          '{}', 'tenant A reporter sees no tenant B row in any public tenant_id table');
reset role;

-- Review point 2: an Auditor can read, but every insert, update and soft delete fails.
-- The 1.4 template domain is in no starter group, so give the Auditor view on it to prove reads work there too.
select tests.grant('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000a0005', 'rls_sample', '{view}');
select tests.act_as('00000000-0000-0000-0000-0000000a0005', '00000000-0000-0000-0000-00000000000a');
select * from pg_temp.read_only('public.rls_sample');
select * from pg_temp.read_only('public.security_group');
select * from pg_temp.read_only('public.group_domain_policy');
select * from pg_temp.read_only('public.user_group_assignment');
select * from pg_temp.read_only('public.tenant_membership');
select throws_ok(
  $$insert into public.rls_sample (tenant_id, name) values ('00000000-0000-0000-0000-00000000000a', 'x')$$,
  '42501', null, 'Auditor cannot insert into public.rls_sample'
);
select throws_ok(
  $$insert into public.security_group (tenant_id, code, name) values ('00000000-0000-0000-0000-00000000000a', 'x', 'x')$$,
  '42501', null, 'Auditor cannot insert into public.security_group'
);
select throws_ok(
  $$insert into public.group_domain_policy (tenant_id, security_group_id, domain_operation_id)
    select g.tenant_id, g.id, o.id from public.security_group g, public.domain_operation o
    join public.security_domain d on d.id = o.security_domain_id
    where g.code = 'auditor' and d.code = 'asset_core' and o.code = 'update'$$,
  '42501', null, 'Auditor cannot insert into public.group_domain_policy'
);
select throws_ok(
  $$insert into public.user_group_assignment (tenant_id, user_id, security_group_id)
    select g.tenant_id, '00000000-0000-0000-0000-0000000a0005', g.id from public.security_group g where g.code = 'tenant_admin'$$,
  '42501', null, 'Auditor cannot insert into public.user_group_assignment'
);
select throws_ok(
  $$insert into public.tenant_membership (tenant_id, user_id)
    values ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a2')$$,
  '42501', null, 'Auditor cannot insert into public.tenant_membership'
);

select * from finish();
rollback;
