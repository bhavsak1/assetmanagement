-- Story 12.7: ticket rules, the default group, and the group a new ticket gets (docs/data-model-goal12.md §4.4).
-- Uses the seed: tenant A (...0a, active) and B (...0b, read_only) with one user per starter group
-- (...<a|b>000<n>: 1 admin, 2 plant manager, 3 planner, 4 technician, 5 auditor, 6 reporter), a1 with no groups.
begin;
select plan(125);

-- ---------------------------------------------------------------- Fixtures, as postgres.
-- Rules left over in a local database would win over the ones below.
delete from public.ticket_rule;
delete from public.ticket_setting;
insert into public.location (id, tenant_id, parent_id, name) values
  ('00000000-0000-0000-0000-0000000127e1', '00000000-0000-0000-0000-00000000000a', null, 'T127 Pune'),
  ('00000000-0000-0000-0000-0000000127e2', '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000127e1', 'T127 Plant 1'),
  ('00000000-0000-0000-0000-0000000127e3', '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000127e2', 'T127 Line 1'),
  ('00000000-0000-0000-0000-0000000127e4', '00000000-0000-0000-0000-00000000000a', null, 'T127 Nashik');
insert into public.asset_category (id, tenant_id, parent_id, name) values
  ('00000000-0000-0000-0000-0000000127c1', '00000000-0000-0000-0000-00000000000a', null, 'T127 Utilities'),
  ('00000000-0000-0000-0000-0000000127c2', '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000127c1', 'T127 Compressors'),
  ('00000000-0000-0000-0000-0000000127c3', '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000127c2', 'T127 Screw compressors'),
  ('00000000-0000-0000-0000-0000000127c4', '00000000-0000-0000-0000-00000000000a', null, 'T127 IT'),
  ('00000000-0000-0000-0000-0000000127cb', '00000000-0000-0000-0000-00000000000b', null, 'T127 B');
-- a1: two levels down in both trees. a2: the same kind in Nashik. a3: IT in Pune. a4: no location, no criticality.
insert into public.asset (id, tenant_id, tag, name, category_id, location_id, criticality) values
  ('00000000-0000-0000-0000-0000000127a1', '00000000-0000-0000-0000-00000000000a', 'T127-1', 'Pune compressor',   '00000000-0000-0000-0000-0000000127c3', '00000000-0000-0000-0000-0000000127e3', 'A'),
  ('00000000-0000-0000-0000-0000000127a2', '00000000-0000-0000-0000-00000000000a', 'T127-2', 'Nashik compressor', '00000000-0000-0000-0000-0000000127c3', '00000000-0000-0000-0000-0000000127e4', 'B'),
  ('00000000-0000-0000-0000-0000000127a3', '00000000-0000-0000-0000-00000000000a', 'T127-3', 'Pune server',       '00000000-0000-0000-0000-0000000127c4', '00000000-0000-0000-0000-0000000127e1', 'A'),
  ('00000000-0000-0000-0000-0000000127a4', '00000000-0000-0000-0000-00000000000a', 'T127-4', 'Spare compressor',  '00000000-0000-0000-0000-0000000127c1', null, null);
insert into public.obligation (id, tenant_id, asset_id, name, obligation_type, interval_count, interval_unit, anchor, first_due_date)
select ('00000000-0000-0000-0000-0000000127d' || n)::uuid, '00000000-0000-0000-0000-00000000000a', ('00000000-0000-0000-0000-0000000127a' || a)::uuid,
       'T127 service ' || n, k, 3, 'month', 'completion', current_date + 30
from (values (1, 1, 'service'), (2, 1, 'calibration'), (3, 2, 'service'), (4, 3, 'inspection'), (5, 4, 'service')) v (n, a, k);
insert into public.assignment_group (id, tenant_id, name, is_active) values
  ('00000000-0000-0000-0000-000000012711', '00000000-0000-0000-0000-00000000000a', 'T127 Mechanical', true),
  ('00000000-0000-0000-0000-000000012712', '00000000-0000-0000-0000-00000000000a', 'T127 Electrical', true),
  ('00000000-0000-0000-0000-000000012713', '00000000-0000-0000-0000-00000000000a', 'T127 Closed', false),
  ('00000000-0000-0000-0000-00000001271b', '00000000-0000-0000-0000-00000000000b', 'T127 B group', true);

