-- Story 12.10: respond and fix targets, late tickets, hand-over to the backup, people who left
-- (docs/data-model-goal12.md §3.1, §4.2, §4.4, §6, §11).
-- Uses the seed: tenant A (...0a, active, Asia/Kolkata) and B (...0b), one user per starter group
-- (...<a|b>000<n>: 1 admin, 2 plant manager, 3 planner, 4 technician, 5 auditor, 6 reporter).
-- now() stands still in a transaction, so time passes by moving the stored times back: pg_temp.ago.
begin;
select plan(100);

-- ---------------------------------------------------------------- Fixtures, as postgres.
-- Left over in a local database, these would be handled by the job or change who is told.
delete from public.ticket_rule;
delete from public.ticket_setting;
update public.ticket set respond_missed_at = now(), fix_missed_at = now() where status in ('new', 'assigned', 'in_progress', 'on_hold');
update private.outbox_event set published_at = now() where published_at is null;

insert into public.location (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000001210e1', '00000000-0000-0000-0000-00000000000a', 'S Pune'),
  ('00000000-0000-0000-0000-0000001210e2', '00000000-0000-0000-0000-00000000000a', 'S Mumbai');
insert into public.asset_category (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000001210c1', '00000000-0000-0000-0000-00000000000a', 'S Pumps'),
  ('00000000-0000-0000-0000-0000001210cb', '00000000-0000-0000-0000-00000000000b', 'S Pumps');
insert into public.asset (id, tenant_id, tag, name, category_id, location_id) values
  ('00000000-0000-0000-0000-0000001210a1', '00000000-0000-0000-0000-00000000000a', 'S-1', 'Pune pump', '00000000-0000-0000-0000-0000001210c1', '00000000-0000-0000-0000-0000001210e1'),
  ('00000000-0000-0000-0000-0000001210ab', '00000000-0000-0000-0000-00000000000b', 'S-B', 'B pump', '00000000-0000-0000-0000-0000001210cb', null);
insert into public.scope_profile (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000001210f2', '00000000-0000-0000-0000-00000000000a', 'S Mumbai');
insert into public.scope_profile_rule (tenant_id, scope_profile_id, dimension, location_id) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000001210f2', 'location', '00000000-0000-0000-0000-0000001210e2');

create temp table person (code text, user_id uuid, starter text, scope uuid);
insert into person values
  ('lead',     '00000000-0000-0000-0000-000000121001', 'technician', null),
  ('backup',   '00000000-0000-0000-0000-000000121002', 'technician', null),
  ('engineer', '00000000-0000-0000-0000-000000121003', 'technician', null),
  ('far',      '00000000-0000-0000-0000-000000121004', 'technician', '00000000-0000-0000-0000-0000001210f2'),
  ('admin',    '00000000-0000-0000-0000-0000000a0001', null, null),
  ('plant',    '00000000-0000-0000-0000-0000000a0002', null, null),
  ('planner',  '00000000-0000-0000-0000-0000000a0003', null, null),
  ('tech',     '00000000-0000-0000-0000-0000000a0004', null, null),
  ('auditor',  '00000000-0000-0000-0000-0000000a0005', null, null),
  ('reporter', '00000000-0000-0000-0000-0000000a0006', null, null),
  ('b_admin',  '00000000-0000-0000-0000-0000000b0001', null, null);
insert into auth.users (instance_id, id, aud, role, email)
select '00000000-0000-0000-0000-000000000000', user_id, 'authenticated', 'authenticated', 's.' || code || '@example.com' from person where starter is not null;
insert into public.user_profile (id, display_name, email)
select user_id, 'S ' || code, 's.' || code || '@example.com' from person where starter is not null;
insert into public.tenant_membership (tenant_id, user_id)
select '00000000-0000-0000-0000-00000000000a', user_id from person where starter is not null;
insert into public.user_group_assignment (tenant_id, user_id, security_group_id, scope_profile_id)
select g.tenant_id, p.user_id, g.id, p.scope
from person p join public.security_group g on g.template_code = 'starter.' || p.starter
where g.tenant_id = '00000000-0000-0000-0000-00000000000a';

-- 1: lead, backup and engineer. 2: nobody in it. 3: a backup who may not see Pune.
insert into public.assignment_group (id, tenant_id, name) values
  ('00000000-0000-0000-0000-000000121011', '00000000-0000-0000-0000-00000000000a', 'S Mechanical'),
  ('00000000-0000-0000-0000-000000121012', '00000000-0000-0000-0000-00000000000a', 'S Empty'),
  ('00000000-0000-0000-0000-000000121013', '00000000-0000-0000-0000-00000000000a', 'S Far backup');
insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role)
select '00000000-0000-0000-0000-00000000000a', g::uuid, user_id, r from (values
  ('00000000-0000-0000-0000-000000121011', 'lead', 'lead'), ('00000000-0000-0000-0000-000000121011', 'backup', 'backup'),
  ('00000000-0000-0000-0000-000000121011', 'engineer', 'member'), ('00000000-0000-0000-0000-000000121013', 'lead', 'lead'),
  ('00000000-0000-0000-0000-000000121013', 'far', 'backup')) x (g, c, r) join person p on p.code = x.c;

create function pg_temp.u(p text) returns uuid language sql security definer as $$ select user_id from person where code = p $$;
create function pg_temp.act(p text, p_tenant text default 'a') returns void language sql as $$
  select tests.act_as(pg_temp.u(p), ('00000000-0000-0000-0000-00000000000' || p_tenant)::uuid) $$;
create function pg_temp.back() returns void language sql as $$
  select set_config('role', 'postgres', true), set_config('request.jwt.claims', '', true) $$;
create function pg_temp.grp(n int) returns uuid language sql as $$ select ('00000000-0000-0000-0000-00000012101' || n)::uuid $$;
create function pg_temp.t(p_title text) returns public.ticket language sql security definer as $$ select * from public.ticket where title = p_title $$;
create function pg_temp.id(p_title text) returns uuid language sql security definer as $$ select id from public.ticket where title = p_title $$;
-- Act as someone and run one statement.
create function pg_temp.does(p text, p_sql text) returns void language plpgsql as $$
begin
  perform pg_temp.act(p);
  execute p_sql;
  perform pg_temp.back();
end $$;
-- A breakdown by the reporter, in group p_grp (null: no group).
create function pg_temp.raise(p_title text, p_grp int default 1, p_type text default 'breakdown') returns void language plpgsql as $$
begin
  perform pg_temp.back();
  insert into public.ticket_setting (tenant_id, default_group_id) values ('00000000-0000-0000-0000-00000000000a', pg_temp.grp(p_grp))
  on conflict (tenant_id) do update set default_group_id = excluded.default_group_id;
  perform pg_temp.act('reporter');
  perform public.raise_ticket('00000000-0000-0000-0000-0000001210a1', p_type, p_title);
  perform pg_temp.back();
end $$;
-- p passes: everything that is stored on the ticket lies that much further back.
create function pg_temp.ago(p_title text, p interval) returns void language sql as $$
  update public.ticket set respond_by = respond_by - p, responded_at = responded_at - p, respond_missed_at = respond_missed_at - p,
    fix_by = fix_by - p, fix_missed_at = fix_missed_at - p, started_at = started_at - p, held_at = held_at - p, finished_at = finished_at - p
  where title = p_title $$;
-- Hours from now, rounded, as "respond fix". "-": null.
create function pg_temp.clocks(p_title text) returns text language sql as $$
  select coalesce(round(extract(epoch from respond_by - now()) / 3600)::text, '-') || ' ' || coalesce(round(extract(epoch from fix_by - now()) / 3600)::text, '-')
  from public.ticket where title = p_title $$;
-- Status, and what is set: r responded, R respond missed, B backup used, F fix missed.
create function pg_temp.state(p_title text) returns text language sql as $$
  select status || ' ' || case when responded_at is not null then 'r' else '' end || case when respond_missed_at is not null then 'R' else '' end
    || case when backup_at is not null then 'B' else '' end || case when fix_missed_at is not null then 'F' else '' end
  from public.ticket where title = p_title $$;
-- Runs the fan-out and says who was told what since the last call; * by email too. As 12.9.
create temp table seen (id uuid primary key);
insert into seen select id from public.notification;
create function pg_temp.told() returns text language plpgsql as $$
declare v text;
begin
  perform private.fan_out_events();
  select string_agg(x.kind || ' ' || x.who, '; ' order by x.kind, x.who) into v from (
    select substr(n.event_type, 8) as kind,
           string_agg(coalesce(p.code, n.user_id::text) || case when n.ticket_email_id is not null then '*' else '' end, ' ' order by p.code) as who
    from public.notification n left join person p on p.user_id = n.user_id
    where n.event_type like 'ticket.%' and not exists (select 1 from seen s where s.id = n.id)
    group by n.event_id, n.event_type) x;
  insert into seen select id from public.notification on conflict do nothing;
  return v;
end $$;
create function pg_temp.job() returns text language plpgsql as $$
begin
  perform pg_temp.told();
  perform private.run_ticket_job();
  return pg_temp.told();
end $$;

-- ---------------------------------------------------------------- 1. The settings: L1, each permission step.
select pg_temp.act('planner');
select throws_ok('select public.save_ticket_sla(1, 2, 3, 4, 5, 6)', '42501', null, 'Planner may not change the SLA');
select pg_temp.act('auditor');
select throws_ok('select public.save_ticket_sla(1, 2, 3, 4, 5, 6)', '42501', null, 'Auditor may not');
select pg_temp.act('tech');
select throws_ok('select public.save_ticket_sla(1, 2, 3, 4, 5, 6)', '42501', null, 'Technician may not');
select pg_temp.act('admin');
select lives_ok('select public.save_ticket_sla(1, 2, 3, 4, 5, 6)', 'Tenant Admin may');
select pg_temp.act('plant');
select lives_ok('select public.save_ticket_sla(10, 20, 30, 40, 50, 60)', 'Plant Manager may, over an existing row');
select lives_ok('select public.save_ticket_default(9, null)', 'the default rule is saved');
select pg_temp.act('planner');
select results_eq($$select respond_breakdown_hours::int, respond_planned_hours::int, respond_request_hours::int, fix_high_hours::int, fix_medium_hours::int, fix_low_hours::int, default_lead_days::int from public.ticket_setting$$,
  $$values (10, 20, 30, 40, 50, 60, 9)$$, 'Planner can look, and saving the default rule kept the hours');
select pg_temp.act('auditor');
select is((select count(*)::int from public.ticket_setting), 1, 'Auditor can look');
select pg_temp.act('tech');
select is((select count(*)::int from public.ticket_setting), 0, 'Technician cannot');
select pg_temp.act('b_admin', 'b');
select is((select count(*)::int from public.ticket_setting), 0, 'company B does not see them');
select pg_temp.act('admin');
select throws_ok('select public.save_ticket_sla(0, 2, 3, 4, 5, 6)', '23514', null, 'no target of 0 hours');
select throws_ok('select public.save_ticket_sla(1, 2, 3, 4, 5, 2161)', '23514', null, 'nor of more than 90 days');
select throws_ok('select public.save_ticket_sla(1, 2, 3, 4, 5, null)', '23502', null, 'nor none');
select throws_ok($$update public.ticket set fix_by = null$$, '42501', null, 'nobody writes a target on a ticket');
select pg_temp.back();
update public.tenant set status = 'read_only' where id = '00000000-0000-0000-0000-00000000000a';
select pg_temp.act('admin');
select throws_ok('select public.save_ticket_sla(1, 2, 3, 4, 5, 6)', '42501', null, 'not in a read-only company');
select pg_temp.back();
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000a';
delete from public.ticket_setting;

-- ---------------------------------------------------------------- 2. The clocks, step by step. No row: the defaults.
select pg_temp.act('reporter');
select public.raise_ticket('00000000-0000-0000-0000-0000001210a1', 'breakdown', 'S no row');
select pg_temp.back();
select is(pg_temp.clocks('S no row') || ' ' || pg_temp.state('S no row'), '4 72 new ', 'no settings row: respond 4 h, medium fix 72 h');
select pg_temp.raise('S request', 1, 'request');
select is(pg_temp.clocks('S request'), '24 72', 'a request: respond 24 h');

select pg_temp.raise('S one');
select pg_temp.ago('S one', '1 hour');
select pg_temp.does('lead', $$select public.edit_ticket(pg_temp.id('S one'), null, 'high')$$);
select is(pg_temp.clocks('S one'), '3 23', 'priority high: fix 24 h from the start, not from now');
select pg_temp.does('lead', $$select public.edit_ticket(pg_temp.id('S one'), null, 'low')$$);
select is(pg_temp.clocks('S one'), '3 167', 'priority low: 168 h from the start');
select pg_temp.does('engineer', $$select public.take_ticket(pg_temp.id('S one'))$$);
select is(pg_temp.clocks('S one') || ' ' || pg_temp.state('S one'), '3 167 assigned r', 'taken: responded, both targets stay');
select pg_temp.ago('S one', '1 hour');
select pg_temp.does('lead', $$select public.assign_ticket(pg_temp.id('S one'), pg_temp.u('backup'))$$);
select is((select responded_at from pg_temp.t('S one')), now() - interval '1 hour', 'given to someone else: still responded since the first one');
select pg_temp.does('lead', $$select public.assign_ticket(pg_temp.id('S one'), pg_temp.u('engineer'))$$);
select pg_temp.does('engineer', $$select public.start_ticket(pg_temp.id('S one'))$$);
select pg_temp.does('engineer', $$select public.hold_ticket(pg_temp.id('S one'), 'part')$$);
select is(pg_temp.clocks('S one'), '2 166', 'on hold: nothing moves yet');
select pg_temp.ago('S one', '200 hours');
select is(pg_temp.job(), null, 'held over the fix target: not late, nobody told');
select pg_temp.does('engineer', $$select public.resume_ticket(pg_temp.id('S one'))$$);
select is(pg_temp.clocks('S one') || ' ' || pg_temp.state('S one'), '-198 166 in_progress r', 'resumed: the fix target moved by the 200 h on hold');
select pg_temp.does('engineer', $$select public.hold_ticket(pg_temp.id('S one'), 'part')$$);
select pg_temp.ago('S one', '10 hours');
select pg_temp.does('lead', $$select public.edit_ticket(pg_temp.id('S one'), null, 'high')$$);
select pg_temp.does('lead', $$select public.assign_ticket(pg_temp.id('S one'), pg_temp.u('backup'))$$);
select is(pg_temp.clocks('S one'), '-208 22', 'a new priority while on hold, then given to someone else: the hold counts too');
select pg_temp.does('lead', $$select public.move_ticket(pg_temp.id('S one'), pg_temp.grp(2), 'x')$$);
select is(pg_temp.clocks('S one') || ' ' || pg_temp.state('S one'), '4 22 new ', 'moved: respond starts again, fix goes on');
select pg_temp.does('plant', $$select public.cancel_ticket(pg_temp.id('S one'), 'x')$$);
select pg_temp.ago('S one', '300 hours');
select is(pg_temp.job(), null, 'cancelled: never late');
select pg_temp.does('plant', $$select public.reopen_ticket(pg_temp.id('S one'))$$);
select is(pg_temp.clocks('S one') || ' ' || pg_temp.state('S one'), '4 24 new ', 'reopened: both start again');

-- Finish and undo.
select pg_temp.raise('S done');
select pg_temp.does('engineer', $$select public.take_ticket(pg_temp.id('S done')); select public.start_ticket(pg_temp.id('S done'))$$);
select pg_temp.ago('S done', '10 hours');
select pg_temp.does('engineer', $$select public.finish_ticket(pg_temp.id('S done'), current_date - 1)$$);
select is(pg_temp.state('S done'), 'done r', 'finished in time');
select pg_temp.ago('S done', '100 hours');
select is(pg_temp.job(), null, 'finished: never late afterwards');
select pg_temp.does('plant', $$select public.undo_completion((select id from public.service_record where ticket_id = pg_temp.id('S done')))$$);
select is(pg_temp.clocks('S done') || ' ' || pg_temp.state('S done'), '-106 62 assigned r', 'undone: the fix clock goes on from where it stopped');
select pg_temp.does('engineer', $$select public.start_ticket(pg_temp.id('S done'))$$);
select pg_temp.ago('S done', '63 hours');
select pg_temp.does('engineer', $$select public.finish_ticket(pg_temp.id('S done'), current_date - 1)$$);
select is(pg_temp.state('S done'), 'done rF', 'finished late before the job came by: marked late');
select is(pg_temp.told(), 'done reporter; undone engineer*', 'without an alert about that');
select pg_temp.does('plant', $$select public.undo_completion((select id from public.service_record where ticket_id = pg_temp.id('S done') and deleted_at is null))$$);
select is(pg_temp.state('S done') || ' ' || coalesce(pg_temp.job(), 'nobody'), 'assigned rF nobody', 'undone: it stays late, and the job does not alert again');

-- Changed hours are for clocks that start later.
select pg_temp.raise('S hours');
select pg_temp.does('admin', 'select public.save_ticket_sla(8, 24, 24, 12, 48, 96)');
select is(pg_temp.clocks('S hours'), '4 72', 'changed hours: an open ticket keeps its targets');
select pg_temp.does('lead', $$select public.edit_ticket(pg_temp.id('S hours'), null, 'high')$$);
select is(pg_temp.clocks('S hours'), '4 12', 'a new priority takes the hours of now, from the same start');
select pg_temp.raise('S hours 2');
select is(pg_temp.clocks('S hours 2'), '8 48', 'a new ticket has the new hours');
select pg_temp.does('admin', 'select public.save_ticket_sla(4, 24, 24, 24, 72, 168)');

-- ---------------------------------------------------------------- 3. Nobody has it in time (§3.1).
select pg_temp.raise('S late');
select is(pg_temp.job(), null, 'within the target: nothing');
select pg_temp.ago('S late', '5 hours');
select is(pg_temp.job(), 'backup backup* lead*', 'past it: the backup has it, and the lead is told');
select is(pg_temp.state('S late') || ' ' || (select assignee_user_id = pg_temp.u('backup') from pg_temp.t('S late'))::text, 'assigned rRB true', 'responded, but late');
select is((select data ->> 'reason' from public.ticket_event where ticket_id = pg_temp.id('S late') and kind = 'backup' and actor_user_id is null), 'late', 'the timeline says why');
select is(pg_temp.job(), null, 'the job again: nothing');
select pg_temp.does('backup', $$select public.refuse_ticket(pg_temp.id('S late'), 'busy')$$);
select is(pg_temp.told() || ' / ' || pg_temp.state('S late'), 'refused lead* / new RB', 'the backup refuses: new, the lead is told');
select is(pg_temp.job(), null, 'and it never comes back by itself');
select is(pg_temp.job(), null, 'nor later');

-- A backup whom a person gave the ticket, and who refuses in time, is not asked again by the timer.
select pg_temp.raise('S asked');
select pg_temp.does('lead', $$select public.assign_ticket(pg_temp.id('S asked'), pg_temp.u('backup'))$$);
select pg_temp.does('backup', $$select public.refuse_ticket(pg_temp.id('S asked'), 'busy')$$);
select is(pg_temp.clocks('S asked') || ' ' || pg_temp.state('S asked'), '4 72 new B', 'refused in time: nobody has it, the target stays, the backup is used');
select pg_temp.ago('S asked', '5 hours');
select is(pg_temp.job(), 'respond_missed lead*', 'the target passes: the lead hears it once more');
select is(pg_temp.job(), null, 'once');

-- Refused after the target had passed: one alert, the refusal.
select pg_temp.raise('S refused late');
select pg_temp.does('engineer', $$select public.take_ticket(pg_temp.id('S refused late'))$$);
update public.ticket set backup_at = now() where title = 'S refused late';
select pg_temp.ago('S refused late', '5 hours');
select pg_temp.told();
select pg_temp.does('engineer', $$select public.refuse_ticket(pg_temp.id('S refused late'), 'x')$$);
select is(pg_temp.told() || ' / ' || pg_temp.state('S refused late'), 'refused lead* / new RB', 'refused after the target');
select is(pg_temp.job(), null, 'the job does not repeat it');

select pg_temp.raise('S empty', 2);
select pg_temp.ago('S empty', '5 hours');
select is(pg_temp.job(), 'respond_missed admin* planner* plant*', 'no backup and no lead: the managers');
select pg_temp.raise('S no group', null);
select pg_temp.ago('S no group', '5 hours');
select is(pg_temp.job(), 'respond_missed admin* planner* plant*', 'no group: the managers');
select pg_temp.raise('S far', 3);
select pg_temp.ago('S far', '5 hours');
select is(pg_temp.job() || ' / ' || pg_temp.state('S far'), 'respond_missed lead* / new R', 'a backup who may not see the asset gets nothing');
select is(pg_temp.job(), null, 'all of them once');
select pg_temp.act('far');
select is((select count(*)::int from public.list_tickets('all')), 0, 'and a person for another location sees no ticket or target');
select pg_temp.act('b_admin', 'b');
select is((select count(*)::int from public.ticket_detail(pg_temp.id('S late'))), 0, 'nor does company B');
select pg_temp.back();

-- ---------------------------------------------------------------- 4. Late to fix (T3).
select pg_temp.raise('S fix');
select pg_temp.does('engineer', $$select public.take_ticket(pg_temp.id('S fix'))$$);
select pg_temp.ago('S fix', '73 hours');
select is(pg_temp.job(), 'fix_missed engineer* lead*', 'late to fix: the lead and the assignee');
select is(pg_temp.job(), null, 'the job again: no second alert');
select pg_temp.does('lead', $$select public.edit_ticket(pg_temp.id('S fix'), null, 'low')$$);
select is(pg_temp.clocks('S fix') || ' ' || pg_temp.state('S fix'), '-69 95 assigned r', 'a lower priority: in time again');
select pg_temp.does('lead', $$select public.edit_ticket(pg_temp.id('S fix'), null, 'high')$$);
select is(pg_temp.job(), 'fix_missed engineer* lead*', 'a higher one: late, and they are told');
select pg_temp.does('engineer', $$select public.start_ticket(pg_temp.id('S fix')); select public.hold_ticket(pg_temp.id('S fix'), 'x'); select public.resume_ticket(pg_temp.id('S fix'))$$);
select is(pg_temp.job() is null and (select fix_missed_at is not null from pg_temp.t('S fix')), true, 'hold and resume do not clear it or alert again');

-- ---------------------------------------------------------------- 5. Planned tickets: the end of the due date where the company is.
create function pg_temp.service(p_name text, p_days int) returns void language sql as $$
  insert into public.obligation (tenant_id, asset_id, name, obligation_type, interval_count, interval_unit, anchor, first_due_date)
  values ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000001210a1', p_name, 'service', 3, 'month', 'completion',
          (now() at time zone 'Asia/Kolkata')::date + p_days) $$;
create function pg_temp.opens(p text, p_name text) returns void language sql as $$
  select pg_temp.does(p, format('select public.open_planned_ticket((select id from public.obligation where name = %L))', p_name)) $$;
select pg_temp.service('S service', 5);
select pg_temp.opens('plant', 'S service');
select is((select (fix_by at time zone 'Asia/Kolkata')::text = (obligation_due_date + time '23:59:59')::text and fix_hours is null from pg_temp.t('S service')), true,
  'fix by the last second of the due date in the company''s time zone');
select pg_temp.does('plant', $$select public.edit_ticket(pg_temp.id('S service'), null, 'high')$$);
select is((select (fix_by at time zone 'Asia/Kolkata')::date = obligation_due_date from pg_temp.t('S service')), true, 'the priority does not change it');
update public.obligation set next_due_date = next_due_date + 10 where name = 'S service';
select is(pg_temp.job(), null, 'the due date moves: nobody told');
select is((select (fix_by at time zone 'Asia/Kolkata')::text = (obligation_due_date + time '23:59:59')::text and obligation_due_date = (now() at time zone 'Asia/Kolkata')::date + 15
           from pg_temp.t('S service')), true, 'and the target follows it');
update public.obligation set next_due_date = next_due_date - 17 where name = 'S service';
select is(pg_temp.job(), 'fix_missed lead*', 'moved into the past: late, in the same run');
update public.obligation set next_due_date = next_due_date + 17 where name = 'S service';
select is(pg_temp.job() is null and pg_temp.state('S service') = 'new ', true, 'and back: not late');
update public.obligation set is_active = false where name = 'S service';
update public.ticket set fix_by = now() - interval '1 hour', respond_by = now() - interval '1 hour' where title = 'S service';
select private.run_ticket_job();
select is(pg_temp.told() || ' / ' || (select status from pg_temp.t('S service')), 'cancelled plant / cancelled', 'paused and late in one run: cancelled only');

-- Time zone edge: the same date ends at another moment.
update public.tenant set time_zone = 'Pacific/Auckland' where id = '00000000-0000-0000-0000-00000000000a';
select pg_temp.service('S zone', 20);
select pg_temp.opens('plant', 'S zone');
select is((select (fix_by at time zone 'Pacific/Auckland')::text = (obligation_due_date + time '23:59:59')::text from pg_temp.t('S zone')), true, 'another time zone');
update public.tenant set time_zone = 'Asia/Kolkata' where id = '00000000-0000-0000-0000-00000000000a';

-- Opened when the service is overdue already.
select pg_temp.service('S overdue', -3);
select pg_temp.told();
select pg_temp.opens('plant', 'S overdue');
select is(pg_temp.state('S overdue'), 'new F', 'opened for an overdue service: late at once');
select is(pg_temp.told() || ' / ' || coalesce(pg_temp.job(), 'nobody'), 'opened lead* / nobody', 'the new ticket is the only alert');

-- "Record completion" with nobody on the ticket, and its undo.
select pg_temp.service('S record', 2);
select pg_temp.opens('plant', 'S record');
select pg_temp.does('plant', $$select public.complete_obligation((select id from public.obligation where name = 'S record'), (now() at time zone 'Asia/Kolkata')::date)$$);
select is(pg_temp.state('S record'), 'done r', 'recorded on Maintenance: responded and fixed in time');
select pg_temp.ago('S record', '30 hours');
select pg_temp.does('plant', $$select public.undo_completion((select id from public.service_record where ticket_id = pg_temp.id('S record')))$$);
select is((select round(extract(epoch from respond_by - now()) / 3600)::int || ' ' || status from pg_temp.t('S record')), '24 new', 'undone with nobody on it: respond starts again');

-- ---------------------------------------------------------------- 6. Someone left (L4).
select pg_temp.raise('S left');
select pg_temp.does('engineer', $$select public.take_ticket(pg_temp.id('S left')); select public.start_ticket(pg_temp.id('S left')); select public.hold_ticket(pg_temp.id('S left'), 'x')$$);
select pg_temp.ago('S left', '10 hours');
select pg_temp.does('engineer', $$select public.finish_ticket(pg_temp.id('S fix'), current_date - 1)$$);
create temp table open_of_engineer as select count(*)::int as n from public.ticket where assignee_user_id = pg_temp.u('engineer') and status in ('assigned', 'in_progress', 'on_hold');
update public.tenant_membership set status = 'disabled' where user_id = pg_temp.u('engineer');
select pg_temp.told();
select private.run_ticket_job();
select is(pg_temp.clocks('S left') || ' ' || pg_temp.state('S left'), '4 72 new ', 'back to new, respond starts again, the hold is over');
select is((select assignment_group_id from pg_temp.t('S left')), pg_temp.grp(1), 'in the same group');
select is((select count(*)::int from public.ticket where assignee_user_id = pg_temp.u('engineer') and status in ('assigned', 'in_progress', 'on_hold')), 0, 'all open tickets of that person');
select is((select count(*)::int from public.ticket_event where kind = 'unassigned' and data ->> 'from' = pg_temp.u('engineer')::text), (select n from open_of_engineer), 'one line each');
select is(pg_temp.told() ~ '^unassigned lead\*(; unassigned lead\*)*$', true, 'and the lead is told');
select is(pg_temp.job(), null, 'once');
select is((select status = 'done' and assignee_user_id = pg_temp.u('engineer') from pg_temp.t('S fix')), true, 'a finished ticket keeps its person');
select pg_temp.ago('S left', '5 hours');
select is(pg_temp.job(), 'backup backup* lead*', 'nobody takes it: the backup gets their turn');

-- ---------------------------------------------------------------- 7. Companies, go-live, and who may call what.
select pg_temp.raise('S read only');
select pg_temp.ago('S read only', '100 hours');
update public.tenant set status = 'read_only' where id = '00000000-0000-0000-0000-00000000000a';
select is(pg_temp.job() is null and pg_temp.state('S read only') = 'new ', true, 'a read-only company: the job does nothing');
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000a';
select is(private.run_ticket_job(p_budget => '-1 second'), 0, 'no time left: nothing');
select is(pg_temp.job(), 'backup backup* lead*; fix_missed backup* lead*', 'active again: both, each once');

-- As the migration leaves tickets that were open before it: no targets, then the go-live update.
select pg_temp.raise('S old new');
select pg_temp.raise('S old held');
select pg_temp.does('backup', $$select public.take_ticket(pg_temp.id('S old held')); select public.start_ticket(pg_temp.id('S old held')); select public.hold_ticket(pg_temp.id('S old held'), 'x')$$);
alter table public.ticket disable trigger ticket_clocks;
update public.ticket set respond_by = null, responded_at = null, respond_missed_at = null, fix_by = null, fix_hours = null, fix_missed_at = null,
  held_at = held_at - interval '50 hours' where title like 'S old%' or title = 'S overdue';
alter table public.ticket enable trigger ticket_clocks;
update public.ticket set respond_by = null where title like 'S old%' or title = 'S overdue';
select is(pg_temp.clocks('S old new') || ' ' || pg_temp.state('S old new'), '4 72 new ', 'go-live: the clocks start now');
select is(pg_temp.state('S overdue'), 'new F', 'an overdue planned ticket is late');
select is(pg_temp.job(), null, 'and nobody is told');
select pg_temp.does('backup', $$select public.resume_ticket(pg_temp.id('S old held'))$$);
select is(pg_temp.clocks('S old held') || ' ' || pg_temp.state('S old held'), '- 72 in_progress ', 'a held one has the full time when it goes on, and no respond target');

select pg_temp.act('lead');
select results_eq($$select respond_by, fix_by, held_at from public.list_tickets('all', 'S late')$$, $$select respond_by, fix_by, held_at from public.ticket_detail(pg_temp.id('S late'))$$,
  'the list and the page give the same targets');
select pg_temp.back();
select is_empty($$select p.proname from pg_proc p where p.pronamespace = 'private'::regnamespace
    and p.proname in ('ticket_clocks', 'ticket_backup', 'return_left_tickets', 'hand_over_late_tickets', 'mark_late_tickets', 'run_ticket_job', 'ticket_alert_users', 'fan_out_events')
    and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('assetly_jobs', p.oid, 'execute'))$$,
  'no user and no service role can call the job parts');
select is(has_function_privilege('anon', 'public.save_ticket_sla(integer, integer, integer, integer, integer, integer)', 'execute'), false, 'save_ticket_sla is not for anon');
select is_empty($$select 1 from public.notification where event_type like 'ticket.%' and payload ? 'note'$$, 'no reason in an alert');

delete from public.ticket_setting;
select * from tests.cross_tenant('public.ticket_setting', 'ticket_config', '{"fix_high_hours": 12}');

select * from finish();
rollback;
