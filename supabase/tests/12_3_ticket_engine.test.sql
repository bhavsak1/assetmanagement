-- Story 12.3: tickets, their timeline and the actions (docs/data-model-goal12.md §3, §4.2, §4.3, §11).
-- Part 1 is the review point: who can do what. Uses the seed (tenant A active, B read_only, one user per
-- starter group: ...<a|b>000<n>) and adds people, because lead, backup and scope are per person.
begin;
select plan(333);

-- ---------------------------------------------------------------- Fixtures, as postgres.
-- B is made active here, so "another tenant" is stopped by the tenant check and not by read_only.
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000b';
insert into public.location (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000123e1', '00000000-0000-0000-0000-00000000000a', 'T123 Pune'),
  ('00000000-0000-0000-0000-0000000123e2', '00000000-0000-0000-0000-00000000000a', 'T123 Mumbai');
insert into public.asset_category (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000123c1', '00000000-0000-0000-0000-00000000000a', 'T123 Pumps'),
  ('00000000-0000-0000-0000-0000000123cb', '00000000-0000-0000-0000-00000000000b', 'T123 Pumps');
insert into public.asset (id, tenant_id, tag, name, category_id, location_id, criticality) values
  ('00000000-0000-0000-0000-0000000123a1', '00000000-0000-0000-0000-00000000000a', 'T123-1', 'Pune pump',    '00000000-0000-0000-0000-0000000123c1', '00000000-0000-0000-0000-0000000123e1', 'A'),
  ('00000000-0000-0000-0000-0000000123a2', '00000000-0000-0000-0000-00000000000a', 'T123-2', 'Pune pump B',  '00000000-0000-0000-0000-0000000123c1', '00000000-0000-0000-0000-0000000123e1', 'B'),
  ('00000000-0000-0000-0000-0000000123a3', '00000000-0000-0000-0000-00000000000a', 'T123-3', 'Pune pump C',  '00000000-0000-0000-0000-0000000123c1', '00000000-0000-0000-0000-0000000123e1', 'C'),
  ('00000000-0000-0000-0000-0000000123a4', '00000000-0000-0000-0000-00000000000a', 'T123-4', 'Pune pump, no criticality', '00000000-0000-0000-0000-0000000123c1', '00000000-0000-0000-0000-0000000123e1', null),
  ('00000000-0000-0000-0000-0000000123a5', '00000000-0000-0000-0000-00000000000a', 'T123-5', 'Pune pump that moves', '00000000-0000-0000-0000-0000000123c1', '00000000-0000-0000-0000-0000000123e1', null),
  ('00000000-0000-0000-0000-0000000123a6', '00000000-0000-0000-0000-00000000000a', 'T123-6', 'Pune pump to retire', '00000000-0000-0000-0000-0000000123c1', '00000000-0000-0000-0000-0000000123e1', null),
  ('00000000-0000-0000-0000-0000000123a7', '00000000-0000-0000-0000-00000000000a', 'T123-7', 'Removed pump', '00000000-0000-0000-0000-0000000123c1', '00000000-0000-0000-0000-0000000123e1', null),
  ('00000000-0000-0000-0000-0000000123ab', '00000000-0000-0000-0000-00000000000b', 'T123-B', 'B pump', '00000000-0000-0000-0000-0000000123cb', null, null);
update public.asset set deleted_at = now() where id = '00000000-0000-0000-0000-0000000123a7';
insert into public.scope_profile (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000123f1', '00000000-0000-0000-0000-00000000000a', 'T123 Pune'),
  ('00000000-0000-0000-0000-0000000123f2', '00000000-0000-0000-0000-00000000000a', 'T123 Mumbai');
insert into public.scope_profile_rule (tenant_id, scope_profile_id, dimension, location_id) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000123f1', 'location', '00000000-0000-0000-0000-0000000123e1'),
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000123f2', 'location', '00000000-0000-0000-0000-0000000123e2');

-- The people. Each new one holds one starter group; role is their place in the group "Mechanical".
-- The auditor and the out-of-scope planner are in the group too: being in it must not be enough.
-- The outsider leads another group, and the manager is in none.
create temp table person (n serial, code text, user_id uuid, starter text, role text, scope uuid,
                          tenant_id uuid default '00000000-0000-0000-0000-00000000000a');
insert into person (code, user_id, starter, role, scope) values
  ('assignee',       '00000000-0000-0000-0000-000000012301', 'technician', 'member', null),
  ('lead',           '00000000-0000-0000-0000-000000012302', 'technician', 'lead',   null),
  ('backup',         '00000000-0000-0000-0000-000000012303', 'technician', 'backup', null),
  ('member',         '00000000-0000-0000-0000-000000012304', 'technician', 'member', null),
  ('manager',        '00000000-0000-0000-0000-0000000a0002', null,         null,     null),
  ('outsider',       '00000000-0000-0000-0000-000000012305', 'technician', null,     null),
  ('reporter',       '00000000-0000-0000-0000-0000000a0006', null,         null,     null),
  ('other_reporter', '00000000-0000-0000-0000-000000012306', 'reporter',   null,     null),
  ('auditor',        '00000000-0000-0000-0000-0000000a0005', null,         'member', null),
  ('out_of_scope',   '00000000-0000-0000-0000-000000012307', 'planner',    'member', '00000000-0000-0000-0000-0000000123f2'),
  ('other_tenant',   '00000000-0000-0000-0000-0000000b0001', null,         null,     null),
  ('pune_tech',      '00000000-0000-0000-0000-000000012308', 'technician', 'member', '00000000-0000-0000-0000-0000000123f1');
update person set tenant_id = '00000000-0000-0000-0000-00000000000b' where code = 'other_tenant';
grant select on person to authenticated;
insert into auth.users (instance_id, id, aud, role, email)
select '00000000-0000-0000-0000-000000000000', user_id, 'authenticated', 'authenticated', 't123.' || code || '@example.com'
from person where starter is not null;
insert into public.user_profile (id, display_name, email)
select user_id, 'T123 ' || code, 't123.' || code || '@example.com' from person where starter is not null;
insert into public.tenant_membership (tenant_id, user_id) select tenant_id, user_id from person where starter is not null;
insert into public.user_group_assignment (tenant_id, user_id, security_group_id, scope_profile_id)
select p.tenant_id, p.user_id, g.id, p.scope
from person p join public.security_group g on g.tenant_id = p.tenant_id and g.template_code = 'starter.' || p.starter;

insert into public.assignment_group (id, tenant_id, name, is_active) values
  ('00000000-0000-0000-0000-000000012311', '00000000-0000-0000-0000-00000000000a', 'T123 Mechanical', true),
  ('00000000-0000-0000-0000-000000012312', '00000000-0000-0000-0000-00000000000a', 'T123 Electrical', true),
  ('00000000-0000-0000-0000-000000012313', '00000000-0000-0000-0000-00000000000a', 'T123 Closed down', false),
  ('00000000-0000-0000-0000-00000001231b', '00000000-0000-0000-0000-00000000000b', 'T123 B group', true);
insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role)
select tenant_id, '00000000-0000-0000-0000-000000012311'::uuid, user_id, role from person where role is not null
union all
select tenant_id, '00000000-0000-0000-0000-000000012312', user_id, 'lead' from person where code = 'outsider';

-- One ticket per status, raised by "reporter" on the Pune pump, in Mechanical, with "assignee" on it.
insert into public.ticket (id, tenant_id, ticket_no, ticket_type, asset_id, title, priority, status, assignment_group_id,
                           assignee_user_id, reported_by_user_id, started_at, held_at, finished_at)
select ('00000000-0000-0000-0000-00000001232' || s.n)::uuid, '00000000-0000-0000-0000-00000000000a', 9000 + s.n, 'breakdown',
       '00000000-0000-0000-0000-0000000123a1', 'T123 ' || s.status, 'high', s.status, '00000000-0000-0000-0000-000000012311',
       case when s.status <> 'new' then '00000000-0000-0000-0000-000000012301'::uuid end, '00000000-0000-0000-0000-0000000a0006',
       case when s.status in ('in_progress', 'on_hold') then now() end, case when s.status = 'on_hold' then now() end,
       case when s.status = 'done' then now() end
from unnest(array['new', 'assigned', 'in_progress', 'on_hold', 'done', 'cancelled']) with ordinality s (status, n);

create function pg_temp.act(p_who text) returns void language sql as $$
  select tests.act_as(user_id, tenant_id) from person where code = p_who $$;

-- Tries one action as one person on the ticket of that status, then undoes it. 'yes', or the error code.
create function pg_temp.try(p_who text, p_action text, p_status text) returns text language plpgsql as $$
declare
  t        uuid := (select id from public.ticket where title = 'T123 ' || p_status);
  v_result text;
begin
  perform pg_temp.act(p_who);
  begin
    case p_action
      when 'see' then
        perform 1 from public.ticket where id = t;
        if not found then raise exception 'sees nothing' using errcode = 'P0002'; end if;
      when 'raise'   then perform public.raise_ticket('00000000-0000-0000-0000-0000000123a1', 'breakdown', 'Loud noise');
      when 'assign'  then perform public.assign_ticket(t, '00000000-0000-0000-0000-000000012304');
      when 'take'    then perform public.take_ticket(t);
      when 'move'    then perform public.move_ticket(t, '00000000-0000-0000-0000-000000012312', 'Electrical fault');
      when 'start'   then perform public.start_ticket(t);
      when 'hold'    then perform public.hold_ticket(t, 'Waiting for a seal');
      when 'resume'  then perform public.resume_ticket(t);
      when 'refuse'  then perform public.refuse_ticket(t, 'Away until Monday');
      when 'edit'    then perform public.edit_ticket(t, p_priority => 'low');
      when 'cancel'  then perform public.cancel_ticket(t, 'Not a leak');
      when 'reopen'  then perform public.reopen_ticket(t);
      when 'comment' then perform public.comment_ticket(t, 'Sand on the floor');
    end case;
    raise exception 'worked' using errcode = 'TT000';
  exception when sqlstate 'TT000' then v_result := 'yes';
            when others then v_result := sqlstate;
  end;
  reset role;
  return v_result;
end;
$$;

-- ---------------------------------------------------------------- 1. Who can do what.
-- y allowed, n refused (42501), - not found (P0002: it does not even say the ticket exists).
create temp table grid (n serial, action text, status text, assignee text, lead text, backup text, member text, manager text,
                        outsider text, reporter text, other_reporter text, auditor text, out_of_scope text, other_tenant text);
insert into grid (action, status, assignee, lead, backup, member, manager, outsider, reporter, other_reporter, auditor, out_of_scope, other_tenant) values
  --                        assignee lead backup member manager outsider reporter other_rep auditor out_scope other_tenant
  ('see',     'assigned',    'y',     'y', 'y',   'y',   'y',    'y',     'y',     'y',      'y',    '-',      '-'),
  ('raise',   'new',         'y',     'y', 'y',   'y',   'y',    'y',     'y',     'y',      'n',    '-',      '-'),
  ('assign',  'new',         'n',     'y', 'y',   'n',   'y',    'n',     'n',     'n',      'n',    '-',      '-'),
  ('assign',  'in_progress', 'n',     'y', 'y',   'n',   'y',    'n',     'n',     'n',      'n',    '-',      '-'),
  ('take',    'new',         'y',     'y', 'y',   'y',   'n',    'n',     'n',     'n',      'n',    '-',      '-'),
  ('move',    'assigned',    'y',     'y', 'y',   'y',   'y',    'y',     'n',     'n',      'n',    '-',      '-'),
  ('start',   'assigned',    'y',     'y', 'y',   'n',   'y',    'n',     'n',     'n',      'n',    '-',      '-'),
  ('hold',    'in_progress', 'y',     'y', 'y',   'n',   'y',    'n',     'n',     'n',      'n',    '-',      '-'),
  ('resume',  'on_hold',     'y',     'y', 'y',   'n',   'y',    'n',     'n',     'n',      'n',    '-',      '-'),
  ('refuse',  'assigned',    'y',     'n', 'n',   'n',   'n',    'n',     'n',     'n',      'n',    '-',      '-'),
  ('edit',    'assigned',    'n',     'y', 'y',   'n',   'y',    'n',     'n',     'n',      'n',    '-',      '-'),
  ('cancel',  'new',         'n',     'y', 'y',   'n',   'y',    'n',     'y',     'n',      'n',    '-',      '-'),
  ('cancel',  'assigned',    'n',     'y', 'y',   'n',   'y',    'n',     'n',     'n',      'n',    '-',      '-'),
  ('reopen',  'cancelled',   'n',     'y', 'y',   'n',   'y',    'n',     'n',     'n',      'n',    '-',      '-'),
  ('comment', 'assigned',    'y',     'y', 'y',   'y',   'y',    'y',     'y',     'n',      'n',    '-',      '-');
select is(pg_temp.try(p.code, g.action, g.status),
          case to_jsonb(g) ->> p.code when 'y' then 'yes' when 'n' then '42501' else 'P0002' end,
          format('%s, %s ticket: %s %s', g.action, g.status, p.code,
                 case to_jsonb(g) ->> p.code when 'y' then 'can' when 'n' then 'cannot' else 'does not find it' end))
from grid g cross join person p where p.code <> 'pune_tech'
order by g.n, p.n;

-- ---------------------------------------------------------------- 2. In which status, tried by someone who may.
select is(
  (select string_agg(s.status || ':' || pg_temp.try(v.who, v.action, s.status), ' ' order by s.n)
   from unnest(array['new', 'assigned', 'in_progress', 'on_hold', 'done', 'cancelled']) with ordinality s (status, n)),
  (select string_agg(s.status || ':' || case when s.status = any (v.ok) then 'yes' else '22023' end, ' ' order by s.n)
   from unnest(array['new', 'assigned', 'in_progress', 'on_hold', 'done', 'cancelled']) with ordinality s (status, n)),
  v.action || ' only from ' || array_to_string(v.ok, ', '))
from (values
  ('manager',  'assign',  '{new,assigned,in_progress,on_hold}'::text[]),
  ('member',   'take',    '{new}'),
  ('outsider', 'move',    '{new,assigned,in_progress,on_hold}'),
  ('manager',  'start',   '{assigned}'),
  ('manager',  'hold',    '{in_progress}'),
  ('manager',  'resume',  '{on_hold}'),
  ('manager',  'edit',    '{new,assigned,in_progress,on_hold}'),
  ('manager',  'cancel',  '{new,assigned,in_progress,on_hold}'),
  ('manager',  'reopen',  '{cancelled}'),
  ('manager',  'comment', '{new,assigned,in_progress,on_hold,done,cancelled}')) v (who, action, ok);
-- Refuse is for the assignee, and a new ticket has none: "not allowed" before "wrong status".
select is(
  (select string_agg(s || ':' || pg_temp.try('assignee', 'refuse', s), ' ')
   from unnest(array['new', 'assigned', 'in_progress', 'on_hold', 'done', 'cancelled']) s),
  'new:42501 assigned:yes in_progress:22023 on_hold:22023 done:22023 cancelled:22023',
  'refuse only from assigned, not after starting');

-- A read-only tenant: nobody does anything, everybody still reads.
update public.tenant set status = 'read_only' where id = '00000000-0000-0000-0000-00000000000a';
select is(
  (select string_agg(distinct pg_temp.try(p.code, g.action, g.status), ',')
   from grid g join person p on to_jsonb(g) ->> p.code = 'y' where g.action <> 'see'),
  '42501', 'read-only tenant: every action is refused for everyone who may do it otherwise');
select is(pg_temp.try('reporter', 'see', 'new'), 'yes', 'read-only tenant: tickets can still be read');
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000a';

-- ---------------------------------------------------------------- 3. Raise: numbers, priority, what is refused.
create function pg_temp.raise(p_asset text, p_type text default 'breakdown', p_title text default 'T123 raised', p_details text default null)
returns uuid language sql as $$
  select public.raise_ticket(('00000000-0000-0000-0000-0000000123' || p_asset)::uuid, p_type, p_title, p_details) $$;
create temp table made (name text, id uuid);
grant all on made to authenticated;
-- The last number used before this test: 0 on a fresh database, more on one where somebody raised tickets.
create temp table used as
  select coalesce((select last_no from private.ticket_counter where tenant_id = '00000000-0000-0000-0000-00000000000a'), 0) as a,
         coalesce((select last_no from private.ticket_counter where tenant_id = '00000000-0000-0000-0000-00000000000b'), 0) as b;
grant select on used to authenticated;

select pg_temp.act('reporter');
insert into made select 'one', pg_temp.raise('a1', 'breakdown', '  Oil leak  ', '   ');
select results_eq(
  $$select ticket_no, ticket_type, title, details, priority, status, assignment_group_id, assignee_user_id, reported_by_user_id
    from public.ticket where id = (select id from made where name = 'one')$$,
  $$select a + 1, 'breakdown', 'Oil leak', null::text, 'high', 'new', null::uuid, null::uuid, '00000000-0000-0000-0000-0000000a0006'::uuid from used$$,
  'a raised ticket: the next number, title trimmed, new, no group, nobody on it');
insert into made values ('two', pg_temp.raise('a2', 'request')), ('three', pg_temp.raise('a3')), ('four', pg_temp.raise('a4'));
select results_eq(
  $$select ticket_no, priority from public.ticket where id in (select id from made) order by ticket_no$$,
  $$select a + v.n, v.priority from used, (values (1, 'high'), (2, 'medium'), (3, 'low'), (4, 'medium')) v (n, priority) order by 1$$,
  'numbers count up; criticality A is high, B medium, C low, blank medium');
select throws_ok($$select pg_temp.raise('a1', 'planned')$$, '22023', null, 'a person does not raise a planned ticket');
select throws_ok($$select pg_temp.raise('a1', 'other')$$, '23514', null, 'an unknown type is refused');
select throws_ok($$select pg_temp.raise('a1', null)$$, '23502', null, 'a missing type is refused');
select throws_ok($$select pg_temp.raise('a1', 'request', '  ')$$, '23514', null, 'a blank title is refused');
select throws_ok($$select pg_temp.raise('a1', 'request', repeat('x', 201))$$, '23514', null, 'a title over 200 characters is refused');
select throws_ok($$select pg_temp.raise('a1', 'request', 'x', repeat('x', 4001))$$, '23514', null, 'details over 4,000 characters are refused');
select throws_ok($$select pg_temp.raise('a7')$$, 'P0002', null, 'a removed asset is not found');
select throws_ok($$select pg_temp.raise('ab')$$, 'P0002', null, 'another tenant''s asset is not found');
insert into made values ('five', pg_temp.raise('a1'));
select is((select ticket_no from public.ticket where id = (select id from made where name = 'five')), (select a + 5 from used), 'a refused ticket uses no number');
select pg_temp.act('other_tenant');
insert into made values ('b one', pg_temp.raise('ab'));
select is((select ticket_no from public.ticket where id = (select id from made where name = 'b one')), (select b + 1 from used), 'another tenant counts on its own');
reset role;
select throws_ok(
  $$insert into public.ticket (tenant_id, ticket_no, ticket_type, asset_id, title, priority)
    values ('00000000-0000-0000-0000-00000000000a', (select a + 1 from used), 'request', '00000000-0000-0000-0000-0000000123a1', 'x', 'low')$$,
  '23505', null, 'a number is never used twice in a tenant');

-- ---------------------------------------------------------------- 4. One ticket from start to end.
-- A ticket with no group: nobody takes or assigns it until it is moved to one.
create function pg_temp.one() returns uuid language sql as $$ select id from made where name = 'one' $$;
create function pg_temp.state() returns text language sql as $$
  select format('%s, %s%s%s%s', t.status, coalesce((select code from person where user_id = t.assignee_user_id), 'nobody'),
                case when t.started_at is not null then ', started' end, case when t.held_at is not null then ', held' end,
                case when t.backup_at is not null then ', backup used' end)
  from public.ticket t where t.id = pg_temp.one() $$;
select pg_temp.act('lead');
select throws_ok($$select public.take_ticket(pg_temp.one())$$, '42501', null, 'no group: nobody can take it');
select pg_temp.act('manager');
select throws_ok($$select public.assign_ticket(pg_temp.one(), '00000000-0000-0000-0000-000000012301')$$, '23514', null, 'no group: nobody can be assigned');
select lives_ok($$select public.move_ticket(pg_temp.one(), '00000000-0000-0000-0000-000000012311', ' Mechanical job ')$$, 'a manager moves it to a group');

-- Two members take it: the second is refused.
select pg_temp.act('member');
select lives_ok($$select public.take_ticket(pg_temp.one())$$, 'a member takes it');
select is(pg_temp.state(), 'assigned, member', 'taken');
select pg_temp.act('assignee');
select throws_ok($$select public.take_ticket(pg_temp.one())$$, '22023', null, 'a second take is refused');

select pg_temp.act('lead');
select lives_ok($$select public.assign_ticket(pg_temp.one(), '00000000-0000-0000-0000-000000012301')$$, 'the lead gives it to someone else');
select pg_temp.act('assignee');
select lives_ok($$select public.start_ticket(pg_temp.one())$$, 'the assignee starts');
select is(pg_temp.state(), 'in_progress, assignee, started', 'started');
select lives_ok($$select public.hold_ticket(pg_temp.one(), 'Waiting for a seal')$$, 'and puts it on hold');
select is(pg_temp.state(), 'on_hold, assignee, started, held', 'on hold');
select lives_ok($$select public.resume_ticket(pg_temp.one())$$, 'and resumes');
select is(pg_temp.state(), 'in_progress, assignee, started', 'in progress again');
select lives_ok($$select public.hold_ticket(pg_temp.one(), 'Still waiting')$$, 'and holds once more');

-- Reassigned during the work: back to assigned, so the new person presses Start.
select pg_temp.act('lead');
select lives_ok($$select public.assign_ticket(pg_temp.one(), '00000000-0000-0000-0000-000000012304')$$, 'the lead reassigns it while on hold');
select is(pg_temp.state(), 'assigned, member', 'back to assigned for the new person');

-- Refused: to the backup once, then back to new.
select pg_temp.act('member');
select lives_ok($$select public.refuse_ticket(pg_temp.one(), 'I am at Nashik')$$, 'the new person refuses');
select is(pg_temp.state(), 'assigned, backup, backup used', 'the backup has it');
select pg_temp.act('backup');
select lives_ok($$select public.refuse_ticket(pg_temp.one(), 'Me too')$$, 'the backup refuses');
select is(pg_temp.state(), 'new, nobody, backup used', 'new again, no loop');
select pg_temp.act('lead');
select lives_ok($$select public.assign_ticket(pg_temp.one(), '00000000-0000-0000-0000-000000012301')$$, 'the lead assigns again');
select pg_temp.act('assignee');
select lives_ok($$select public.refuse_ticket(pg_temp.one(), 'No tools')$$, 'refused a third time');
select is(pg_temp.state(), 'new, nobody, backup used', 'the backup is not used twice');

select pg_temp.act('lead');
select lives_ok($$select public.edit_ticket(pg_temp.one(), ' Oil leak under the pump ', 'low')$$, 'the lead changes title and priority');
select lives_ok($$select public.edit_ticket(pg_temp.one(), 'Oil leak under the pump', 'low')$$, 'saving the same values is fine');
select results_eq($$select title, priority from public.ticket where id = pg_temp.one()$$, $$values ('Oil leak under the pump', 'low')$$, 'both changed');
select throws_ok($$select public.edit_ticket(pg_temp.one(), '  ')$$, '23514', null, 'a blank title is refused');
select throws_ok($$select public.edit_ticket(pg_temp.one(), null, 'urgent')$$, '23514', null, 'an unknown priority is refused');
select lives_ok($$select public.assign_ticket(pg_temp.one(), '00000000-0000-0000-0000-000000012301')$$, 'assigned once more');
select lives_ok($$select public.cancel_ticket(pg_temp.one(), 'Water, not oil')$$, 'the lead cancels');
select is(pg_temp.state(), 'cancelled, assignee, backup used', 'cancelled, and still shows who had it');
select is((select cancelled_by_user_id from public.ticket where id = pg_temp.one()), '00000000-0000-0000-0000-000000012302', 'and who cancelled it');
select pg_temp.act('reporter');
select lives_ok($$select public.comment_ticket(pg_temp.one(), ' It still leaks ')$$, 'the reporter comments on the closed ticket');
select pg_temp.act('lead');
select lives_ok($$select public.reopen_ticket(pg_temp.one())$$, 'the lead reopens it');
select is(pg_temp.state(), 'new, nobody', 'new, with the backup unused again');
select is((select assignment_group_id from public.ticket where id = pg_temp.one()), '00000000-0000-0000-0000-000000012311', 'in the same group');

-- The timeline, in order. Only the hand-over is by the system.
select is(
  array(select kind from public.ticket_event where ticket_id = pg_temp.one() order by created_at),
  '{opened,moved,assigned,assigned,started,held,resumed,held,assigned,refused,backup,refused,assigned,refused,edited,assigned,cancelled,commented,reopened}',
  'every step is in the timeline once, and a save that changes nothing is not');
select results_eq(
  $$select kind, actor_user_id, note, data from public.ticket_event where ticket_id = pg_temp.one() and kind in ('moved', 'refused', 'backup') order by created_at limit 3$$,
  $$values ('moved', '00000000-0000-0000-0000-0000000a0002'::uuid, 'Mechanical job', '{"from": null, "to": "00000000-0000-0000-0000-000000012311"}'::jsonb),
           ('refused', '00000000-0000-0000-0000-000000012304', 'I am at Nashik', '{"from": "00000000-0000-0000-0000-000000012304"}'),
           ('backup', null, null, '{"to": "00000000-0000-0000-0000-000000012303"}')$$,
  'who, why, from and to');
select is(
  (select data from public.ticket_event where ticket_id = pg_temp.one() and kind = 'edited'),
  '{"from_title": "Oil leak", "to_title": "Oil leak under the pump", "from_priority": "high", "to_priority": "low"}',
  'an edit keeps the old and the new values');

-- Outbox: one ticket.<kind> event per timeline row. ticket.insert and ticket.update are the audit trigger's.
reset role;
select results_eq(
  $$select event_type, aggregate_id, payload ->> 'asset_id' from private.outbox_event
    where payload ? 'ticket_event_id' and aggregate_id = pg_temp.one() order by event_type, id$$,
  $$select 'ticket.' || e.kind, e.ticket_id, e.asset_id::text from public.ticket_event e
    join private.outbox_event o on o.payload ->> 'ticket_event_id' = e.id::text
    where e.ticket_id = pg_temp.one() order by 1, o.id$$,
  'one outbox event per timeline row, each pointing at its row');
select is(
  (select count(*)::int from private.outbox_event where payload ? 'ticket_event_id' and aggregate_id = pg_temp.one()),
  (select count(*)::int from public.ticket_event where ticket_id = pg_temp.one()), 'and no more than that');
select is(
  array(select distinct event_type from private.outbox_event
        where aggregate_id = pg_temp.one() and not payload ? 'ticket_event_id' order by 1),
  '{ticket.insert,ticket.update}', 'the only other events are the row changes of the audit trigger');
select is_empty($$select 1 from private.outbox_event where event_type like 'ticket_event.%'$$, 'the timeline adds no row events');
select is_empty(
  $$select 1 from private.outbox_event where payload ? 'ticket_event_id' and payload::text ~ 'Nashik|Waiting for a seal'$$,
  'a reason or comment is not in the event');
select isnt_empty(
  $$select 1 from public.audit_log where table_name = 'ticket' and record_id = pg_temp.one() and action = 'update'
    and actor_user_id = '00000000-0000-0000-0000-000000012302' and new_data ->> 'status' = 'cancelled'$$,
  'the audit log has the change and the person');
-- Who is alerted is in 12_9_ticket_alerts.
select lives_ok($$select private.fan_out_events()$$, 'the fan-out runs');
select is_empty($$select 1 from private.outbox_event where event_type like 'ticket.%' and published_at is null$$, 'it takes the ticket events');
select isnt_empty($$select 1 from public.notification where event_type = 'ticket.assigned' and payload ->> 'ticket_id' = pg_temp.one()::text$$, 'and alerts people');

-- ---------------------------------------------------------------- 5. Who a ticket can go to.
create function pg_temp.assign_to(p_who text) returns void language sql as $$
  select public.assign_ticket(pg_temp.one(), (select user_id from person where code = p_who)) $$;
select pg_temp.act('manager');
select throws_ok($$select pg_temp.assign_to('outsider')$$, '23514', null, 'not someone outside the group');
select throws_ok($$select pg_temp.assign_to('manager')$$, '23514', null, 'not a manager outside the group');
select throws_ok($$select pg_temp.assign_to('auditor')$$, '23514', null, 'not a member who may not work on tickets');
select throws_ok($$select pg_temp.assign_to('out_of_scope')$$, '23514', null, 'not a member who cannot work on this asset');
select throws_ok($$select pg_temp.assign_to('other_tenant')$$, '23514', null, 'not someone from another tenant');
select throws_ok($$select pg_temp.assign_to('nobody')$$, '23514', null, 'not nobody');
reset role;
update public.tenant_membership set status = 'disabled' where user_id = '00000000-0000-0000-0000-000000012304';
update public.assignment_group_member set deleted_at = now() where user_id = '00000000-0000-0000-0000-000000012301';
select pg_temp.act('manager');
select throws_ok($$select pg_temp.assign_to('member')$$, '23514', null, 'not someone who left the company');
select throws_ok($$select pg_temp.assign_to('assignee')$$, '23514', null, 'not someone who was taken out of the group');
select pg_temp.act('assignee');
select throws_ok($$select public.take_ticket(pg_temp.one())$$, '42501', null, 'who cannot take it either');
reset role;
update public.tenant_membership set status = 'active' where user_id = '00000000-0000-0000-0000-000000012304';
insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000012311', '00000000-0000-0000-0000-000000012301', 'member');
select pg_temp.act('manager');
select lives_ok($$select pg_temp.assign_to('lead')$$, 'the lead can be given the work');
select throws_ok($$select pg_temp.assign_to('lead')$$, '22023', null, 'not the person who already has it');

-- Moving: an active group of this tenant, another one than now. It clears the work and the used backup.
select throws_ok($$select public.move_ticket(pg_temp.one(), '00000000-0000-0000-0000-000000012313', 'x')$$, '23514', null, 'not to an inactive group');
select throws_ok($$select public.move_ticket(pg_temp.one(), '00000000-0000-0000-0000-00000001231b', 'x')$$, '23514', null, 'not to another tenant''s group');
select throws_ok($$select public.move_ticket(pg_temp.one(), null, 'x')$$, '23514', null, 'not to no group');
select throws_ok($$select public.move_ticket(pg_temp.one(), '00000000-0000-0000-0000-000000012311', 'x')$$, '22023', null, 'not to the group it is in');
select pg_temp.act('lead');
select lives_ok($$select public.refuse_ticket(pg_temp.one(), 'x')$$, 'the lead refuses, so the backup has it');
select pg_temp.act('backup');
select lives_ok($$select public.start_ticket(pg_temp.one())$$, 'the backup starts');
select pg_temp.act('outsider');
select lives_ok($$select public.move_ticket(pg_temp.one(), '00000000-0000-0000-0000-000000012312', 'Electrical fault')$$, 'someone from outside the group moves it to theirs');
select is(pg_temp.state(), 'new, nobody', 'new, nobody on it, and the backup unused');
select pg_temp.act('lead');
select throws_ok($$select public.take_ticket(pg_temp.one())$$, '42501', null, 'the old group''s lead has no say any more');
-- Electrical has a lead and no backup.
select pg_temp.act('outsider');
select lives_ok($$select public.take_ticket(pg_temp.one())$$, 'the new group''s lead takes it');
select lives_ok($$select public.refuse_ticket(pg_temp.one(), 'x')$$, 'and refuses it');
select is(pg_temp.state(), 'new, nobody', 'no backup in the group: new');
-- A group switched off keeps the tickets it has.
reset role;
update public.assignment_group set is_active = false where id = '00000000-0000-0000-0000-000000012312';
select pg_temp.act('outsider');
select lives_ok($$select public.take_ticket(pg_temp.one())$$, 'a group switched off still works on the tickets it has');

-- The backup must be able to do it, and not be the one who refuses.
select pg_temp.act('manager');
select lives_ok($$select public.move_ticket(pg_temp.one(), '00000000-0000-0000-0000-000000012311', 'back')$$, 'back to Mechanical');
select pg_temp.assign_to('backup');
select pg_temp.act('backup');
select lives_ok($$select public.refuse_ticket(pg_temp.one(), 'x')$$, 'the backup, assigned by hand, refuses');
-- 12.10: a backup who refuses counts as used, so the timer does not hand it back to them either.
select is(pg_temp.state(), 'new, nobody, backup used', 'it does not go to the backup who refused');
select pg_temp.act('manager');
select pg_temp.assign_to('member');
reset role;
update public.ticket set backup_at = null where id = pg_temp.one();  -- so only the scope can stop it
update public.user_group_assignment set scope_profile_id = '00000000-0000-0000-0000-0000000123f2' where user_id = '00000000-0000-0000-0000-000000012303';
select pg_temp.act('member');
select lives_ok($$select public.refuse_ticket(pg_temp.one(), 'x')$$, 'a member refuses while the backup cannot work on this asset');
select is(pg_temp.state(), 'new, nobody', 'it does not go to a backup who cannot work on it');

-- ---------------------------------------------------------------- 6. A reason where one is needed.
reset role;
create function pg_temp.blank(p_sql text, p_what text) returns setof text language plpgsql as $$
begin
  return next throws_ok(format(p_sql, 'null'), '23502', null, p_what || ' needs a reason');
  return next throws_ok(format(p_sql, quote_literal('  ')), '23502', null, p_what || ' needs more than spaces');
end;
$$;
select pg_temp.act('assignee');
select * from pg_temp.blank($$select public.refuse_ticket('00000000-0000-0000-0000-000000012322', %s)$$, 'a refusal');
select * from pg_temp.blank($$select public.hold_ticket('00000000-0000-0000-0000-000000012323', %s)$$, 'a hold');
select * from pg_temp.blank($$select public.comment_ticket('00000000-0000-0000-0000-000000012322', %s)$$, 'a comment');
select pg_temp.act('lead');
select * from pg_temp.blank($$select public.cancel_ticket('00000000-0000-0000-0000-000000012322', %s)$$, 'a cancellation');
reset role;
update public.assignment_group set is_active = true where id = '00000000-0000-0000-0000-000000012312';
select pg_temp.act('lead');
select * from pg_temp.blank($$select public.move_ticket('00000000-0000-0000-0000-000000012322', '00000000-0000-0000-0000-000000012312', %s)$$, 'a move');
select throws_ok($$select public.comment_ticket('00000000-0000-0000-0000-000000012322', repeat('x', 2001))$$, '23514', null, 'a comment over 2,000 characters is refused');
select results_eq(
  $$select status, assignee_user_id, backup_at from public.ticket where id = '00000000-0000-0000-0000-000000012322'$$,
  $$values ('assigned', '00000000-0000-0000-0000-000000012301'::uuid, null::timestamptz)$$, 'a refused action leaves the ticket as it was');

-- ---------------------------------------------------------------- 7. No way around the actions.
select pg_temp.act('manager');
select throws_ok(
  $$insert into public.ticket (tenant_id, ticket_no, ticket_type, asset_id, title, priority)
    values ('00000000-0000-0000-0000-00000000000a', 99, 'request', '00000000-0000-0000-0000-0000000123a1', 'x', 'low')$$,
  '42501', null, 'no direct insert');
select throws_ok($$update public.ticket set status = 'done'$$, '42501', null, 'no direct update');
select throws_ok($$delete from public.ticket$$, '42501', null, 'no direct delete');
select throws_ok(
  $$insert into public.ticket_event (tenant_id, ticket_id, asset_id, kind)
    values ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000012321', '00000000-0000-0000-0000-0000000123a1', 'started')$$,
  '42501', null, 'no direct timeline insert');
select throws_ok($$update public.ticket_event set note = 'x'$$, '42501', null, 'no direct timeline update');
select throws_ok($$delete from public.ticket_event$$, '42501', null, 'no direct timeline delete');
select throws_ok($$select * from private.ticket_counter$$, '42501', null, 'the counter cannot be read');
select throws_ok($$select private.lock_ticket('00000000-0000-0000-0000-000000012321', '{worker}')$$, '42501', null, 'the lock helper cannot be called');
select throws_ok($$select private.log_ticket_event(t, 'started') from public.ticket t$$, '42501', null, 'the log helper cannot be called');
reset role;
select throws_ok($$update public.ticket_event set note = 'x'$$, 'P0001', 'ticket_event is append-only', 'the timeline cannot be changed, not even by the owner');
select throws_ok($$delete from public.ticket_event$$, 'P0001', 'ticket_event is append-only', 'or removed');
select is_empty(
  $$select p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^[a-z]+_ticket$'
      and (has_function_privilege('anon', p.oid, 'execute') or not p.prosecdef or p.proconfig is null)$$,
  'every action is a definer with a fixed search_path, closed to anon');

-- ---------------------------------------------------------------- 8. Planned tickets: never two for one service.
insert into public.obligation (id, tenant_id, asset_id, name, obligation_type, interval_count, interval_unit, anchor, first_due_date) values
  ('00000000-0000-0000-0000-000000012331', '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000123a1', 'T123 service', 'service', 3, 'month', 'completion', '2027-02-01');
create function pg_temp.planned(p_no int, p_due date, p_obligation uuid default '00000000-0000-0000-0000-000000012331', p_type text default 'planned')
returns void language sql as $$
  insert into public.ticket (id, tenant_id, ticket_no, ticket_type, asset_id, title, priority, assignment_group_id, obligation_id, obligation_due_date)
  values (('00000000-0000-0000-0000-00000001234' || p_no)::uuid, '00000000-0000-0000-0000-00000000000a', 9100 + p_no, p_type,
          '00000000-0000-0000-0000-0000000123a1', 'T123 service', 'medium', '00000000-0000-0000-0000-000000012311', p_obligation, p_due) $$;
select throws_ok($$select pg_temp.planned(1, '2027-02-01', null)$$, '23514', null, 'a planned ticket needs its service');
select throws_ok($$select pg_temp.planned(1, null)$$, '23514', null, 'and its due date');
select throws_ok($$select pg_temp.planned(1, '2027-02-01', p_type => 'request')$$, '23514', null, 'and only a planned ticket has one');
select lives_ok($$select pg_temp.planned(1, '2027-02-01')$$, 'a planned ticket');
select throws_ok($$select pg_temp.planned(2, '2027-05-01')$$, '23505', 'duplicate key value violates unique constraint "ticket_open_obligation_uq"', 'one open ticket per service');
select pg_temp.act('lead');
select lives_ok($$select public.cancel_ticket('00000000-0000-0000-0000-000000012341', 'x')$$, 'it is cancelled');
reset role;
select throws_ok($$select pg_temp.planned(2, '2027-02-01')$$, '23505', 'duplicate key value violates unique constraint "ticket_obligation_due_uq"', 'the same due date is reopened, not copied');
select lives_ok($$select pg_temp.planned(2, '2027-05-01')$$, 'the next due date gets its own');
select pg_temp.act('lead');
select throws_ok($$select public.reopen_ticket('00000000-0000-0000-0000-000000012341')$$, '23505', null, 'the old one cannot reopen while the next is open');

-- ---------------------------------------------------------------- 9. A retired asset, and an asset that moves.
select pg_temp.act('reporter');
insert into made values ('retire', pg_temp.raise('a6')), ('moves', pg_temp.raise('a5'));
select pg_temp.act('manager');
select public.change_asset_status('00000000-0000-0000-0000-0000000123a6', 'disposed', 'Worn out');
select pg_temp.act('reporter');
select throws_ok($$select pg_temp.raise('a6')$$, '22023', null, 'a retired asset takes no new ticket');
select lives_ok($$select public.cancel_ticket((select id from made where name = 'retire'), 'Scrapped')$$, 'its open ticket can still be closed');
select pg_temp.act('manager');
select throws_ok($$select public.reopen_ticket((select id from made where name = 'retire'))$$, '22023', null, 'and not reopened');

-- The ticket follows the asset's scope. The assignee who loses it stays named; the lead gives it to someone else.
select public.move_ticket((select id from made where name = 'moves'), '00000000-0000-0000-0000-000000012311', 'x');
select lives_ok($$select public.assign_ticket((select id from made where name = 'moves'), '00000000-0000-0000-0000-000000012308')$$, 'assigned to a technician for Pune only');
select pg_temp.act('pune_tech');
select lives_ok($$select public.comment_ticket((select id from made where name = 'moves'), 'On my way')$$, 'who can work on it');
select pg_temp.act('out_of_scope');
select is((select count(*)::int from public.ticket), 0, 'the Mumbai planner sees no ticket');
select is((select count(*)::int from public.ticket_event), 0, 'and no timeline');
reset role;
update public.asset set location_id = '00000000-0000-0000-0000-0000000123e2' where id = '00000000-0000-0000-0000-0000000123a5';
select pg_temp.act('pune_tech');
select is_empty($$select 1 from public.ticket where id = (select id from made where name = 'moves')$$, 'the asset moves to Mumbai: the assignee no longer sees the ticket');
select is_empty($$select 1 from public.ticket_event where ticket_id = (select id from made where name = 'moves')$$, 'or its timeline');
select throws_ok($$select public.start_ticket((select id from made where name = 'moves'))$$, 'P0002', null, 'or acts on it');
select pg_temp.act('out_of_scope');
select is((select count(*)::int from public.ticket), 1, 'the Mumbai planner sees it now');
select is((select assignee_user_id from public.ticket), '00000000-0000-0000-0000-000000012308', 'with the old assignee still named');
select pg_temp.act('lead');
select throws_ok($$select public.assign_ticket((select id from made where name = 'moves'), '00000000-0000-0000-0000-000000012301');
                   select public.assign_ticket((select id from made where name = 'moves'), '00000000-0000-0000-0000-000000012308')$$,
  '23514', null, 'the lead cannot give it back to someone who lost the asset');
select lives_ok($$select public.assign_ticket((select id from made where name = 'moves'), '00000000-0000-0000-0000-000000012307')$$, 'and gives it to someone who can work in Mumbai');

-- ---------------------------------------------------------------- 10. A place on the ticket is not enough without the right.
-- The auditor only holds ticket.view. Make them lead, then assignee and reporter.
reset role;
update public.assignment_group_member set deleted_at = now() where user_id = '00000000-0000-0000-0000-000000012302';
update public.assignment_group_member set role = 'lead' where user_id = '00000000-0000-0000-0000-0000000a0005';
update public.ticket set assignee_user_id = '00000000-0000-0000-0000-0000000a0005' where title = 'T123 assigned';
update public.ticket set reported_by_user_id = '00000000-0000-0000-0000-0000000a0005' where title in ('T123 new', 'T123 assigned');
select is(
  (select string_agg(a || ':' || pg_temp.try('auditor', a, s), ' ')
   from (values ('assign', 'new'), ('take', 'new'), ('start', 'assigned'), ('refuse', 'assigned'), ('cancel', 'new'), ('comment', 'assigned')) v (a, s)),
  'assign:42501 take:42501 start:42501 refuse:42501 cancel:42501 comment:42501',
  'a lead, assignee or reporter who may only look does nothing');

-- The Mumbai planner now sees every ticket, but still works, manages and raises in Mumbai only.
select tests.grant('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000012307', 'ticket', '{view}');
update public.ticket set assignee_user_id = '00000000-0000-0000-0000-000000012307' where title = 'T123 assigned';
update public.ticket set reported_by_user_id = '00000000-0000-0000-0000-000000012307' where title = 'T123 new';
select is(
  (select string_agg(a || ':' || pg_temp.try('out_of_scope', a, s), ' ')
   from (values ('see', 'new'), ('assign', 'new'), ('take', 'new'), ('move', 'new'), ('start', 'assigned'), ('refuse', 'assigned'),
                ('edit', 'new'), ('cancel', 'new'), ('reopen', 'cancelled'), ('comment', 'new'), ('raise', 'new')) v (a, s)),
  'see:yes assign:42501 take:42501 move:42501 start:42501 refuse:42501 edit:42501 cancel:42501 reopen:42501 comment:42501 raise:P0002',
  'seeing a ticket outside the scope of ticket.work and ticket.manage does not allow acting on it');

-- ---------------------------------------------------------------- 11. Cross-tenant.
select * from tests.cross_tenant('public.ticket', 'ticket',
  '{"ticket_no":9201,"ticket_type":"request","asset_id":"00000000-0000-0000-0000-0000000123a1","title":"ct-row","priority":"low"}',
  '{"asset_id":"00000000-0000-0000-0000-0000000123ab"}');
insert into public.ticket (id, tenant_id, ticket_no, ticket_type, asset_id, title, priority) values
  ('00000000-0000-0000-0000-00000001232b', '00000000-0000-0000-0000-00000000000b', 9301, 'request', '00000000-0000-0000-0000-0000000123ab', 'B ticket', 'low');
select * from tests.cross_tenant('public.ticket_event', 'ticket',
  '{"ticket_id":"00000000-0000-0000-0000-000000012321","asset_id":"00000000-0000-0000-0000-0000000123a1","kind":"commented","note":"ct-row"}',
  '{"ticket_id":"00000000-0000-0000-0000-00000001232b","asset_id":"00000000-0000-0000-0000-0000000123ab"}');

select * from finish();
rollback;