-- Short names: groups mech, elec, closed; n the last digits of an id above.
create function pg_temp.grp(p text) returns uuid language sql immutable as $$
  select ('00000000-0000-0000-0000-00000001271' || case p when 'mech' then '1' when 'elec' then '2' when 'closed' then '3' else 'b' end)::uuid $$;
create function pg_temp.id(p text) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000000127' || p)::uuid $$;
create function pg_temp.act(p_n int) returns void language sql as $$
  select tests.act_as(('00000000-0000-0000-0000-0000000a000' || p_n)::uuid, '00000000-0000-0000-0000-00000000000a') $$;
create temp table rule (name text, id uuid);
grant all on rule to authenticated;
create function pg_temp.r(p text) returns uuid language sql stable as $$ select id from rule where name = p $$;
create function pg_temp.order_now() returns text language sql stable as $$
  select string_agg(n.name, ' ' order by r.sort_order) from public.ticket_rule r join rule n on n.id = r.id where r.deleted_at is null $$;

-- ---------------------------------------------------------------- 1. Permission steps.
select tests.act_as('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000000a');
select throws_ok($$select public.save_ticket_rule(pg_temp.grp('mech'), true)$$, '42501', null, 'no grant: cannot save a rule');
select throws_ok($$select public.save_ticket_default(7)$$, '42501', null, 'no grant: cannot save the default');
select is(public.count_rule_services(), null, 'no grant: no count');
reset role;
insert into public.ticket_rule (id, tenant_id, sort_order, assignment_group_id)
  values ('00000000-0000-0000-0000-0000000127f0', '00000000-0000-0000-0000-00000000000a', 1, pg_temp.grp('mech'));
insert into public.ticket_setting (tenant_id, default_group_id) values ('00000000-0000-0000-0000-00000000000a', pg_temp.grp('elec'));
select tests.act_as('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000000a');
select is((select count(*)::int from public.ticket_rule), 0, 'no grant: no rules');
select is((select count(*)::int from public.ticket_setting), 0, 'no grant: no default');

reset role;
select tests.grant('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a1', 'ticket');
select tests.act_as('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000000a');
select is((select count(*)::int from public.ticket_rule) + (select count(*)::int from public.ticket_setting), 0, 'every ticket right: still no rules');

reset role;
select tests.grant('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a1', 'ticket_config', '{view}');
select tests.act_as('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000000a');
select is((select count(*)::int from public.ticket_rule), 1, 'view reads the rules');
select is((select count(*)::int from public.ticket_setting), 1, 'view reads the default');
select is(public.count_rule_services(), null, 'view without the right to see services: no count, not 0');
select throws_ok($$select public.save_ticket_rule(pg_temp.grp('mech'), true)$$, '42501', null, 'view cannot save a rule');
select throws_ok($$select public.save_ticket_default(7)$$, '42501', null, 'view cannot save the default');
select throws_ok($$select public.swap_ticket_rules(pg_temp.id('f0'), pg_temp.id('f0'))$$, '42501', null, 'view cannot reorder');
select throws_ok($$insert into public.ticket_rule (tenant_id, sort_order, assignment_group_id) values ('00000000-0000-0000-0000-00000000000a', 9, pg_temp.grp('mech'))$$,
                 '42501', null, 'view cannot insert directly');
select is_empty($$update public.ticket_rule set is_active = false returning 1$$, 'view cannot update directly');
select is_empty($$update public.ticket_rule set deleted_at = now() returning 1$$, 'view cannot delete');
select is_empty($$update public.ticket_setting set default_lead_days = 1 returning 1$$, 'view cannot change the default directly');

