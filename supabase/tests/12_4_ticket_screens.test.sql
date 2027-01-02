-- Story 12.4: what the Tickets list and the ticket page read (docs/data-model-goal12.md §3, §11).
-- Part 1 matters most: the actions the page offers are exactly the ones the database accepts.
-- Uses the seed (one user per starter group: ...<a|b>000<n>) and adds people, as 12_3_ticket_engine does.
begin;
select plan(84);

-- ---------------------------------------------------------------- Fixtures, as postgres.
-- B is active here, so "another tenant" is stopped by the tenant check and not by read_only.
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000b';
insert into public.location (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000124e1', '00000000-0000-0000-0000-00000000000a', 'T124 Pune'),
  ('00000000-0000-0000-0000-0000000124e2', '00000000-0000-0000-0000-00000000000a', 'T124 Mumbai');
insert into public.asset_category (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000124c1', '00000000-0000-0000-0000-00000000000a', 'T124 Machines'),
  ('00000000-0000-0000-0000-0000000124cb', '00000000-0000-0000-0000-00000000000b', 'T124 Machines');
insert into public.asset (id, tenant_id, tag, name, category_id, location_id) values
  ('00000000-0000-0000-0000-0000000124a1', '00000000-0000-0000-0000-00000000000a', 'X124-PUMP',  'Pune pump',    '00000000-0000-0000-0000-0000000124c1', '00000000-0000-0000-0000-0000000124e1'),
  ('00000000-0000-0000-0000-0000000124a2', '00000000-0000-0000-0000-00000000000a', 'X124-MOTOR', 'Mumbai motor', '00000000-0000-0000-0000-0000000124c1', '00000000-0000-0000-0000-0000000124e2'),
  ('00000000-0000-0000-0000-0000000124a3', '00000000-0000-0000-0000-00000000000a', 'X124-OLD',   'Old pump',     '00000000-0000-0000-0000-0000000124c1', '00000000-0000-0000-0000-0000000124e1'),
  ('00000000-0000-0000-0000-0000000124ab', '00000000-0000-0000-0000-00000000000b', 'X124-B',     'B pump',       '00000000-0000-0000-0000-0000000124cb', null);
insert into public.obligation (id, tenant_id, asset_id, name, obligation_type, interval_count, interval_unit, anchor, first_due_date) values
  ('00000000-0000-0000-0000-0000000124d1', '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000124a1',
   'Quarterly service', 'service', 3, 'month', 'completion', date '2027-03-31');
insert into public.scope_profile (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000124f1', '00000000-0000-0000-0000-00000000000a', 'T124 Pune'),
  ('00000000-0000-0000-0000-0000000124f2', '00000000-0000-0000-0000-00000000000a', 'T124 Mumbai');
insert into public.scope_profile_rule (tenant_id, scope_profile_id, dimension, location_id) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000124f1', 'location', '00000000-0000-0000-0000-0000000124e1'),
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000124f2', 'location', '00000000-0000-0000-0000-0000000124e2');

-- role is their place in the group Mechanical. The auditor, the two scoped people and the one who left are in it
-- too: being in the group must not be enough. The outsider leads Electrical. "nobody" holds no right at all.
create temp table person (n serial, code text, user_id uuid, starter text, role text, scope uuid,
                          tenant_id uuid default '00000000-0000-0000-0000-00000000000a');
insert into person (code, user_id, starter, role, scope) values
  ('assignee',       '00000000-0000-0000-0000-000000012401', 'technician', 'member', null),
  ('lead',           '00000000-0000-0000-0000-000000012402', 'technician', 'lead',   null),
  ('backup',         '00000000-0000-0000-0000-000000012403', 'technician', 'backup', null),
  ('member',         '00000000-0000-0000-0000-000000012404', 'technician', 'member', null),
  ('manager',        '00000000-0000-0000-0000-0000000a0002', null,         null,     null),
  ('outsider',       '00000000-0000-0000-0000-000000012405', 'technician', null,     null),
  ('reporter',       '00000000-0000-0000-0000-0000000a0006', null,         null,     null),
  ('other_reporter', '00000000-0000-0000-0000-000000012406', 'reporter',   null,     null),
  ('auditor',        '00000000-0000-0000-0000-0000000a0005', null,         'member', null),
  ('mumbai_planner', '00000000-0000-0000-0000-000000012407', 'planner',    'member', '00000000-0000-0000-0000-0000000124f2'),
  ('pune_tech',      '00000000-0000-0000-0000-000000012408', 'technician', 'member', '00000000-0000-0000-0000-0000000124f1'),
  ('left',           '00000000-0000-0000-0000-000000012409', 'technician', 'member', null),
  ('nobody',         '00000000-0000-0000-0000-000000012410', 'none',       null,     null),
  ('other_tenant',   '00000000-0000-0000-0000-0000000b0001', null,         null,     null);
update person set tenant_id = '00000000-0000-0000-0000-00000000000b' where code = 'other_tenant';
grant select on person to authenticated;
insert into auth.users (instance_id, id, aud, role, email)
select '00000000-0000-0000-0000-000000000000', user_id, 'authenticated', 'authenticated', 't124.' || code || '@example.com'
from person where starter is not null;
insert into public.user_profile (id, display_name, email)
select user_id, 'T124 ' || code, 't124.' || code || '@example.com' from person where starter is not null;
insert into public.tenant_membership (tenant_id, user_id) select tenant_id, user_id from person where starter is not null;
insert into public.user_group_assignment (tenant_id, user_id, security_group_id, scope_profile_id)
select p.tenant_id, p.user_id, g.id, p.scope
from person p join public.security_group g on g.tenant_id = p.tenant_id and g.template_code = 'starter.' || p.starter;

insert into public.assignment_group (id, tenant_id, name) values
  ('00000000-0000-0000-0000-000000012411', '00000000-0000-0000-0000-00000000000a', 'T124 Mechanical'),
  ('00000000-0000-0000-0000-000000012412', '00000000-0000-0000-0000-00000000000a', 'T124 Electrical');
insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role)
select tenant_id, '00000000-0000-0000-0000-000000012411'::uuid, user_id, role from person where role is not null
union all
select tenant_id, '00000000-0000-0000-0000-000000012412', user_id, 'lead' from person where code = 'outsider';
-- The outsider was in Mechanical once.
insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role, deleted_at)
select tenant_id, '00000000-0000-0000-0000-000000012411', user_id, 'member', now() from person where code = 'outsider';

-- One ticket per status on the Pune pump, in Mechanical, raised by "reporter", with "assignee" on it. Then:
-- 7 no group, 8 cancelled on a disposed asset, 9 in Electrical on the Mumbai motor, 10 planned, 11 in B.
create temp table tk (n int, title text, status text, priority text, ticket_type text, asset text, grp text);
insert into tk values
  (1,  'T124 new',         'new',         'medium', 'breakdown', 'a1', '11'),
  (2,  'T124 assigned',    'assigned',    'low',    'breakdown', 'a1', '11'),
  (3,  'T124 in_progress', 'in_progress', 'high',   'breakdown', 'a1', '11'),
  (4,  'T124 on_hold',     'on_hold',     'medium', 'breakdown', 'a1', '11'),
  (5,  'T124 done',        'done',        'high',   'breakdown', 'a1', '11'),
  (6,  'T124 cancelled',   'cancelled',   'low',    'breakdown', 'a1', '11'),
  (7,  'T124 no group',    'new',         'high',   'request',   'a1', null),
  (8,  'T124 disposed',    'cancelled',   'high',   'breakdown', 'a3', '11'),
  (9,  'T124 100% load',   'new',         'medium', 'breakdown', 'a2', '12'),
  (10, 'T124 planned',     'assigned',    'medium', 'planned',   'a1', '11');
insert into public.ticket (id, tenant_id, ticket_no, ticket_type, asset_id, title, priority, status, assignment_group_id, assignee_user_id,
                           reported_by_user_id, started_at, held_at, finished_at, obligation_id, obligation_due_date)
select ('00000000-0000-0000-0000-0000001240' || lpad(n::text, 2, '0'))::uuid, '00000000-0000-0000-0000-00000000000a', 912400 + n, ticket_type,
       ('00000000-0000-0000-0000-0000000124' || asset)::uuid, title, priority, status, ('00000000-0000-0000-0000-0000000124' || grp)::uuid,
       case when status <> 'new' then '00000000-0000-0000-0000-000000012401'::uuid end,
       case when ticket_type <> 'planned' then '00000000-0000-0000-0000-0000000a0006'::uuid end,
       case when status in ('in_progress', 'on_hold') then now() end, case when status = 'on_hold' then now() end,
       case when status = 'done' then now() end,
       case when ticket_type = 'planned' then '00000000-0000-0000-0000-0000000124d1'::uuid end,
       case when ticket_type = 'planned' then date '2027-03-31' end
from tk;
insert into public.ticket (id, tenant_id, ticket_no, ticket_type, asset_id, title, priority) values
  ('00000000-0000-0000-0000-000000124011', '00000000-0000-0000-0000-00000000000b', 912411, 'breakdown', '00000000-0000-0000-0000-0000000124ab', 'T124 in B', 'high');
update public.asset set status = 'disposed', status_reason = 'Sold',
  status_id = (select id from public.asset_status where tenant_id = '00000000-0000-0000-0000-00000000000a' and system_status = 'disposed' limit 1)
where id = '00000000-0000-0000-0000-0000000124a3';
update public.tenant_membership set status = 'disabled' where user_id = '00000000-0000-0000-0000-000000012409';

create function pg_temp.act(p_who text) returns void language sql as $$
  select tests.act_as(user_id, tenant_id) from person where code = p_who $$;
create function pg_temp.id(p_n int) returns uuid language sql immutable as $$
  select ('00000000-0000-0000-0000-0000001240' || lpad(p_n::text, 2, '0'))::uuid $$;
-- The numbers of one page, without the fixture's 912400, in the order shown.
create function pg_temp.nos(p_who text, p_view text, p_term text default 'T124', p_type text default null, p_priority text default null,
                            p_status text default null, p_group uuid default null) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.act(p_who);
  select string_agg((l.ticket_no - 912400)::text, ' ' order by l.ord) into v
  from public.list_tickets(p_view, p_term, p_type, p_priority, p_status, p_group, p_limit => 100)
       with ordinality l (id, ticket_no, ticket_type, title, priority, status, asset_id, asset_name, tag, group_name, assignee_user_id, assignee_name,
                          respond_by, fix_by, held_at, ord);
  reset role;
  return v;
end;
$$;

-- ---------------------------------------------------------------- 1. The actions offered are the actions accepted.
-- Tries one action and undoes it. True when it worked.
create function pg_temp.works(p_who text, p_action text, t uuid) returns boolean language plpgsql as $$
declare v boolean := false;
begin
  perform pg_temp.act(p_who);
  begin
    case p_action
      when 'assign'  then perform public.assign_ticket(t, '00000000-0000-0000-0000-000000012404');
      when 'take'    then perform public.take_ticket(t);
      when 'move'    then perform public.move_ticket(t, '00000000-0000-0000-0000-000000012412', 'Electrical fault');
      when 'start'   then perform public.start_ticket(t);
      when 'hold'    then perform public.hold_ticket(t, 'Waiting for a seal');
      when 'resume'  then perform public.resume_ticket(t);
      when 'finish'  then perform public.finish_ticket(t, private.tenant_today());
      when 'refuse'  then perform public.refuse_ticket(t, 'Away until Monday');
      when 'edit'    then perform public.edit_ticket(t, p_title => 'Another title');
      when 'cancel'  then perform public.cancel_ticket(t, 'Not a leak');
      when 'reopen'  then perform public.reopen_ticket(t);
      when 'comment' then perform public.comment_ticket(t, 'Sand on the floor');
    end case;
    raise exception 'worked' using errcode = 'TT000';
  exception when sqlstate 'TT000' then v := true;
            when others then null;
  end;
  reset role;
  return v;
end;
$$;
create function pg_temp.offered(p_who text, t uuid) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.act(p_who);
  select array_to_string(d.actions, ' ') into v from public.ticket_detail(t) d;
  reset role;
  return coalesce(v, '');
end;
$$;
create function pg_temp.accepted(p_who text, t uuid) returns text language sql as $$
  select coalesce(string_agg(a, ' ' order by a), '')
  from unnest(array['take', 'assign', 'move', 'start', 'hold', 'resume', 'finish', 'refuse', 'edit', 'cancel', 'reopen', 'comment']) a
  where pg_temp.works(p_who, a, t) $$;
-- Every person, on a ticket of every status, one without a group and one on a disposed asset.
select is((select string_agg(i || ': ' || pg_temp.offered(p.code, pg_temp.id(i)), ', ' order by i) from generate_series(1, 8) i),
          (select string_agg(i || ': ' || pg_temp.accepted(p.code, pg_temp.id(i)), ', ' order by i) from generate_series(1, 8) i),
          p.code || ': the page offers exactly the actions the database accepts')
from person p order by p.n;
-- And those lists are not all empty.
select is(pg_temp.offered(who, pg_temp.id(n)), want, who || ' on ticket ' || n || ': ' || case want when '' then 'no button' else want end)
from (values
  ('lead',           1, 'assign cancel comment edit move take'),
  ('manager',        1, 'assign cancel comment edit move'),      -- not in the group: no Take
  ('member',         1, 'comment move take'),
  ('outsider',       1, 'comment move'),
  ('reporter',       1, 'cancel comment'),
  ('reporter',       2, 'comment'),
  ('other_reporter', 1, ''),
  ('auditor',        1, ''),
  ('assignee',       2, 'comment move refuse start'),
  ('lead',           2, 'assign cancel comment edit move start'),
  ('assignee',       3, 'comment finish hold move'),
  ('assignee',       4, 'comment move resume'),
  ('lead',           5, 'comment'),
  ('lead',           6, 'comment reopen'),
  ('manager',        7, 'cancel comment edit move'),             -- no group: nobody to assign
  ('manager',        8, 'comment'),                              -- a disposed asset takes no reopen
  ('pune_tech',      1, 'comment move take'),
  ('mumbai_planner', 1, '')) v (who, n, want);
update public.tenant set status = 'read_only' where id = '00000000-0000-0000-0000-00000000000a';
select is((select string_agg(pg_temp.offered(p.code, pg_temp.id(i)), '') from person p cross join generate_series(1, 8) i), '',
          'read-only tenant: no button for anyone');
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000a';

-- ---------------------------------------------------------------- 2. The list: views, filters, order, rights.
select is(pg_temp.nos(who, view), want, format('%s: %s', who, view))
from (values
  ('manager',        'all',        '3 7 1 4 9 10 2'),  -- open only; high first, then the oldest
  ('reporter',       'mine',       '3 7 1 4 9 2'),     -- what I reported
  ('assignee',       'mine',       '3 4 10 2'),        -- what is assigned to me
  ('lead',           'mine',       null),
  ('lead',           'my_groups',  '3 1 4 10 2'),
  ('outsider',       'my_groups',  '9'),               -- Electrical only; they left Mechanical
  ('manager',        'my_groups',  null),
  ('manager',        'unassigned', '7 1 9'),           -- with and without a group
  ('mumbai_planner', 'all',        '9'),               -- location scope
  ('pune_tech',      'all',        '3 7 1 4 10 2'),
  ('other_tenant',   'all',        '11'),
  ('nobody',         'all',        null)) v (who, view, want);
select is(pg_temp.nos('manager', 'all', term, type, priority, status, grp::uuid), want, 'filter: ' || label)
from (values
  ('type',                    'T124',       'request', null,   null,        null,                                   '7'),
  ('priority',                'T124',       null,      'low',  null,        null,                                   '2'),
  ('status on hold',          'T124',       null,      null,   'on_hold',   null,                                   '4'),
  ('status done',             'T124',       null,      null,   'done',      null,                                   '5'),
  ('status cancelled, newest first', 'T124', null,     null,   'cancelled', null,                                   '8 6'),
  ('group',                   'T124',       null,      null,   null,        '00000000-0000-0000-0000-000000012412', '9'),
  ('all at once',             'T124',       'planned', 'medium', 'assigned', '00000000-0000-0000-0000-000000012411', '10'),
  ('ticket number, as shown', ' t-912403 ', null,      null,   null,        null,                                   '3'),
  ('ticket number, digits',   '912403',     null,      null,   null,        null,                                   '3'),
  ('asset tag',               'x124-motor', null,      null,   null,        null,                                   '9'),
  ('asset name',              'Mumbai mot', null,      null,   null,        null,                                   '9'),
  ('a % is a letter, not a wildcard', '0% l', null,    null,   null,        null,                                   '9'),
  ('nothing matches',         'T124 zzz',   null,      null,   null,        null,                                   null)
) v (label, term, type, priority, status, grp, want);
select is(pg_temp.nos('manager', 'unassigned', p_status => 'cancelled'), null, 'unassigned is about open tickets, whatever the status filter');

select pg_temp.act('manager');
select results_eq(
  $$select ticket_no, ticket_type, title, priority, status, asset_name, tag, group_name, assignee_user_id, assignee_name
    from public.list_tickets('all', 'T-912403')$$,
  $$values (912403::bigint, 'breakdown', 'T124 in_progress', 'high', 'in_progress', 'Pune pump', 'X124-PUMP', 'T124 Mechanical',
            '00000000-0000-0000-0000-000000012401'::uuid, 'T124 assignee')$$,
  'a row carries the names of the asset, the group and the assignee');
select throws_ok($$select * from public.list_tickets('everything')$$, '22023', null, 'an unknown view is refused');
select throws_ok($$select * from public.list_tickets(null)$$, '22023', null, 'no view is refused');
select throws_ok($$select * from public.list_tickets('all', p_limit => 101)$$, '22023', null, 'a page has at most 100 rows');
reset role;

-- Every page once, two rows at a time, with ties on priority.
create function pg_temp.walk(p_status text) returns text language plpgsql as $$
declare r record; v_prio text; v_no bigint; v_all text := ''; v_n int;
begin
  perform pg_temp.act('manager');
  for i in 1..20 loop
    v_n := 0;
    for r in select * from public.list_tickets('all', 'T124', p_status => p_status, p_after_priority => v_prio, p_after_no => v_no, p_limit => 2) loop
      v_all := v_all || ' ' || (r.ticket_no - 912400); v_prio := r.priority; v_no := r.ticket_no; v_n := v_n + 1;
    end loop;
    exit when v_n = 0;
  end loop;
  reset role;
  return btrim(v_all);
end;
$$;
select is(pg_temp.walk(null), '3 7 1 4 9 10 2', 'paging: every open ticket once, in order, across ties');
select is(pg_temp.walk('cancelled'), '8 6', 'paging: every cancelled ticket once');

-- The tab numbers are the lengths of the lists.
create function pg_temp.counts(p_who text, p_status text default null) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.act(p_who);
  select concat_ws(' ', c.mine, c.my_groups, c.unassigned, c."all") into v from public.ticket_counts('T124', p_status => p_status) c;
  reset role;
  return v;
end;
$$;
select is((select string_agg(p.code || ' ' || pg_temp.counts(p.code), ', ' order by p.n) from person p),
          (select string_agg(p.code || ' ' || (select string_agg(coalesce(cardinality(string_to_array(pg_temp.nos(p.code, x.v), ' ')), 0)::text, ' ' order by x.n)
                                               from unnest(array['mine', 'my_groups', 'unassigned', 'all']) with ordinality x (v, n)), ', ' order by p.n) from person p),
          'the counts are the lengths of the four lists, for everyone');
select is(pg_temp.counts('assignee', 'cancelled'), '2 2 0 2', 'the counts follow the status filter');

-- ---------------------------------------------------------------- 3. The ticket page.
select pg_temp.act('manager');
select results_eq(
  $$select title, asset_name, tag, location_id, group_name, lead_name, backup_name, assignee_name, assignee_role, reported_by_user_id,
           reported_by_name, obligation_name, obligation_due_date from public.ticket_detail(pg_temp.id(10))$$,
  $$values ('T124 planned', 'Pune pump', 'X124-PUMP', '00000000-0000-0000-0000-0000000124e1'::uuid, 'T124 Mechanical', 'T124 lead', 'T124 backup',
            'T124 assignee', 'member', null::uuid, null::text, 'Quarterly service', date '2027-03-31')$$,
  'a planned ticket: its group and people, its service and the due date');
select pg_temp.act('reporter');
select results_eq(
  $$select obligation_name, obligation_due_date from public.ticket_detail(pg_temp.id(10))$$,
  $$values (null::text, date '2027-03-31')$$, 'the service name needs the right to see services');
reset role;
select pg_temp.act('nobody');
select is_empty($$select * from public.ticket_detail(pg_temp.id(1))$$, 'no right: no ticket page');
reset role;

-- Somebody sees tickets but not assets: the ticket still shows, without the asset's name.
select tests.grant('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000012410', 'ticket', '{view}');
select pg_temp.act('nobody');
select results_eq($$select ticket_no, asset_name, tag from public.list_tickets('all', 'T124 on_hold')$$,
                  $$values (912404::bigint, null::text, null::text)$$, 'ticket.view alone: the list hides the asset name');
reset role;

-- The timeline of a real walk: names, the person or group given to, the reason, newest first.
create temp table made (id uuid);
grant all on made to authenticated;
select pg_temp.act('reporter');
insert into made select public.raise_ticket('00000000-0000-0000-0000-0000000124a1', 'breakdown', 'T124 walk');
select pg_temp.act('manager');
select public.move_ticket((select id from made), '00000000-0000-0000-0000-000000012411', 'A mechanical fault');
select pg_temp.act('lead');
select public.assign_ticket((select id from made), '00000000-0000-0000-0000-000000012401');
select pg_temp.act('assignee');
select public.refuse_ticket((select id from made), 'Away');
select results_eq(
  $$select kind, actor_name, to_name, note from public.ticket_timeline((select id from made))$$,
  $$select v.k, case when v.n = 5 then p.display_name else v.a end, v.t, v.r
    from (values (1, 'backup', null, 'T124 backup', null), (2, 'refused', 'T124 assignee', null, 'Away'),
                 (3, 'assigned', 'T124 lead', 'T124 assignee', null), (4, 'moved', 'TEST plant.a@example.com', 'T124 Mechanical', 'A mechanical fault'),
                 (5, 'opened', null, null, null)) v (n, k, a, t, r)
    left join lateral (select private.member_name('00000000-0000-0000-0000-0000000a0006') as display_name) p on true order by v.n$$,
  'the timeline names who did each step and who or which group got the ticket');
select is((select assignee_role from public.ticket_detail((select id from made))), 'backup', 'the page says the assignee is the backup');
reset role;
select pg_temp.act('mumbai_planner');
select is_empty($$select * from public.ticket_timeline((select id from made))$$, 'another location: no timeline');
reset role;
-- Somebody who left keeps their place on the ticket, without a name.
update public.tenant_membership set status = 'disabled' where user_id = '00000000-0000-0000-0000-000000012401';
select pg_temp.act('manager');
select results_eq($$select assignee_user_id, assignee_name from public.ticket_detail(pg_temp.id(2))$$,
                  $$values ('00000000-0000-0000-0000-000000012401'::uuid, null::text)$$, 'an assignee who left has an id and no name');
reset role;
update public.tenant_membership set status = 'active' where user_id = '00000000-0000-0000-0000-000000012401';

-- ---------------------------------------------------------------- 4. The Assign picker.
create function pg_temp.pick(p_who text, t uuid) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.act(p_who);
  select string_agg(replace(a.display_name, 'T124 ', '') || '/' || a.role, ' ') into v from public.ticket_assignees(t) a;
  reset role;
  return v;
end;
$$;
-- Not the auditor (no right to work), the Mumbai planner (wrong location), the one who left, or the ex-member.
select is(pg_temp.pick('lead', pg_temp.id(1)), 'assignee/member backup/backup lead/lead member/member pune_tech/member',
          'picker: only people in the group who may work on this asset');
select is(pg_temp.pick('lead', pg_temp.id(2)), 'backup/backup lead/lead member/member pune_tech/member', 'picker: not the person who has it');
update public.ticket set asset_id = '00000000-0000-0000-0000-0000000124a2' where id = pg_temp.id(1);
select is(pg_temp.pick('lead', pg_temp.id(1)), 'assignee/member backup/backup lead/lead member/member mumbai_planner/member',
          'picker: another location, other people');
select is((select string_agg(who, ' ') from unnest(array['member', 'outsider', 'reporter', 'auditor', 'nobody', 'other_tenant']) who
           where pg_temp.pick(who, pg_temp.id(1)) is not null), null, 'picker: empty for anyone who may not assign');
select is(pg_temp.pick('lead', pg_temp.id(6)), null, 'picker: empty on a closed ticket');
-- Each person in the picker can really be given the ticket.
create function pg_temp.assignable(p_user uuid, t uuid) returns boolean language plpgsql as $$
begin
  perform pg_temp.act('lead');
  perform public.assign_ticket(t, p_user);
  raise exception 'worked' using errcode = 'TT000';
exception when sqlstate 'TT000' then return true;
          when others then return false;
end;
$$;
select is((select string_agg(p.code, ' ' order by p.code) from person p where pg_temp.assignable(p.user_id, pg_temp.id(1))),
          'assignee backup lead member mumbai_planner', 'picker: the same people assign_ticket accepts');

-- ---------------------------------------------------------------- 5. Who may call what.
select is((select string_agg(p.proname, ' ' order by p.proname) from pg_proc p
           where p.oid in ('public.list_tickets(text,text,text,text,text,uuid,text,bigint,integer)'::regprocedure,
                           'public.ticket_counts(text,text,text,text,uuid)'::regprocedure, 'public.ticket_detail(uuid)'::regprocedure,
                           'public.ticket_timeline(uuid)'::regprocedure, 'public.ticket_assignees(uuid)'::regprocedure)
             and (has_function_privilege('anon', p.oid, 'execute') or not has_function_privilege('authenticated', p.oid, 'execute'))),
          null, 'signed-in users only');
select is((select string_agg(p.proname, ' ' order by p.proname) from pg_proc p
           where p.proname in ('list_tickets', 'ticket_counts', 'ticket_detail', 'ticket_timeline') and p.prosecdef),
          null, 'the reads run with the caller''s own rights');
select ok(not has_function_privilege('authenticated', 'private.ticket_roles(public.ticket)', 'execute'), 'ticket_roles is not callable');

select * from finish();
rollback;
