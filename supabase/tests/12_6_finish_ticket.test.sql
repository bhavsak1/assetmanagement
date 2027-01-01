-- Story 12.6: finish a ticket, Record completion closing one, and undo (docs/data-model-goal12.md §5, §11).
-- Uses the seed (tenant A active, Asia/Kolkata; one user per starter group: ...<a|b>000<n>) and adds people, as
-- 12_4_ticket_screens does. Two sessions at once cannot run here: the PR says how that was tried by hand.
begin;
select plan(171);

-- ---------------------------------------------------------------- Fixtures, as postgres.
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000b';
insert into public.location (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000126e1', '00000000-0000-0000-0000-00000000000a', 'T126 Pune'),
  ('00000000-0000-0000-0000-0000000126e2', '00000000-0000-0000-0000-00000000000a', 'T126 Mumbai');
insert into public.asset_category (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000126c1', '00000000-0000-0000-0000-00000000000a', 'T126 Machines');
insert into public.asset (id, tenant_id, tag, name, category_id, location_id) values
  ('00000000-0000-0000-0000-0000000126a1', '00000000-0000-0000-0000-00000000000a', 'X126-1', 'Pune pump', '00000000-0000-0000-0000-0000000126c1', '00000000-0000-0000-0000-0000000126e1'),
  ('00000000-0000-0000-0000-0000000126a2', '00000000-0000-0000-0000-00000000000a', 'X126-2', 'Pump to sell', '00000000-0000-0000-0000-0000000126c1', '00000000-0000-0000-0000-0000000126e1');
insert into public.vendor (id, tenant_id, name, roles, is_active) values
  ('00000000-0000-0000-0000-0000000126d1', '00000000-0000-0000-0000-00000000000a', 'T126 Atlas', '{om}', true);
insert into public.scope_profile (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000126f2', '00000000-0000-0000-0000-00000000000a', 'T126 Mumbai');
insert into public.scope_profile_rule (tenant_id, scope_profile_id, dimension, location_id) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000126f2', 'location', '00000000-0000-0000-0000-0000000126e2');

-- role is their place in the group. want is what finishing a ticket that "assignee" is working on must give:
-- y allowed, n refused (42501), - not found (P0002).
create temp table person (n serial, code text, user_id uuid, starter text, role text, scope uuid, want text,
                          tenant_id uuid default '00000000-0000-0000-0000-00000000000a');
insert into person (code, user_id, starter, role, scope, want) values
  ('assignee',       '00000000-0000-0000-0000-000000012601', 'technician', 'member', null, 'y'),
  ('lead',           '00000000-0000-0000-0000-000000012602', 'technician', 'lead',   null, 'y'),
  ('backup',         '00000000-0000-0000-0000-000000012603', 'technician', 'backup', null, 'y'),
  ('member',         '00000000-0000-0000-0000-000000012604', 'technician', 'member', null, 'n'),
  ('manager',        '00000000-0000-0000-0000-0000000a0002', null,         null,     null, 'y'),
  ('planner',        '00000000-0000-0000-0000-0000000a0003', null,         null,     null, 'y'),
  ('outsider',       '00000000-0000-0000-0000-000000012605', 'technician', null,     null, 'n'),
  ('reporter',       '00000000-0000-0000-0000-0000000a0006', null,         null,     null, 'n'),
  ('auditor',        '00000000-0000-0000-0000-0000000a0005', null,         'member', null, 'n'),
  ('mumbai_planner', '00000000-0000-0000-0000-000000012606', 'planner',    'member', '00000000-0000-0000-0000-0000000126f2', '-'),
  ('nobody',         '00000000-0000-0000-0000-000000012607', 'none',       null,     null, 'n'),
  ('other_tenant',   '00000000-0000-0000-0000-0000000b0001', null,         null,     null, '-');
update person set tenant_id = '00000000-0000-0000-0000-00000000000b' where code = 'other_tenant';
-- Works on tickets as a lead, without the right to complete a service or add a record.
insert into person (code, user_id, starter, role, want) values
  ('tickets_only',   '00000000-0000-0000-0000-000000012608', 'none',       null,     'n');
grant select on person to authenticated;
insert into auth.users (instance_id, id, aud, role, email)
select '00000000-0000-0000-0000-000000000000', user_id, 'authenticated', 'authenticated', 't126.' || code || '@example.com'
from person where starter is not null;
insert into public.user_profile (id, display_name, email)
select user_id, 'T126 ' || code, 't126.' || code || '@example.com' from person where starter is not null;
insert into public.tenant_membership (tenant_id, user_id) select tenant_id, user_id from person where starter is not null;
insert into public.user_group_assignment (tenant_id, user_id, security_group_id, scope_profile_id)
select p.tenant_id, p.user_id, g.id, p.scope
from person p join public.security_group g on g.tenant_id = p.tenant_id and g.template_code = 'starter.' || p.starter;
select tests.grant('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000012608', 'ticket', '{view,work,manage}');
insert into public.assignment_group (id, tenant_id, name) values
  ('00000000-0000-0000-0000-000000012611', '00000000-0000-0000-0000-00000000000a', 'T126 Mechanical');
insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role)
select tenant_id, '00000000-0000-0000-0000-000000012611', user_id, role from person where role is not null;

create function pg_temp.d(n int) returns date language sql as $$ select (now() at time zone 'Asia/Kolkata')::date + n $$;
-- A service on the pump: fixed every 3 months, first due on day p_first.
create function pg_temp.service(p_name text, p_first int, p_anchor text default 'fixed', p_asset text default 'a1') returns uuid language sql as $$
  insert into public.obligation (tenant_id, asset_id, name, obligation_type, interval_count, interval_unit, anchor, first_due_date)
  values ('00000000-0000-0000-0000-00000000000a', ('00000000-0000-0000-0000-0000000126' || p_asset)::uuid, p_name, 'service', 3, 'month', p_anchor, pg_temp.d(p_first))
  returning id $$;
-- A ticket; planned when p_name is a service. What 12.8 will do from the screen and the job.
create sequence pg_temp.no start 912600;
create function pg_temp.ticket(p_title text, p_status text default 'in_progress', p_service text default null, p_type text default 'breakdown',
                               p_asset text default 'a1') returns uuid language sql as $$
  insert into public.ticket (tenant_id, ticket_no, ticket_type, asset_id, title, priority, status, assignment_group_id, assignee_user_id,
                             reported_by_user_id, started_at, held_at, finished_at, obligation_id, obligation_due_date)
  select '00000000-0000-0000-0000-00000000000a', nextval('pg_temp.no'), case when p_service is null then p_type else 'planned' end,
         ('00000000-0000-0000-0000-0000000126' || p_asset)::uuid, p_title, 'medium', p_status, '00000000-0000-0000-0000-000000012611',
         case when p_status <> 'new' then '00000000-0000-0000-0000-000000012601'::uuid end,
         case when p_service is null then '00000000-0000-0000-0000-0000000a0006'::uuid end,
         case when p_status in ('in_progress', 'on_hold') then now() end, case when p_status = 'on_hold' then now() end,
         case when p_status = 'done' then now() end, o.id, o.next_due_date
  from (select 1) one left join public.obligation o on o.name = p_service and o.deleted_at is null
  returning id $$;
create function pg_temp.t(p_title text) returns uuid language sql security definer as $$ select id from public.ticket where title = p_title $$;
create function pg_temp.ob(p_name text) returns uuid language sql security definer as $$ select id from public.obligation where name = p_name $$;
create function pg_temp.due(p_name text) returns date language sql security definer as $$ select next_due_date from public.obligation where name = p_name $$;
create function pg_temp.slot(p_first int, k int) returns date language sql as $$ select (pg_temp.d(p_first) + make_interval(months => 3 * k))::date $$;
create function pg_temp.act(p_who text) returns void language sql as $$
  select tests.act_as(user_id, tenant_id) from person where code = p_who $$;
-- Status, assignee, due date and started/finished/held of a ticket in one line.
create function pg_temp.state(p_title text) returns text language sql security definer as $$
  select concat_ws(' ', k.status, coalesce(replace(u.display_name, 'T126 ', ''), 'nobody'), k.obligation_due_date - pg_temp.d(0),
                   case when k.started_at is not null then 'started' end, case when k.finished_at is not null then 'finished' end,
                   case when k.held_at is not null then 'held' end)
  from public.ticket k left join public.user_profile u on u.id = k.assignee_user_id where k.title = p_title $$;
-- The live record of a ticket, and how many there are.
create function pg_temp.rec(p_title text) returns uuid language sql security definer as $$
  select id from public.service_record where ticket_id = pg_temp.t(p_title) and deleted_at is null $$;
create function pg_temp.records(p_service text) returns bigint language sql security definer as $$
  select count(*) from public.service_record where obligation_id = pg_temp.ob(p_service) and deleted_at is null $$;
create function pg_temp.kinds(p_title text) returns text language sql security definer as $$
  select string_agg(e.kind || case when e.actor_user_id is null then '(system)' else '' end, ' ' order by e.created_at)
  from public.ticket_event e where e.ticket_id = pg_temp.t(p_title) $$;

-- Tries to finish as one person and undoes it: 'y', or the error code as in person.want.
create function pg_temp.try(p_who text, p_title text) returns text language plpgsql as $$
declare
  v uuid := pg_temp.t(p_title);
  r text;
begin
  perform pg_temp.act(p_who);
  begin
    perform public.finish_ticket(v, pg_temp.d(0));
    raise exception 'worked' using errcode = 'TT000';
  exception when sqlstate 'TT000' then r := 'y';
            when sqlstate '42501' then r := 'n';
            when sqlstate 'P0002' then r := '-';
            when others then r := sqlstate;
  end;
  reset role;
  return r;
end;
$$;
create function pg_temp.offered(p_who text, p_title text) returns boolean language plpgsql as $$
declare
  v uuid := pg_temp.t(p_title);
  r boolean;
begin
  perform pg_temp.act(p_who);
  select 'finish' = any (d.actions) into r from public.ticket_detail(v) d;
  reset role;
  return coalesce(r, false);
end;
$$;

-- ---------------------------------------------------------------- 1. Who may finish, and when.
do $$ begin
  perform pg_temp.service('T126 grid', -5);
  perform pg_temp.ticket('T126 repair');
  perform pg_temp.ticket('T126 wish', p_type => 'request');
  perform pg_temp.ticket('T126 planned', p_service => 'T126 grid');
  perform pg_temp.ticket('T126 is ' || s, s) from unnest(array['new', 'assigned', 'on_hold', 'done', 'cancelled']) s;
end $$;
select is(pg_temp.try(p.code, k), p.want, format('%s, %s: %s', p.code, k, p.want))
from person p cross join unnest(array['T126 repair', 'T126 wish', 'T126 planned']) k order by k, p.n;
select is(pg_temp.offered(p.code, k), pg_temp.try(p.code, k) = 'y', format('%s, %s: the button matches', p.code, k))
from person p cross join unnest(array['T126 repair', 'T126 planned']) k order by k, p.n;
select is(pg_temp.try('assignee', 'T126 is ' || s), '22023', 'not from ' || s)
from unnest(array['new', 'assigned', 'on_hold', 'done', 'cancelled']) s where s <> 'new'
union all select is(pg_temp.try('lead', 'T126 is new'), '22023', 'not from new');
update public.tenant set status = 'read_only' where id = '00000000-0000-0000-0000-00000000000a';
select is(pg_temp.try('manager', 'T126 repair'), 'n', 'read-only company: nobody finishes');
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000a';
select ok(not has_function_privilege('anon', f, 'execute') and has_function_privilege('authenticated', f, 'execute'), f || ': signed-in people only')
from unnest(array['public.finish_ticket(uuid, date, text, numeric, text, text, uuid, date)', 'public.undo_completion(uuid)',
                  'public.complete_obligation(uuid, date, text, numeric, text, text, uuid, uuid, date, date)',
                  'public.service_history(uuid, uuid)']) f;
select is((select count(*) from pg_proc where proname = 'complete_obligation'), 1::bigint, 'one complete_obligation, the old one is gone');

-- ---------------------------------------------------------------- 2. A repair: one record, no service, no cost outside the record.
select pg_temp.act('lead');
select throws_ok($$select public.finish_ticket(pg_temp.t('T126 repair'), pg_temp.d(0), p_cost => 10)$$, '42501', null, 'technician: no cost entry');
select throws_ok($$select public.finish_ticket(pg_temp.t('T126 repair'), pg_temp.d(1))$$, '22023', null, 'future date refused');
select throws_ok($$select public.finish_ticket(pg_temp.t('T126 repair'), pg_temp.d(-367))$$, '22023', null, 'more than 366 days back refused');
select throws_ok($$select public.finish_ticket(pg_temp.t('T126 repair'), null)$$, '23502', null, 'date required');
select is(pg_temp.state('T126 repair'), 'in_progress assignee started', 'a refused finish changes nothing');
select lives_ok($$select public.finish_ticket(pg_temp.t('T126 repair'), pg_temp.d(-2), 'Seal replaced')$$, 'the lead finishes');
select is(pg_temp.state('T126 repair'), 'done assignee started finished', 'done, the assignee stays');
select results_eq($$select obligation_id, obligation_name, done_on, done_by_name, notes, ticket_id, ticket_title, advanced
                    from public.service_history('00000000-0000-0000-0000-0000000126a1')$$,
  $$values (null::uuid, null::text, pg_temp.d(-2), 'T126 assignee', 'Seal replaced', pg_temp.t('T126 repair'), 'T126 repair', false)$$,
  'history: one record with the ticket, done by the person who had it');
select is((select ticket_title from public.list_completions(p_term => 'X126-1')), 'T126 repair', 'the Completed list shows it');
select is((select completed from public.maintenance_counts(p_term => 'X126-1')), 1, 'and counts it');
select throws_ok($$select public.finish_ticket(pg_temp.t('T126 repair'), pg_temp.d(0))$$, '22023', null, 'finishing twice refused');
reset role;
select pg_temp.act('reporter');
select is((select note from public.ticket_timeline(pg_temp.t('T126 repair')) where kind = 'done'), 'Seal replaced', 'the reporter reads what was done');
reset role;
select throws_ok($$insert into public.service_record (tenant_id, asset_id, done_on, advanced)
  values ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000126a1', pg_temp.d(0), false)$$, '23514', null, 'a record needs a service or a ticket');
select throws_ok($$insert into public.service_record (tenant_id, asset_id, ticket_id, done_on, advanced)
  values ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000126a1', pg_temp.t('T126 repair'), pg_temp.d(0), false)$$, '23505', null, 'one live record per ticket');
select pg_temp.act('planner');
select lives_ok($$select public.finish_ticket(pg_temp.t('T126 wish'), pg_temp.d(0), 'Light fitted', 987654, 'usd', null, '00000000-0000-0000-0000-0000000126d1')$$, 'a request, with a cost and a contractor');
select results_eq($$select cost_amount, cost_currency, done_by_name, vendor_name from public.service_history('00000000-0000-0000-0000-0000000126a1') where ticket_title = 'T126 wish'$$,
  $$values (987654::numeric, 'USD', null::text, 'T126 Atlas')$$, 'the cost is on the record; a contractor job names no person');
reset role;
select pg_temp.act('assignee');
select is((select cost_amount from public.service_history('00000000-0000-0000-0000-0000000126a1') where ticket_title = 'T126 wish'), null, 'a technician does not see the cost');
reset role;

-- ---------------------------------------------------------------- 3. Planned: both ways give one record and one closed ticket.
do $$ begin
  perform pg_temp.service('T126 finish', -5); perform pg_temp.ticket('T126 by finish', p_service => 'T126 finish');
  perform pg_temp.service('T126 record', -5); perform pg_temp.ticket('T126 by record', p_service => 'T126 record', p_status => 'on_hold');
  perform pg_temp.service('T126 fresh', -5);  perform pg_temp.ticket('T126 by fresh', p_service => 'T126 fresh', p_status => 'new');
  perform pg_temp.service('T126 back', -100); perform pg_temp.service('T126 none', -5);
end $$;
select pg_temp.act('assignee');
select lives_ok($$select public.finish_ticket(pg_temp.t('T126 by finish'), pg_temp.d(0), 'Oil changed')$$, 'finish a planned ticket');
select is(pg_temp.state('T126 by finish'), 'done assignee -5 started finished', 'finish: closed');
select is(pg_temp.records('T126 finish') || ' ' || (pg_temp.rec('T126 by finish') is not null), '1 true', 'finish: one record, linked');
select is(pg_temp.due('T126 finish'), pg_temp.slot(-5, 1), 'finish: the due date moved once');
select is(pg_temp.kinds('T126 by finish'), 'done', 'finish: one timeline line');
select throws_ok($$select public.complete_obligation(pg_temp.ob('T126 finish'), pg_temp.d(0), p_expected_due => pg_temp.d(-5))$$,
  '22023', 'already completed: the due date has moved', 'Record completion after it, from an old page: refused');
select lives_ok($$select public.complete_obligation(pg_temp.ob('T126 record'), pg_temp.d(0), 'Belt changed', p_expected_due => pg_temp.d(-5))$$, 'Record completion on a service with an open ticket');
select is(pg_temp.state('T126 by record'), 'done assignee -5 started finished', 'Record completion: the ticket is closed, also from on hold');
select is(pg_temp.records('T126 record') || ' ' || (pg_temp.rec('T126 by record') is not null), '1 true', 'Record completion: one record, linked');
select throws_ok($$select public.finish_ticket(pg_temp.t('T126 by record'), pg_temp.d(0))$$, '22023', null, 'Finish after it: refused');
-- Bug (a) of §2: the same fixed-date service recorded twice skipped a whole period.
select throws_ok($$select public.complete_obligation(pg_temp.ob('T126 record'), pg_temp.d(0), p_expected_due => pg_temp.d(-5))$$, '22023', null, 'bug a: a second completion of the same due date is refused');
select is(pg_temp.due('T126 record') || ' ' || pg_temp.records('T126 record'), pg_temp.slot(-5, 1) || ' 1', 'bug a: no period skipped, still one record');
select lives_ok($$select public.complete_obligation(pg_temp.ob('T126 fresh'), pg_temp.d(0))$$, 'a page from before 12.6 sends no expected date and still works');
select is(pg_temp.state('T126 by fresh'), 'done nobody -5 finished', 'and it closes a ticket nobody had taken');
select is((select note from public.ticket_timeline(pg_temp.t('T126 by record')) where kind = 'done'), 'Belt changed', 'the timeline shows the record''s notes to people who may read service records');
reset role;
select pg_temp.act('reporter');
select is((select note from public.ticket_timeline(pg_temp.t('T126 by record')) where kind = 'done'), null, 'and not to a reporter');
reset role;

-- Back-dated: nothing moves, so the ticket stays open and cannot be finished with that date.
select pg_temp.act('planner');
select lives_ok($$select public.complete_obligation(pg_temp.ob('T126 back'), pg_temp.d(-60))$$, 'an earlier completion');
reset role;
do $$ begin perform pg_temp.ticket('T126 by back', p_service => 'T126 back'); end $$;
select pg_temp.act('assignee');
select lives_ok($$select public.complete_obligation(pg_temp.ob('T126 back'), pg_temp.d(-70), p_expected_due => pg_temp.due('T126 back'))$$, 'a back-dated completion is history');
select matches(pg_temp.state('T126 by back'), '^in_progress assignee', 'the ticket stays open');
select throws_ok($$select public.finish_ticket(pg_temp.t('T126 by back'), pg_temp.d(-70))$$, '22023',
  'done_on does not move the due date: the service has a later completion', 'finishing with a date before the last completion: refused');
select is(pg_temp.records('T126 back'), 2::bigint, 'and no record is left behind');
reset role;
update public.obligation set is_active = false where name = 'T126 back';
select pg_temp.act('assignee');
select throws_ok($$select public.finish_ticket(pg_temp.t('T126 by back'), pg_temp.d(0))$$, '22023', 'a paused obligation cannot be completed', 'a paused service cannot be finished');
reset role;
select is((select count(*) from private.outbox_event where (event_type like 'ticket.%' or event_type like 'obligation.%')
           and payload::text ~ '(987654|"cost)'), 0::bigint, 'no cost in any ticket or obligation event');
select is((select count(*) from public.ticket_event where data::text ~ '(987654|cost)' or note ~ '987654'), 0::bigint, 'no cost in any timeline row');
select is((select string_agg(distinct event_type, ' ') from private.outbox_event where aggregate_id = pg_temp.t('T126 by finish') and event_type not in ('ticket.insert', 'ticket.update')),
  'ticket.done', 'one named event for the outbox');

-- ---------------------------------------------------------------- 4. Undo.
select pg_temp.act('reporter');
select throws_ok($$select public.undo_completion(pg_temp.rec('T126 repair'))$$, '42501', null, 'a reporter cannot undo');
reset role;
select pg_temp.act('mumbai_planner');
select throws_ok($$select public.undo_completion(pg_temp.rec('T126 repair'))$$, 'P0002', null, 'out of scope: not found');
reset role;
select pg_temp.act('other_tenant');
select throws_ok($$select public.undo_completion(pg_temp.rec('T126 repair'))$$, 'P0002', null, 'another company: not found');
reset role;
create temp table undone as select pg_temp.rec('T126 repair') as id;
grant select on undone to authenticated;
select pg_temp.act('planner');
select lives_ok($$select public.undo_completion(pg_temp.rec('T126 repair'))$$, 'undo a repair')
union all select lives_ok($$select public.undo_completion(pg_temp.rec('T126 wish'))$$, 'undo a request')
union all select lives_ok($$select public.undo_completion(pg_temp.rec('T126 by finish'))$$, 'undo a planned ticket')
union all select lives_ok($$select public.undo_completion(pg_temp.rec('T126 by fresh'))$$, 'undo a ticket nobody had');
select is(pg_temp.state('T126 repair'), 'assigned assignee', 'repair: assigned again');
select is(pg_temp.state('T126 wish'), 'assigned assignee', 'request: assigned again');
select is(pg_temp.state('T126 by finish'), 'assigned assignee -5', 'planned: assigned again, same due date');
select is(pg_temp.due('T126 finish'), pg_temp.d(-5), 'planned: the service is due again on that date');
select is(pg_temp.state('T126 by fresh'), 'new nobody -5', 'no assignee: new again');
select is(pg_temp.kinds('T126 by finish'), 'done undone', 'the timeline shows both');
select is((select count(*) from public.service_history('00000000-0000-0000-0000-0000000126a1') where ticket_title = 'T126 repair'), 0::bigint, 'the undone record is out of the history');
select throws_ok($$select public.undo_completion((select id from undone))$$, 'P0002', null, 'undoing it twice: refused');
reset role;
select is((select string_agg(distinct event_type, ' ' order by event_type) from private.outbox_event where payload ->> 'service_record_id' = (select id::text from undone)),
  'ticket.done ticket.undone', 'a repair has ticket events only');
select pg_temp.act('assignee');
select lives_ok($$select public.start_ticket(pg_temp.t('T126 repair'))$$, 'it can be started again');
select lives_ok($$select public.finish_ticket(pg_temp.t('T126 repair'), pg_temp.d(0), 'Done properly')$$, 'and finished again');
reset role;

-- Bug (b) of §2: fixed, done early, then on time. Undo went back one period too far.
do $$ begin perform pg_temp.service('T126 early', -100); end $$;
select pg_temp.act('planner');
select lives_ok($$select public.complete_obligation(pg_temp.ob('T126 early'), pg_temp.d(-114))$$, 'two weeks early');
reset role;
do $$ begin perform pg_temp.ticket('T126 second', p_service => 'T126 early'); end $$;
select pg_temp.act('planner');
select lives_ok($$select public.finish_ticket(pg_temp.t('T126 second'), pg_temp.slot(-100, 1))$$, 'the next one, on its due date');
select is(pg_temp.due('T126 early'), pg_temp.slot(-100, 2), 'due one period on');
reset role;
-- The next ticket is open already.
do $$ begin perform pg_temp.ticket('T126 third', p_service => 'T126 early'); end $$;
select pg_temp.act('planner');
select lives_ok($$select public.undo_completion(pg_temp.rec('T126 second'))$$, 'undo after the next ticket opened');
select is(pg_temp.due('T126 early'), pg_temp.slot(-100, 1), 'bug b: the due date goes back to the ticket''s, not a period before');
select is((select last_done_date from public.obligation where name = 'T126 early'), pg_temp.d(-114), 'last done: the early one');
select is(pg_temp.state('T126 second'), 'assigned assignee ' || (pg_temp.slot(-100, 1) - pg_temp.d(0)), 'the old ticket is open');
select matches(pg_temp.state('T126 third'), '^cancelled assignee', 'the next ticket is cancelled');
select is(pg_temp.kinds('T126 third'), 'cancelled(system)', 'by the system');
select is((select cancelled_by_user_id from public.ticket where title = 'T126 third'), null, 'and no person is named for it');
reset role;

-- An older completion cannot be undone under a later one when it has a ticket.
do $$ begin perform pg_temp.service('T126 chain', -200); perform pg_temp.ticket('T126 c1', p_service => 'T126 chain'); end $$;
select pg_temp.act('planner');
select lives_ok($$select public.finish_ticket(pg_temp.t('T126 c1'), pg_temp.d(-200))$$, 'first');
reset role;
do $$ begin perform pg_temp.ticket('T126 c2', p_service => 'T126 chain'); end $$;
select pg_temp.act('planner');
select lives_ok($$select public.finish_ticket(pg_temp.t('T126 c2'), pg_temp.d(-200))$$, 'second, on the same day');
select is(pg_temp.due('T126 chain'), pg_temp.slot(-200, 2), 'two periods done');
select throws_ok($$select public.undo_completion(pg_temp.rec('T126 c1'))$$, '22023', 'undo the later completion of this service first', 'the first cannot be undone under the second');
select lives_ok($$select public.undo_completion(pg_temp.rec('T126 c2'))$$, 'the second can');
select is(pg_temp.due('T126 chain'), pg_temp.slot(-200, 1), 'one period back, though the last done date is the same');
-- Undone and done again, with an earlier date than the first time, then the one after it undone.
reset role;
update public.ticket set status = 'in_progress', started_at = now() where title = 'T126 c2';
select pg_temp.act('planner');
select lives_ok($$select public.undo_completion(pg_temp.rec('T126 c1'))$$, 'now the first can, and the second ticket closes');
select is(pg_temp.due('T126 chain') || ' ' || pg_temp.state('T126 c2'), pg_temp.d(-200) || ' cancelled assignee ' || (pg_temp.slot(-200, 1) - pg_temp.d(0)) || ' started', 'back to the first due date');
reset role;

-- A date typed wrong, undone and recorded again: a later undo must not pick up the first try.
do $$ begin perform pg_temp.service('T126 typo', -200); end $$;
select pg_temp.act('planner');
select lives_ok($$select public.undo_completion(public.complete_obligation(pg_temp.ob('T126 typo'), pg_temp.d(-90)))$$, 'wrong date, undone');
select lives_ok($$select public.complete_obligation(pg_temp.ob('T126 typo'), pg_temp.d(-210))$$, 'right date, early');
select lives_ok($$select public.undo_completion(public.complete_obligation(pg_temp.ob('T126 typo'), pg_temp.d(-100)))$$, 'the next one, undone');
select is(pg_temp.due('T126 typo'), pg_temp.slot(-200, 1), 'the date after the early one');

-- The rule was edited after the completion: the new rule's date wins, and the ticket follows it.
reset role;
do $$ begin perform pg_temp.service('T126 edit', -20); perform pg_temp.ticket('T126 edited', p_service => 'T126 edit'); end $$;
select pg_temp.act('planner');
select lives_ok($$select public.finish_ticket(pg_temp.t('T126 edited'), pg_temp.d(-1))$$, 'finished');
select lives_ok($$update public.obligation set first_due_date = pg_temp.d(-10) where name = 'T126 edit'$$, 'the rule is edited');
select lives_ok($$select public.undo_completion(pg_temp.rec('T126 edited'))$$, 'undo');
select is(pg_temp.due('T126 edit') || ' ' || pg_temp.state('T126 edited'), pg_temp.d(-10) || ' assigned assignee -10', 'the service and the ticket have the new date');
reset role;

-- A record from before 12.6 has no saved due date: undo works it out from the rule, as it did.
do $$ begin perform pg_temp.service('T126 old', -100); end $$;
select pg_temp.act('planner');
select lives_ok($$select public.complete_obligation(pg_temp.ob('T126 old'), pg_temp.d(-100))$$, 'an older record');
reset role;
update public.service_record set prev_next_due_date = null, prev_rule = null where obligation_id = pg_temp.ob('T126 old');
select pg_temp.act('planner');
select lives_ok($$select public.undo_completion((select id from public.service_record where obligation_id = pg_temp.ob('T126 old')))$$, 'undo it');
select is(pg_temp.due('T126 old'), pg_temp.d(-100), 'back to the first due date');
reset role;

-- A disposed asset takes no reopened ticket (L11), so its finished ticket cannot be undone.
do $$ begin perform pg_temp.ticket('T126 sold', p_asset => 'a2'); end $$;
select pg_temp.act('planner');
select lives_ok($$select public.finish_ticket(pg_temp.t('T126 sold'), pg_temp.d(0))$$, 'finished');
reset role;
update public.asset set status = 'disposed', status_reason = 'Sold',
  status_id = (select id from public.asset_status where tenant_id = '00000000-0000-0000-0000-00000000000a' and system_status = 'disposed' limit 1)
where id = '00000000-0000-0000-0000-0000000126a2';
select pg_temp.act('planner');
select throws_ok($$select public.undo_completion(pg_temp.rec('T126 sold'))$$, '22023', 'a disposed asset takes no new tickets', 'disposed asset: refused');
select is(pg_temp.state('T126 sold'), 'done assignee started finished', 'and the ticket stays done');
reset role;
update public.tenant set status = 'read_only' where id = '00000000-0000-0000-0000-00000000000a';
select pg_temp.act('planner');
select throws_ok($$select public.undo_completion(pg_temp.rec('T126 repair'))$$, '42501', null, 'read-only company: no undo');
reset role;
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000a';

-- The person who had the ticket has left: the record names whoever pressed Finish.
do $$ begin perform pg_temp.ticket('T126 left'); end $$;
update public.tenant_membership set status = 'disabled' where user_id = '00000000-0000-0000-0000-000000012601';
select pg_temp.act('planner');
select lives_ok($$select public.finish_ticket(pg_temp.t('T126 left'), pg_temp.d(0))$$, 'finished for someone who left');
reset role;
select is((select done_by_user_id from public.service_record where ticket_id = pg_temp.t('T126 left')), '00000000-0000-0000-0000-0000000a0003'::uuid, 'done by the person who finished it');

select * from finish();
rollback;