reset role;
select tests.grant('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a1', 'ticket_config', '{manage}');
select tests.act_as('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000000a');
select lives_ok($$select public.save_ticket_rule(pg_temp.grp('elec'), true, pg_temp.id('f0'))$$, 'manage edits a rule');
select lives_ok($$select public.save_ticket_default(9, pg_temp.grp('mech'))$$, 'manage changes the default');
select is((select default_lead_days::int from public.ticket_setting), 9, 'one default row per company, updated');
select isnt_empty($$update public.ticket_rule set deleted_at = now() returning 1$$, 'manage deletes a rule');
select throws_ok($$delete from public.ticket_rule$$, '42501', null, 'a rule is never hard deleted');
select throws_ok($$delete from public.ticket_setting$$, '42501', null, 'the default is never hard deleted');
select throws_ok($$update public.ticket_setting set deleted_at = now()$$, '42501', null, 'the default cannot be deleted');
select throws_ok($$select public.save_ticket_rule(pg_temp.grp('elec'), true, pg_temp.id('f0'))$$, 'P0002', null, 'a deleted rule is not found');

-- L1 by starter group: Admin and Plant Manager change, Planner and Auditor look, Technician and Reporter see nothing.
create function pg_temp.may(p_n int) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.act(p_n);
  v := (select count(*) from public.ticket_setting)::text;
  begin
    perform public.save_ticket_default(7);
    return 'change';
  exception when insufficient_privilege then return case v when '0' then 'nothing' else 'look' end;
  end;
end;
$$;
select is(pg_temp.may(1), 'change', 'Tenant Admin changes the rules');
select is(pg_temp.may(2), 'change', 'Plant Manager changes the rules');
select is(pg_temp.may(3), 'look', 'Planner looks');
select is(pg_temp.may(4), 'nothing', 'Technician sees nothing');
select is(pg_temp.may(5), 'look', 'Auditor looks');
select is(pg_temp.may(6), 'nothing', 'Reporter sees nothing');

-- Read-only company.
reset role;
insert into public.ticket_rule (id, tenant_id, sort_order, assignment_group_id)
  values ('00000000-0000-0000-0000-0000000127fb', '00000000-0000-0000-0000-00000000000b', 1, pg_temp.grp('b'));
select tests.act_as('00000000-0000-0000-0000-0000000b0001', '00000000-0000-0000-0000-00000000000b');
select is((select count(*)::int from public.ticket_rule), 1, 'read-only company still reads');
select throws_ok($$select public.save_ticket_rule(pg_temp.grp('b'), true)$$, '42501', null, 'read-only company cannot save a rule');
select throws_ok($$select public.save_ticket_default(7)$$, '42501', null, 'read-only company cannot save the default');
select throws_ok($$select public.swap_ticket_rules(pg_temp.id('fb'), pg_temp.id('fb'))$$, '42501', null, 'read-only company cannot reorder');
select is_empty($$update public.ticket_rule set deleted_at = now() returning 1$$, 'read-only company cannot delete');

-- ---------------------------------------------------------------- 2. What a rule may hold.
reset role;
delete from public.ticket_rule;
delete from public.ticket_setting;
select pg_temp.act(1);
select throws_ok($$select public.save_ticket_rule(pg_temp.grp('mech'), true, p_ticket_type => 'breakdown', p_lead_days => 5)$$, '23514', null, 'days are for planned tickets');
select throws_ok($$select public.save_ticket_rule(pg_temp.grp('mech'), true, p_ticket_type => 'request', p_obligation_type => 'service')$$, '23514', null, 'so is the service type');
select throws_ok($$select public.save_ticket_rule(pg_temp.grp('mech'), true, p_lead_days => 366)$$, '23514', null, 'at most 365 days');
select throws_ok($$select public.save_ticket_default(-1)$$, '23514', null, 'no days below 0');
select throws_ok($$select public.save_ticket_rule(pg_temp.grp('b'), true)$$, '23514', null, 'another company''s group is refused');
select throws_ok($$select public.save_ticket_rule(pg_temp.grp('b'), false)$$, '23503', null, 'also on a switched-off rule');
select throws_ok($$select public.save_ticket_default(7, pg_temp.grp('b'))$$, '23514', null, 'and as the default');
select throws_ok($$select public.save_ticket_rule(pg_temp.grp('mech'), true, p_category_id => pg_temp.id('cb'))$$, '23503', null, 'another company''s category is refused');
select throws_ok($$select public.save_ticket_rule(pg_temp.grp('mech'), true, pg_temp.id('fb'))$$, 'P0002', null, 'another company''s rule is not found');

