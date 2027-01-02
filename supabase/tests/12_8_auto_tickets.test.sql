-- Story 12.8: the switch, the job and "Open ticket" (docs/data-model-goal12.md §6, §11).
-- Uses the seed: tenant A (...0a, active, Asia/Kolkata) and B (...0b, read_only, America/New_York), one user per
-- starter group (...<a|b>000<n>: 1 admin, 2 plant manager, 3 planner, 4 technician, 5 auditor, 6 reporter).
-- Two sessions at once cannot run here: the PR says how that was tried by hand.
begin;
select plan(106);

-- ---------------------------------------------------------------- Fixtures, as postgres.
-- Left over in a local database, these would change what the job does.
delete from public.ticket_rule;
delete from public.ticket_setting;
insert into public.location (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000128e1', '00000000-0000-0000-0000-00000000000a', 'T128 Pune'),
  ('00000000-0000-0000-0000-0000000128e2', '00000000-0000-0000-0000-00000000000a', 'T128 Mumbai');
insert into public.asset_category (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000128c1', '00000000-0000-0000-0000-00000000000a', 'T128 Machines'),
  ('00000000-0000-0000-0000-0000000128cb', '00000000-0000-0000-0000-00000000000b', 'T128 Machines');
insert into public.asset (id, tenant_id, tag, name, category_id, location_id, criticality) values
  ('00000000-0000-0000-0000-0000000128a1', '00000000-0000-0000-0000-00000000000a', 'X128-1', 'Pune pump', '00000000-0000-0000-0000-0000000128c1', '00000000-0000-0000-0000-0000000128e1', 'A'),
  ('00000000-0000-0000-0000-0000000128a2', '00000000-0000-0000-0000-00000000000a', 'X128-2', 'Pump to retire', '00000000-0000-0000-0000-0000000128c1', '00000000-0000-0000-0000-0000000128e1', null),
  ('00000000-0000-0000-0000-0000000128ab', '00000000-0000-0000-0000-00000000000b', 'X128-B', 'B pump', '00000000-0000-0000-0000-0000000128cb', null, null);
insert into public.assignment_group (id, tenant_id, name) values
  ('00000000-0000-0000-0000-000000012811', '00000000-0000-0000-0000-00000000000a', 'T128 Mechanical'),
  ('00000000-0000-0000-0000-000000012812', '00000000-0000-0000-0000-00000000000a', 'T128 Calibration');
-- A planner who works in Mumbai only, and someone with ticket rights who may not see services.
insert into auth.users (instance_id, id, aud, role, email) values
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-000000012801', 'authenticated', 'authenticated', 't128.mumbai@example.com'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-000000012802', 'authenticated', 'authenticated', 't128.blind@example.com');
insert into public.user_profile (id, display_name, email) values
  ('00000000-0000-0000-0000-000000012801', 'T128 mumbai', 't128.mumbai@example.com'),
  ('00000000-0000-0000-0000-000000012802', 'T128 blind', 't128.blind@example.com');
insert into public.tenant_membership (tenant_id, user_id) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000012801'),
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000012802');
insert into public.scope_profile (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000128f2', '00000000-0000-0000-0000-00000000000a', 'T128 Mumbai');
insert into public.scope_profile_rule (tenant_id, scope_profile_id, dimension, location_id) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000128f2', 'location', '00000000-0000-0000-0000-0000000128e2');
insert into public.user_group_assignment (tenant_id, user_id, security_group_id, scope_profile_id)
select g.tenant_id, '00000000-0000-0000-0000-000000012801', g.id, '00000000-0000-0000-0000-0000000128f2'
from public.security_group g where g.tenant_id = '00000000-0000-0000-0000-00000000000a' and g.template_code = 'starter.planner';
select tests.grant('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000012802', 'ticket');

create function pg_temp.d(n int) returns date language sql as $$ select (now() at time zone 'Asia/Kolkata')::date + n $$;
-- A service first due on day p_due, every p_count p_unit from the last completion.
create function pg_temp.service(p_name text, p_due int, p_count int default 3, p_unit text default 'month', p_type text default 'service',
                                p_asset text default 'a1') returns uuid language sql as $$
  insert into public.obligation (tenant_id, asset_id, name, obligation_type, interval_count, interval_unit, anchor, first_due_date)
  values (('00000000-0000-0000-0000-00000000000' || case p_asset when 'ab' then 'b' else 'a' end)::uuid,
          ('00000000-0000-0000-0000-0000000128' || p_asset)::uuid, p_name, p_type, p_count, p_unit, 'completion', pg_temp.d(p_due))
  returning id $$;
create function pg_temp.ob(p text) returns uuid language sql security definer as $$ select id from public.obligation where name = p $$;
create function pg_temp.act(p_n int, p_tenant text default 'a') returns void language sql as $$
  select tests.act_as(('00000000-0000-0000-0000-0000000' || p_tenant || '000' || p_n)::uuid, ('00000000-0000-0000-0000-00000000000' || p_tenant)::uuid) $$;
-- The job as pg_cron runs it: postgres, nobody signed in. p_day: run it that many days later.
create function pg_temp.job(p_day int default 0) returns int language plpgsql as $$
begin
  reset role;
  perform set_config('request.jwt.claims', '', true);
  return private.run_ticket_job(now() + make_interval(days => p_day));
end $$;
create function pg_temp.switch(p_on boolean) returns date language plpgsql as $$
declare v date;
begin
  perform pg_temp.act(1);
  v := public.set_auto_tickets(p_on);
  reset role;
  return v;
end $$;
-- The tickets of a service, oldest first: status and due day, for example 'cancelled 5, new 95'.
create function pg_temp.tk(p_name text) returns text language sql security definer as $$
  select string_agg(k.status || ' ' || (k.obligation_due_date - pg_temp.d(0)), ', ' order by k.ticket_no)
  from public.ticket k where k.obligation_id = pg_temp.ob(p_name) $$;
create function pg_temp.kinds(p_name text) returns text language sql security definer as $$
  select string_agg(e.kind || case when e.actor_user_id is null then '(system)' else '' end, ' ' order by e.created_at)
  from public.ticket_event e join public.ticket k on k.id = e.ticket_id where k.obligation_id = pg_temp.ob(p_name) $$;
create function pg_temp.tid(p_name text) returns uuid language sql security definer as $$
  select id from public.ticket where obligation_id = pg_temp.ob(p_name) order by ticket_no desc limit 1 $$;
-- Presses "Open ticket" and keeps the result: 'new', 'again' (already open) or the error code.
create function pg_temp.press(p_name text, p_due int default null) returns text language plpgsql as $$
declare v boolean;
begin
  select already_open into v from public.open_planned_ticket(pg_temp.ob(p_name), pg_temp.d(p_due));
  return case when v then 'again' else 'new' end;
exception when others then return sqlstate;
end $$;

-- ---------------------------------------------------------------- 1. The switch.
create function pg_temp.may_switch(p_n int, p_tenant text default 'a') returns text language plpgsql as $$
begin
  perform pg_temp.act(p_n, p_tenant);
  perform public.set_auto_tickets(false);
  reset role;
  return 'y';
exception when insufficient_privilege then reset role; return 'n';
end $$;
select is((select string_agg(pg_temp.may_switch(n), '' order by n) from generate_series(1, 6) n), 'yynnnn',
          'Tenant Admin and Plant Manager switch; Planner, Technician, Auditor and Reporter do not');
select is(pg_temp.may_switch(1, 'b'), 'n', 'nobody switches in a read-only company');
select pg_temp.act(3);
select is_empty($$update public.ticket_setting set auto_create_from = '2020-01-01' returning 1$$, 'a Planner cannot change it directly');
reset role;
delete from public.ticket_setting;

select pg_temp.service('T128 near', 5);
select is(pg_temp.job(), 0, 'no settings row: nothing opens');
select is(pg_temp.switch(true), pg_temp.d(0), 'on: from the company''s own today');
update public.ticket_setting set auto_create_from = pg_temp.d(-10);
select is(pg_temp.switch(true), pg_temp.d(-10), 'on again while on: keeps its day');
select is(pg_temp.switch(false), null, 'off');
select is(pg_temp.job(), 0, 'off: nothing opens');
select pg_temp.service('T128 between', -3);
select pg_temp.switch(true);
select cmp_ok(pg_temp.job(), '>=', 1, 'on: the job opens tickets');
select is(pg_temp.tk('T128 near'), 'new 5', 'a service due in 5 days gets one');
select is(pg_temp.tk('T128 between'), null, 'off and on again: nothing for what fell overdue in between');
select is((select count(*)::int from public.audit_log where table_name = 'ticket_setting' and new_data ? 'auto_create_from'
           and actor_user_id = '00000000-0000-0000-0000-0000000a0001') > 0, true, 'the switch is audited, with who did it');

-- ---------------------------------------------------------------- 2. What opens, and when.
select is(pg_temp.job(), 0, 'run twice: nothing new');
select is(pg_temp.kinds('T128 near'), 'opened(system)', 'opened by the system, once');
select results_eq($$select title, priority, reported_by_user_id, assignment_group_id, asset_id from public.ticket where id = pg_temp.tid('T128 near')$$,
  $$values ('T128 near'::text, 'high'::text, null::uuid, null::uuid, '00000000-0000-0000-0000-0000000128a1'::uuid)$$,
  'named after the service, priority from the asset, no reporter; no rule and no default: no group');

select pg_temp.service('T128 d7', 7), pg_temp.service('T128 d8', 8), pg_temp.service('T128 today', 0), pg_temp.service('T128 yesterday', -1),
       pg_temp.service('T128 week3', 3, 1, 'week'), pg_temp.service('T128 week4', 4, 1, 'week'),
       pg_temp.service('T128 daily0', 0, 1, 'day'), pg_temp.service('T128 daily1', 1, 1, 'day');
select pg_temp.job();
select is(pg_temp.tk('T128 d7'), 'new 7', 'default lead: 7 days before');
select is(pg_temp.tk('T128 d8'), null, 'not 8 days before');
select is(pg_temp.tk('T128 today'), 'new 0', 'due today is not overdue');
select is(pg_temp.tk('T128 yesterday'), null, 'overdue when the switch went on: none');
select is(pg_temp.tk('T128 week3'), 'new 3', 'L2: a weekly service opens 3 days before');
select is(pg_temp.tk('T128 week4'), null, 'L2: and not 4');
select is(pg_temp.tk('T128 daily0'), 'new 0', 'L2: a daily service opens on its day');
select is(pg_temp.tk('T128 daily1'), null, 'L2: and not the day before');
select pg_temp.job(1);
select is(pg_temp.tk('T128 d8'), 'new 8', 'a day later the next one is close enough');
select pg_temp.service('T128 missed', 2);
select pg_temp.job(4);
select is(pg_temp.tk('T128 missed'), 'new 2', 'overdue since the switch went on, for example after a stop of the job: still opens');

-- Rules: group and days by service type.
insert into public.ticket_rule (id, tenant_id, sort_order, ticket_type, obligation_type, assignment_group_id, lead_days) values
  ('00000000-0000-0000-0000-000000012821', '00000000-0000-0000-0000-00000000000a', 1, 'planned', 'calibration', '00000000-0000-0000-0000-000000012812', 20),
  ('00000000-0000-0000-0000-000000012822', '00000000-0000-0000-0000-00000000000a', 2, 'planned', 'inspection', '00000000-0000-0000-0000-000000012812', 0);
update public.ticket_setting set default_group_id = '00000000-0000-0000-0000-000000012811', default_lead_days = 10;
select pg_temp.service('T128 cal20', 20, 3, 'month', 'calibration'), pg_temp.service('T128 cal21', 21, 3, 'month', 'calibration'),
       pg_temp.service('T128 insp1', 1, 3, 'month', 'inspection'), pg_temp.service('T128 d10', 10), pg_temp.service('T128 d11', 11),
       pg_temp.service('T128 cal month', 16, 1, 'month', 'calibration');
select pg_temp.job();
select is(pg_temp.tk('T128 cal20'), 'new 20', 'the rule''s 20 days');
select is(pg_temp.tk('T128 cal21'), null, 'and not 21');
select is(pg_temp.tk('T128 insp1'), null, 'a rule with 0 days: not the day before');
select is(pg_temp.tk('T128 d10'), 'new 10', 'the company''s default of 10 days');
select is(pg_temp.tk('T128 d11'), null, 'and not 11');
select is(pg_temp.tk('T128 cal month'), null, 'L2 limits a rule too: monthly with 20 days opens at 14 or 15');
select results_eq($$select k.assignment_group_id, e.data from public.ticket k join public.ticket_event e on e.ticket_id = k.id
                    where k.id in (pg_temp.tid('T128 cal20'), pg_temp.tid('T128 d10')) order by k.obligation_due_date desc$$,
  $$values ('00000000-0000-0000-0000-000000012812'::uuid, '{"to": "00000000-0000-0000-0000-000000012812", "rule_id": "00000000-0000-0000-0000-000000012821"}'::jsonb),
           ('00000000-0000-0000-0000-000000012811'::uuid, '{"to": "00000000-0000-0000-0000-000000012811", "rule_id": null}'::jsonb)$$,
  'the opened line names the group and the rule that chose it');

-- ---------------------------------------------------------------- 3. Paused, retired, removed, moved.
select pg_temp.service('T128 pause', 5), pg_temp.service('T128 retire', 5, p_asset => 'a2'), pg_temp.service('T128 remove', 5), pg_temp.service('T128 move', 5);
select pg_temp.job();
update public.ticket set status = 'on_hold', started_at = now(), held_at = now(), assignee_user_id = '00000000-0000-0000-0000-0000000a0004'
where id = pg_temp.tid('T128 pause');
update public.obligation set is_active = false where name = 'T128 pause';
update public.asset set status = 'inactive', status_id = (select id from public.asset_status where tenant_id = '00000000-0000-0000-0000-00000000000a' and code = 'inactive')
where id = '00000000-0000-0000-0000-0000000128a2';
update public.obligation set deleted_at = now() where name = 'T128 remove';
select is(pg_temp.job(), 3, 'three services stopped: three tickets change');
select is(pg_temp.tk('T128 pause'), 'cancelled 5', 'paused: cancelled, also while on hold');
select is(pg_temp.tk('T128 retire'), 'cancelled 5', 'asset retired: cancelled');
select is(pg_temp.tk('T128 remove'), 'cancelled 5', 'service removed: cancelled');
select is(pg_temp.kinds('T128 pause'), 'opened(system) cancelled(system)', 'by the system');
select results_eq($$select e.data ->> 'reason' from public.ticket_event e where e.kind = 'cancelled' and e.ticket_id in (pg_temp.tid('T128 pause'), pg_temp.tid('T128 remove')) order by 1$$,
                  $$values ('paused'), ('removed')$$, 'with why');
select is((select count(*)::int from public.ticket where obligation_id in (pg_temp.ob('T128 pause'), pg_temp.ob('T128 retire')) and cancelled_by_user_id is null), 2,
          'a system cancel names no person');
select is(pg_temp.job(), 0, 'and the next run leaves them');
update public.obligation set is_active = true where name = 'T128 pause';
update public.asset set status = 'active', status_id = (select id from public.asset_status where tenant_id = '00000000-0000-0000-0000-00000000000a' and code = 'active')
where id = '00000000-0000-0000-0000-0000000128a2';
select is(pg_temp.job(), 2, 'both come back');
select is(pg_temp.tk('T128 pause') || ', ' || pg_temp.tk('T128 retire'), 'new 5, new 5', 'the same tickets, open again for the same date');
select is(pg_temp.kinds('T128 retire'), 'opened(system) cancelled(system) reopened(system)', 'reopened, not copied');
select is((select assignee_user_id from public.ticket where id = pg_temp.tid('T128 pause')), null, 'with nobody on it');

update public.obligation set first_due_date = pg_temp.d(40) where name = 'T128 move';
select is(pg_temp.job(), 1, 'the due date moved');
select is(pg_temp.tk('T128 move'), 'new 40', 'the open ticket follows, also past the lead days');
select is((select e.data from public.ticket_event e where e.ticket_id = pg_temp.tid('T128 move') and e.kind = 'edited'),
          jsonb_build_object('from_due', pg_temp.d(5), 'to_due', pg_temp.d(40)), 'and the timeline says from and to');

-- A person's cancel is left alone for that date. The next date gets its own ticket.
select pg_temp.act(2);
select lives_ok($$select public.cancel_ticket(pg_temp.tid('T128 move'), 'Not needed')$$, 'a manager cancels one');
reset role;
update public.obligation set first_due_date = pg_temp.d(6) where name = 'T128 move';
select pg_temp.job();
select is(pg_temp.tk('T128 move'), 'cancelled 40, new 6', 'a new date: a new ticket');
update public.obligation set first_due_date = pg_temp.d(40) where name = 'T128 move';
select is(pg_temp.job(), 0, 'moved to a date that has a ticket already');
select is(pg_temp.tk('T128 move'), 'cancelled 40, new 6', 'the open ticket keeps its date');
select pg_temp.act(2);
select public.cancel_ticket(pg_temp.tid('T128 d7'), 'Not needed');
select is(pg_temp.job(), 0, 'cancelled by a person: the job does not open it again');
select is(pg_temp.tk('T128 d7'), 'cancelled 7', 'it stays cancelled');

-- Tidy works with the switch off too.
select pg_temp.switch(false);
update public.obligation set is_active = false where name = 'T128 pause';
select is(pg_temp.job(), 1, 'switch off: a ticket of a paused service is still cancelled');
update public.obligation set is_active = true where name = 'T128 pause';
select is(pg_temp.job(), 0, 'switch off: it is not opened again');

-- ---------------------------------------------------------------- 4. "Open ticket".
select pg_temp.act(4);
select is(pg_temp.press('T128 pause', 5), 'new', 'switch off: a Technician opens it again by hand');
select is(pg_temp.press('T128 pause', 5), 'again', 'a second press gives the same ticket');
select is(pg_temp.press('T128 yesterday', -1), 'new', 'an overdue service');
select is(pg_temp.press('T128 cal21', 21), 'new', 'one further ahead than its lead days');
select is(pg_temp.press('T128 d11', 12), '22023', 'the due date on the screen is old: refused');
select is(pg_temp.press('T128 d7', 7), '23505', 'a ticket a person cancelled: not for a Technician');
reset role;
select is(pg_temp.tk('T128 d7'), 'cancelled 7', 'and nothing changed');
select is(pg_temp.kinds('T128 yesterday'), 'opened', 'opened by a person');
select is((select reported_by_user_id from public.ticket where id = pg_temp.tid('T128 yesterday')), '00000000-0000-0000-0000-0000000a0004'::uuid, 'who is the reporter');
select is((select assignment_group_id from public.ticket where id = pg_temp.tid('T128 cal21')), '00000000-0000-0000-0000-000000012812'::uuid, 'the rule picks the group here too');
select pg_temp.act(2);
select is(pg_temp.press('T128 d7', 7), 'new', 'someone who may reopen it gets it back');
reset role;
select is(pg_temp.tk('T128 d7'), 'new 7', 'the same ticket');
select pg_temp.switch(true);
select is(pg_temp.job(), 0, 'the job adds nothing to tickets opened by hand');

update public.obligation set is_active = false where name = 'T128 d11';
select pg_temp.act(2);
select is(pg_temp.press('T128 d11'), '22023', 'a paused service takes no ticket');
select is(pg_temp.press('T128 remove'), 'P0002', 'a removed one is not found');
reset role;
update public.obligation set is_active = true where name = 'T128 d11';

-- Who may: each starter group, and the edges.
create function pg_temp.may_press(p_user uuid, p_tenant text default 'a') returns text language plpgsql as $$
declare v text;
begin
  perform tests.act_as(p_user, ('00000000-0000-0000-0000-00000000000' || p_tenant)::uuid);
  begin
    perform public.open_planned_ticket(pg_temp.ob('T128 d11'));
    raise exception 'worked' using errcode = 'TT000';
  exception when sqlstate 'TT000' then v := 'y'; when others then v := sqlstate;
  end;
  reset role;
  return v;
end $$;
select is((select string_agg(pg_temp.may_press(('00000000-0000-0000-0000-0000000a000' || n)::uuid), ' ' order by n) from generate_series(1, 6) n),
          'y y y y 42501 42501', 'Admin, Plant Manager, Planner and Technician; not Auditor or Reporter');
select is(pg_temp.may_press('00000000-0000-0000-0000-000000012802'), '42501', 'every ticket right, but no sight of services: refused');
select is(pg_temp.may_press('00000000-0000-0000-0000-000000012801'), 'P0002', 'outside their location: not found');
select is(pg_temp.may_press('00000000-0000-0000-0000-0000000b0001', 'b'), '42501', 'a read-only company: refused');
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000b';
select is(pg_temp.may_press('00000000-0000-0000-0000-0000000b0001', 'b'), 'P0002', 'another company''s service: not found');
select tests.act_as('00000000-0000-0000-0000-0000000a0001', '00000000-0000-0000-0000-00000000000a');
select throws_ok($$select private.run_ticket_job()$$, '42501', null, 'no one signed in can run the job');
select throws_ok($$select private.put_planned_ticket(null)$$, '42501', null, 'or the shared insert');
reset role;

-- ---------------------------------------------------------------- 5. Finish, undo and the next date.
select pg_temp.service('T128 cycle', 2, 10, 'day');
select pg_temp.job();
update public.ticket set status = 'in_progress', started_at = now(), assignee_user_id = '00000000-0000-0000-0000-0000000a0002' where id = pg_temp.tid('T128 cycle');
select pg_temp.act(2);
select lives_ok($$select public.finish_ticket(pg_temp.tid('T128 cycle'), pg_temp.d(0))$$, 'the work is done');
select pg_temp.job();
select is(pg_temp.tk('T128 cycle'), 'done 2', 'next due in 10 days: half of 10 is 5, so nothing yet');
select pg_temp.job(5);
select is(pg_temp.tk('T128 cycle'), 'done 2, new 10', 'the next due date opens a new ticket');
select pg_temp.act(2);
select lives_ok($$select public.undo_completion((select id from public.service_record where obligation_id = pg_temp.ob('T128 cycle') and deleted_at is null))$$, 'undo');
select is(pg_temp.tk('T128 cycle'), 'assigned 2, cancelled 10', 'undo opens the first and cancels the next');
select pg_temp.job(5);  -- 12.10: five days ahead it also marks tickets late, so the count says nothing here
select is(pg_temp.tk('T128 cycle'), 'assigned 2, cancelled 10', 'the job does not fight with it');
select is(pg_temp.tk('T128 cycle'), 'assigned 2, cancelled 10', 'still one open ticket');
select pg_temp.act(2);
select public.start_ticket((select id from public.ticket where obligation_id = pg_temp.ob('T128 cycle') and status = 'assigned'));
select public.finish_ticket((select id from public.ticket where obligation_id = pg_temp.ob('T128 cycle') and status = 'in_progress'), pg_temp.d(0));
select pg_temp.job(5);
select is(pg_temp.tk('T128 cycle'), 'done 2, new 10', 'finished again: the ticket the undo cancelled is reopened');

-- An undo with no ticket, or a rule edit, moves the date under an open ticket.
select pg_temp.service('T128 follow', 6, 30, 'day');
select pg_temp.act(2);
select public.complete_obligation(pg_temp.ob('T128 follow'), pg_temp.d(0));
select is(pg_temp.press('T128 follow', 30), 'new', 'a ticket for the next date, opened early');
select public.undo_completion((select id from public.service_record where obligation_id = pg_temp.ob('T128 follow')));
select pg_temp.job();
select is(pg_temp.tk('T128 follow'), 'new 6', 'the ticket follows the date back');

-- A date whose ticket is done: refused by hand, skipped by the job.
update public.ticket set status = 'done', finished_at = now() where id = pg_temp.tid('T128 follow');
select is(pg_temp.job(), 0, 'this date''s ticket is done: the job opens no second one');
select pg_temp.act(2);
select is(pg_temp.press('T128 follow', 6), '23505', 'nor does the button');
reset role;

-- ---------------------------------------------------------------- 6. Companies: time zones, read-only, one bad row.
insert into public.ticket_setting (tenant_id, auto_create_from) values ('00000000-0000-0000-0000-00000000000b', pg_temp.d(-30));
update public.ticket_setting set auto_create_from = pg_temp.d(-30), default_lead_days = 7 where tenant_id = '00000000-0000-0000-0000-00000000000a';
select pg_temp.service('T128 tz A', 107), pg_temp.service('T128 tz B', 107, p_asset => 'ab');
select set_config('request.jwt.claims', '', true);
-- 01:00 in Kolkata on day 100 is still day 99 in New York.
select private.run_ticket_job((pg_temp.d(100) + time '01:00') at time zone 'Asia/Kolkata');
select is(pg_temp.tk('T128 tz A'), 'new 107', 'day 100 in Kolkata: 7 days before');
select is(pg_temp.tk('T128 tz B'), null, 'still day 99 in New York: not yet');
update public.tenant set status = 'read_only' where id = '00000000-0000-0000-0000-00000000000b';
select private.run_ticket_job((pg_temp.d(100) + time '18:00') at time zone 'Asia/Kolkata');
select is(pg_temp.tk('T128 tz B'), null, 'day 100 in New York too, but the company is read-only');
update public.tenant set status = 'suspended' where id = '00000000-0000-0000-0000-00000000000b';
select private.run_ticket_job((pg_temp.d(100) + time '18:00') at time zone 'Asia/Kolkata');
select is(pg_temp.tk('T128 tz B'), null, 'or suspended');
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000b';
select private.run_ticket_job((pg_temp.d(100) + time '18:00') at time zone 'Asia/Kolkata');
select is(pg_temp.tk('T128 tz B'), 'new 107', 'active again: it opens');
select is((select ticket_no from public.ticket where obligation_id = pg_temp.ob('T128 tz B')), 1::bigint, 'numbered in its own company');

create function pg_temp.break_it() returns trigger language plpgsql as $$
begin
  if new.title = 'T128 bad' then raise exception 'broken on purpose'; end if;
  return new;
end $$;
create trigger t128_break before insert on public.ticket for each row execute function pg_temp.break_it();
select pg_temp.service('T128 bad', 1), pg_temp.service('T128 good', 2);
select pg_temp.job();
select is(pg_temp.tk('T128 bad'), null, 'one bad service fails alone');
select is(pg_temp.tk('T128 good'), 'new 2', 'the ones after it still open');
drop trigger t128_break on public.ticket;

-- Batch and budget.
select pg_temp.service('T128 b' || n, 3) from generate_series(1, 3) n;
select is(private.run_ticket_job(p_budget => '0 seconds'), 0, 'no time left: nothing is done');
select is(private.run_ticket_job(p_batch => 2), 2, 'a batch of 2, the soonest first');
select is(pg_temp.tk('T128 bad'), 'new 1', 'the failed one is tried again');
select is(pg_temp.job(), 2, 'the next run does the rest');

-- A completion saved while the job runs: the service has left the window since the job listed it. The trigger on the
-- first ticket stands in for the other session.
create function pg_temp.complete_it() returns trigger language plpgsql as $$
begin
  if new.title = 'T128 first' then
    update public.obligation set next_due_date = pg_temp.d(90) where id = pg_temp.ob('T128 moving');
  end if;
  return new;
end $$;
create trigger t128_complete before insert on public.ticket for each row execute function pg_temp.complete_it();
select pg_temp.service('T128 first', 1), pg_temp.service('T128 moving', 2);
select pg_temp.job();
select is(pg_temp.tk('T128 first'), 'new 1', 'the first one opens');
select is(pg_temp.tk('T128 moving'), null, 'a service completed meanwhile gets no ticket for its next date yet');
drop trigger t128_complete on public.ticket;

-- 12.9: a ticket the job opened with no group is told to the managers, and no person is named as the one who did it.
select private.fan_out_events();
select is((select count(*)::int from private.outbox_event where event_type like 'ticket.%' and published_at is null), 0, 'the fan-out takes the ticket events');
select results_eq($$select distinct user_id, payload ->> 'actor_user_id' from public.notification where payload ->> 'ticket_id' = pg_temp.tid('T128 first')::text
    and user_id in ('00000000-0000-0000-0000-0000000a0002', '00000000-0000-0000-0000-0000000a0004')$$,
  $$values ('00000000-0000-0000-0000-0000000a0002'::uuid, null::text)$$, 'and alerts the Plant Manager, not the Technician');

select is((select count(*)::int from cron.job where jobname = 'assetly_ticket' and schedule = '*/5 * * * *' and command = 'select private.run_ticket_job()'), 1,
          'the job is scheduled');
select * from finish();
rollback;