-- ---------------------------------------------------------------- 3. Matching.
-- Which rule a ticket gets: the name of the rule, 'default', or 'none'.
reset role;
create function pg_temp.match(p_type text, p_asset text, p_service text default null) returns text language sql stable as $$
  select coalesce((select n.name from rule n where n.id = m.rule_id), case when m.assignment_group_id is null then 'none' else 'default' end)
  from private.match_ticket_rule('00000000-0000-0000-0000-00000000000a', p_type, pg_temp.id(p_asset), p_service) m $$;
select is(pg_temp.match('breakdown', 'a1'), 'none', 'no rule and no default: no group');
select results_eq($$select * from private.match_ticket_rule('00000000-0000-0000-0000-00000000000a', 'planned', pg_temp.id('a1'), 'service')$$,
                  $$values (null::uuid, null::uuid, 7)$$, 'and still one row, with 7 days');

-- Each condition alone: made, tried on assets that fit and that do not, removed.
create function pg_temp.fits(p_rule jsonb) returns text language plpgsql as $$
declare v text;
begin
  insert into public.ticket_rule (id, tenant_id, sort_order, assignment_group_id, ticket_type, category_id, location_id, criticality, obligation_type, is_active)
  select pg_temp.id('ff'), '00000000-0000-0000-0000-00000000000a', 1, pg_temp.grp('mech'), p_rule ->> 'type', pg_temp.id(p_rule ->> 'cat'),
         pg_temp.id(p_rule ->> 'loc'), p_rule ->> 'crit', p_rule ->> 'service', coalesce((p_rule ->> 'on')::boolean, true);
  select string_agg(x.t || ':' || x.a, ' ' order by x.n) into v
  from (values (1, 'breakdown', 'a1', null), (2, 'breakdown', 'a2', null), (3, 'breakdown', 'a3', null), (4, 'breakdown', 'a4', null),
               (5, 'request', 'a1', null), (6, 'planned', 'a1', 'service')) x (n, t, a, s)
  cross join lateral private.match_ticket_rule('00000000-0000-0000-0000-00000000000a', x.t, pg_temp.id(x.a), x.s) m
  where m.rule_id is not null;
  delete from public.ticket_rule where id = pg_temp.id('ff');
  return coalesce(v, '');
end;
$$;
select is(pg_temp.fits('{}'), 'breakdown:a1 breakdown:a2 breakdown:a3 breakdown:a4 request:a1 planned:a1', 'any: everything fits');
select is(pg_temp.fits('{"on":false}'), '', 'a switched-off rule fits nothing');
select is(pg_temp.fits('{"type":"breakdown"}'), 'breakdown:a1 breakdown:a2 breakdown:a3 breakdown:a4', 'type breakdown');
select is(pg_temp.fits('{"type":"request"}'), 'request:a1', 'type request');
select is(pg_temp.fits('{"type":"planned"}'), 'planned:a1', 'type planned');
select is(pg_temp.fits('{"cat":"c1"}'), 'breakdown:a1 breakdown:a2 breakdown:a4 request:a1 planned:a1', 'a category fits itself and two levels below');
select is(pg_temp.fits('{"cat":"c3"}'), 'breakdown:a1 breakdown:a2 request:a1 planned:a1', 'a child category does not fit its parent');
select is(pg_temp.fits('{"loc":"e1"}'), 'breakdown:a1 breakdown:a3 request:a1 planned:a1', 'a location fits itself and two levels below; no location never fits');
select is(pg_temp.fits('{"loc":"e3"}'), 'breakdown:a1 request:a1 planned:a1', 'a child location does not fit its parent');
select is(pg_temp.fits('{"crit":"A"}'), 'breakdown:a1 breakdown:a3 request:a1 planned:a1', 'criticality; a blank one never fits');
select is(pg_temp.fits('{"service":"service"}'), 'planned:a1', 'a service type fits planned tickets only, also with type any');
select is(pg_temp.fits('{"service":"calibration"}'), '', 'another service type does not fit');
select is(pg_temp.fits('{"type":"breakdown","cat":"c2","loc":"e1","crit":"A"}'), 'breakdown:a1', 'every condition must fit');
select is(pg_temp.fits('{"type":"breakdown","cat":"c2","loc":"e4","crit":"A"}'), '', 'one that does not is enough');

-- Order, days and the default.
select pg_temp.act(1);
insert into rule select 'pune', public.save_ticket_rule(pg_temp.grp('mech'), true, p_location_id => pg_temp.id('e1'), p_lead_days => 10);
insert into rule select 'comp', public.save_ticket_rule(pg_temp.grp('elec'), true, p_category_id => pg_temp.id('c2'));
insert into rule select 'late', public.save_ticket_rule(pg_temp.grp('elec'), true, p_location_id => pg_temp.id('e1'));
select is(pg_temp.order_now(), 'pune comp late', 'a new rule goes last');
reset role;
select is(pg_temp.match('breakdown', 'a1'), 'pune', 'two fit: the first wins');
select is(pg_temp.match('breakdown', 'a2'), 'comp', 'the first does not fit: the second');
select is(pg_temp.match('breakdown', 'a4'), 'none', 'none fits and no default');
select pg_temp.act(1);
select public.save_ticket_default(21, pg_temp.grp('elec'));
reset role;
select is(pg_temp.match('breakdown', 'a4'), 'default', 'none fits: the default');
select results_eq($$select lead_days from private.match_ticket_rule('00000000-0000-0000-0000-00000000000a', 'planned', pg_temp.id('a1'), 'service')
                    union all select lead_days from private.match_ticket_rule('00000000-0000-0000-0000-00000000000a', 'planned', pg_temp.id('a2'), 'service')$$,
                  'values (10), (21)', 'a rule''s own days, or the default days');

-- ---------------------------------------------------------------- 4. Reordering.
select pg_temp.act(2);
select lives_ok($$select public.swap_ticket_rules(pg_temp.r('pune'), pg_temp.r('comp'))$$, 'Plant Manager moves a rule');
select is(pg_temp.order_now(), 'comp pune late', 'the two changed places');
select throws_ok($$select public.swap_ticket_rules(pg_temp.r('pune'), pg_temp.r('comp'))$$, '22023', null, 'the same click from an old list is refused');
select throws_ok($$select public.swap_ticket_rules(pg_temp.r('comp'), pg_temp.r('late'))$$, '22023', null, 'two rules that are not next to each other are refused');
select throws_ok($$select public.swap_ticket_rules(pg_temp.r('late'), pg_temp.id('fb'))$$, '22023', null, 'another company''s rule is refused');
select is(pg_temp.order_now(), 'comp pune late', 'and nothing moved');
select lives_ok($$select public.save_ticket_rule(pg_temp.grp('elec'), true, pg_temp.r('comp'), p_category_id => pg_temp.id('c2'), p_criticality => 'A')$$, 'an edit');
select is(pg_temp.order_now(), 'comp pune late', 'keeps the place');
select isnt_empty($$update public.ticket_rule set deleted_at = now() where id = pg_temp.r('pune') returning 1$$, 'the middle rule is deleted');
select throws_ok($$select public.swap_ticket_rules(pg_temp.r('comp'), pg_temp.r('pune'))$$, '22023', null, 'a deleted rule does not move');
select lives_ok($$select public.swap_ticket_rules(pg_temp.r('comp'), pg_temp.r('late'))$$, 'its neighbours are next to each other now');
select is(pg_temp.order_now(), 'late comp', 'and change places');
select throws_ok($$update public.ticket_rule set sort_order = 3 where deleted_at is null$$, '23P01', null, 'two live rules never share a place');

-- ---------------------------------------------------------------- 5. Raising as a Reporter (the review point).
reset role;
delete from public.ticket_rule;
delete from public.ticket_setting;
delete from rule;
select pg_temp.act(1);
insert into rule select 'review', public.save_ticket_rule(pg_temp.grp('mech'), true, p_ticket_type => 'breakdown',
  p_category_id => pg_temp.id('c2'), p_location_id => pg_temp.id('e1'));
create temp table made (name text, id uuid);
grant all on made to authenticated;
create function pg_temp.raised(p text) returns text language sql stable as $$
  select g.name from public.ticket t left join public.assignment_group g on g.id = t.assignment_group_id
  where t.id = (select id from made where name = p) $$;
select pg_temp.act(6);
insert into made select 'fits', public.raise_ticket(pg_temp.id('a1'), 'breakdown', 'T127 noise');
insert into made select 'request', public.raise_ticket(pg_temp.id('a1'), 'request', 'T127 light');
select is((select count(*)::int from public.ticket_rule), 0, 'the Reporter does not see the rules');
select is(pg_temp.raised('fits'), 'T127 Mechanical', 'a breakdown on a Pune compressor lands in the group its rule names');
select is((select status || coalesce(assignee_user_id::text, '') from public.ticket where id = (select id from made where name = 'fits')), 'new', 'new, with nobody on it');
select results_eq($$select data, to_name from public.ticket_timeline((select id from made where name = 'fits'))$$,
                  $$select jsonb_build_object('to', pg_temp.grp('mech'), 'rule_id', pg_temp.r('review')), 'T127 Mechanical'$$, 'the timeline holds the group and the rule');
select is(pg_temp.raised('request'), null, 'a request fits no rule: raised, with no group');
select results_eq($$select data, to_name from public.ticket_timeline((select id from made where name = 'request'))$$,
                  $$values ('{"to": null, "rule_id": null}'::jsonb, null::text)$$, 'and the timeline says so');
reset role;
select is((select payload ->> 'rule_id' from private.outbox_event where event_type = 'ticket.opened' and aggregate_id = (select id from made where name = 'fits')),
          pg_temp.r('review')::text, 'the event names the rule');
select pg_temp.act(1);
select public.save_ticket_default(7, pg_temp.grp('elec'));
select public.save_ticket_rule(pg_temp.grp('elec'), true, pg_temp.r('review'));
select pg_temp.act(6);
insert into made select 'default', public.raise_ticket(pg_temp.id('a3'), 'request', 'T127 disk');
select is(pg_temp.raised('fits'), 'T127 Mechanical', 'a rule change leaves older tickets alone');
select is(pg_temp.raised('request'), null, 'also those with no group');
reset role;
update public.ticket_rule set is_active = false;
select pg_temp.act(6);
insert into made select 'off', public.raise_ticket(pg_temp.id('a1'), 'breakdown', 'T127 default');
select is(pg_temp.raised('off'), 'T127 Electrical', 'the rule is off: the default group');
select is((select data -> 'rule_id' from public.ticket_timeline((select id from made where name = 'off'))), 'null'::jsonb, 'with no rule named');

-- ---------------------------------------------------------------- 6. Groups in use (§4.1, L28).
select pg_temp.act(1);
select throws_ok($$select public.save_assignment_group('T127 Electrical', false, '{}', pg_temp.grp('elec'))$$, '23503', null, 'the default group cannot be switched off');
select lives_ok($$select public.save_assignment_group('T127 Electrical B', true, '{}', pg_temp.grp('elec'))$$, 'but it can be renamed');
select public.save_ticket_default(7);
select lives_ok($$select public.save_assignment_group('T127 Electrical', false, '{}', pg_temp.grp('elec'))$$, 'only a switched-off rule uses it: the group can be switched off');
select throws_ok($$select public.save_ticket_rule(pg_temp.grp('elec'), true, pg_temp.r('review'))$$, '23514', null, 'that rule cannot be switched on while its group is off');
select lives_ok($$select public.save_ticket_rule(pg_temp.grp('elec'), false, pg_temp.r('review'), p_criticality => 'B')$$, 'it can still be edited while off');
select throws_ok($$update public.ticket_rule set is_active = true$$, '23514', null, 'a direct update is refused too');
select throws_ok($$select public.save_ticket_default(7, pg_temp.grp('elec'))$$, '23514', null, 'an inactive group cannot be the default');
select lives_ok($$select public.save_ticket_rule(pg_temp.grp('mech'), true, pg_temp.r('review'))$$, 'with an active group it can');
select throws_ok($$select public.save_assignment_group('T127 Mechanical', false, '{}', pg_temp.grp('mech'))$$, '23503', null, 'and then that group is in use');
update public.ticket_rule set deleted_at = now();
select lives_ok($$select public.save_assignment_group('T127 Mechanical', false, '{}', pg_temp.grp('mech'))$$, 'a deleted rule does not hold a group');

-- ---------------------------------------------------------------- 7. The count.
select is(public.count_rule_services(p_category_id => pg_temp.id('c1')), 4, 'a category counts its children');
select is(public.count_rule_services(p_category_id => pg_temp.id('c1'), p_location_id => pg_temp.id('e1')), 2, 'a location too, and both must fit');
select is(public.count_rule_services(p_category_id => pg_temp.id('c1'), p_location_id => pg_temp.id('e1'), p_obligation_type => 'calibration'), 1, 'service type');
select is(public.count_rule_services(p_category_id => pg_temp.id('c1'), p_criticality => 'B'), 1, 'criticality');
reset role;
update public.obligation set is_active = false where id = pg_temp.id('d1');
update public.asset set status = 'disposed', status_reason = 'sold',
  status_id = (select id from public.asset_status where tenant_id = '00000000-0000-0000-0000-00000000000a' and code = 'disposed')
  where id = pg_temp.id('a2');
update public.obligation set deleted_at = now() where id = pg_temp.id('d5');
insert into public.scope_profile (id, tenant_id, name) values (pg_temp.id('b1'), '00000000-0000-0000-0000-00000000000a', 'T127 Nashik');
insert into public.scope_profile_rule (tenant_id, scope_profile_id, dimension, location_id)
  values ('00000000-0000-0000-0000-00000000000a', pg_temp.id('b1'), 'location', pg_temp.id('e4'));
select pg_temp.act(1);
select is(public.count_rule_services(p_category_id => pg_temp.id('c1')), 1, 'paused, removed and disposed ones are not counted');
reset role;
update public.user_group_assignment set scope_profile_id = pg_temp.id('b1') where user_id = '00000000-0000-0000-0000-0000000a0003';
select pg_temp.act(3);
select is(public.count_rule_services(p_location_id => pg_temp.id('e1')), 0, 'someone limited to Nashik does not count Pune');

-- ---------------------------------------------------------------- 8. Who may call what, audit, other companies.
reset role;
select is((select string_agg(p.proname, ' ' order by p.proname) from pg_proc p
           where p.proname in ('match_ticket_rule', 'check_active_group', 'check_group_unused')
             and has_function_privilege('authenticated', p.oid, 'execute')), null, 'nobody calls the matching or the guards');
select is((select string_agg(p.proname, ' ' order by p.proname) from pg_proc p
           where p.proname in ('save_ticket_rule', 'swap_ticket_rules', 'save_ticket_default', 'count_rule_services')
             and (p.prosecdef or has_function_privilege('anon', p.oid, 'execute'))), null, 'the rest runs with the caller''s own rights, signed in');
select is((select count(distinct table_name)::int from public.audit_log where table_name in ('ticket_rule', 'ticket_setting')
           and actor_user_id = '00000000-0000-0000-0000-0000000a0001'), 2, 'changes are audited');

delete from public.ticket_rule;
delete from public.ticket_setting;
select * from tests.cross_tenant('public.ticket_rule', 'ticket_config',
  '{"sort_order":1,"is_active":false,"assignment_group_id":"00000000-0000-0000-0000-000000012711"}',
  '{"assignment_group_id":"00000000-0000-0000-0000-00000001271b"}');
select * from tests.cross_tenant('public.ticket_setting', 'ticket_config', '{"default_lead_days":7}');

select * from finish();
rollback;
