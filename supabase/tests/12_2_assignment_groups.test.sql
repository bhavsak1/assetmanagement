-- Story 12.2: assignment groups, their people, ticket_people() and save_assignment_group().
-- The ticket and ticket_config grid and the Reporter group are in 1_6_starter_groups.test.sql.
-- Uses the seed: tenant A (...0a, active) and B (...0b, read_only) with one user per starter group
-- (...<a|b>000<n>: 1 admin, 2 plant manager, 3 planner, 4 technician, 5 auditor, 6 reporter),
-- test.user a1 in A and B with no groups.
begin;
select plan(67);

insert into public.assignment_group (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000122a1', '00000000-0000-0000-0000-00000000000a', 'Seed group'),
  ('00000000-0000-0000-0000-0000000122b1', '00000000-0000-0000-0000-00000000000b', 'B group');
insert into public.assignment_group_member (id, tenant_id, assignment_group_id, user_id, role) values
  ('00000000-0000-0000-0000-0000000122a2', '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000122a1', '00000000-0000-0000-0000-0000000a0004', 'member'),
  ('00000000-0000-0000-0000-0000000122b2', '00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-0000000122b1', '00000000-0000-0000-0000-0000000b0004', 'member');

-- No grant.
select tests.act_as('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000000a');
select is((select count(*)::int from public.assignment_group), 0, 'no grant: no groups');
select is((select count(*)::int from public.assignment_group_member), 0, 'no grant: no members');
select is((select count(*)::int from public.assignment_group_people()), 0, 'no grant: no names');
select throws_ok(
  $$insert into public.assignment_group (tenant_id, name) values ('00000000-0000-0000-0000-00000000000a', 'x')$$,
  '42501', null, 'no grant: cannot add a group'
);

-- ticket.view reads, and nothing more.
reset role;
select tests.grant('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a1', 'ticket', '{view}');
select tests.act_as('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000000a');
select is((select count(*)::int from public.assignment_group), 1, 'ticket.view reads groups');
select results_eq(
  'select role, display_name from public.assignment_group_people()',
  $$values ('member', 'TEST tech.a@example.com')$$, 'ticket.view reads the people with names'
);
select throws_ok(
  $$select public.save_assignment_group('x', true, '{}')$$, '42501', null, 'ticket.view cannot save a group'
);

-- ticket_config.view reads too, without ticket.view (the planner holds both, so use a fresh grant).
reset role;
update public.user_group_assignment set deleted_at = now() where user_id = '00000000-0000-0000-0000-0000000000a1';
select tests.grant('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a1', 'ticket_config', '{view}');
select tests.act_as('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000000a');
select ok(not private.has_permission('ticket', 'view'), 'ticket.view is gone again');
select is((select count(*)::int from public.assignment_group), 1, 'ticket_config.view reads groups');
select is((select count(*)::int from public.assignment_group_member), 1, 'ticket_config.view reads members');
select is_empty($$update public.assignment_group set name = 'x' returning 1$$, 'ticket_config.view cannot rename');
select is_empty($$update public.assignment_group_member set deleted_at = now() returning 1$$, 'ticket_config.view cannot remove a member');
select throws_ok(
  $$insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role)
    values ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000122a1', '00000000-0000-0000-0000-0000000a0003', 'lead')$$,
  '42501', null, 'ticket_config.view cannot add a member'
);
select is((select count(*)::int from public.ticket_people()), 0, 'ticket_config.view gets no member picker');

-- ticket_config.manage writes.
reset role;
select tests.grant('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a1', 'ticket_config', '{manage}');
select tests.act_as('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000000a');
select isnt_empty($$update public.assignment_group set is_active = false where name = 'Seed group' returning 1$$, 'manage deactivates a group');
select isnt_empty($$update public.assignment_group_member set deleted_at = now() returning 1$$, 'manage removes a member');
select throws_ok($$update public.assignment_group set deleted_at = now()$$, '42501', null, 'a group cannot be deleted, not even softly');
select throws_ok($$delete from public.assignment_group$$, '42501', null, 'a group cannot be hard deleted');
select throws_ok($$delete from public.assignment_group_member$$, '42501', null, 'a member cannot be hard deleted');
select throws_ok($$update public.assignment_group_member set role = 'lead'$$, '42501', null, 'a role is not edited in place');

-- Review point: an admin makes "Pune mechanical" with a lead and a backup.
select tests.act_as('00000000-0000-0000-0000-0000000a0001', '00000000-0000-0000-0000-00000000000a');
select lives_ok(
  $$select public.save_assignment_group('  Pune mechanical ', true, '{00000000-0000-0000-0000-0000000a0001}',
      p_lead => '00000000-0000-0000-0000-0000000a0003', p_backup => '00000000-0000-0000-0000-0000000a0004')$$,
  'Tenant Admin makes Pune mechanical'
);
create function pg_temp.pune() returns uuid language sql stable as $$
  select id from public.assignment_group where name = 'Pune mechanical' $$;
create function pg_temp.pune_people() returns setof text language sql stable as $$
  select role || ':' || right(user_id::text, 5) from public.assignment_group_member
  where assignment_group_id = pg_temp.pune() and deleted_at is null order by 1 $$;
select is(array(select pg_temp.pune_people()), '{backup:a0004,lead:a0003,member:a0001}', 'name trimmed; lead, backup and member saved');

-- At most one live lead, one live backup, one row per person.
select throws_ok(
  $$insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role)
    values ('00000000-0000-0000-0000-00000000000a', pg_temp.pune(), '00000000-0000-0000-0000-0000000a0002', 'lead')$$,
  '23505', null, 'no second live lead'
);
select throws_ok(
  $$insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role)
    values ('00000000-0000-0000-0000-00000000000a', pg_temp.pune(), '00000000-0000-0000-0000-0000000a0002', 'backup')$$,
  '23505', null, 'no second live backup'
);
select throws_ok(
  $$select public.save_assignment_group('Twice', true, '{}',
      p_lead => '00000000-0000-0000-0000-0000000a0003', p_backup => '00000000-0000-0000-0000-0000000a0003')$$,
  '23505', null, 'one person cannot be lead and backup'
);
select is_empty($$select 1 from public.assignment_group where name = 'Twice'$$, 'a refused save leaves nothing behind');

-- Swap lead and backup in one save; the unchanged member row stays.
create temp table member_row as select id from public.assignment_group_member
  where assignment_group_id = pg_temp.pune() and role = 'member' and deleted_at is null;
select lives_ok(
  $$select public.save_assignment_group('Pune mechanical', true, '{00000000-0000-0000-0000-0000000a0001}', pg_temp.pune(),
      '00000000-0000-0000-0000-0000000a0004', '00000000-0000-0000-0000-0000000a0003')$$,
  'lead and backup swap'
);
select is(array(select pg_temp.pune_people()), '{backup:a0003,lead:a0004,member:a0001}', 'swapped');
select results_eq(
  $$select id from public.assignment_group_member where assignment_group_id = pg_temp.pune() and role = 'member' and deleted_at is null$$,
  'select id from member_row', 'an unchanged member keeps its row'
);

-- Names, unknown ids and people from elsewhere.
select throws_ok($$select public.save_assignment_group('PUNE mechanical', true, '{}')$$, '23505', null, 'names are unique, whatever the case');
select throws_ok($$select public.save_assignment_group('   ', true, '{}')$$, '23514', null, 'a blank name is refused');
select throws_ok(
  $$select public.save_assignment_group('x', true, '{}', '00000000-0000-0000-0000-0000000122b1')$$,
  'P0002', null, 'another tenant''s group is not found'
);
select throws_ok(
  $$select public.save_assignment_group('Stranger', true, '{00000000-0000-0000-0000-0000000b0004}')$$,
  '23503', null, 'a person from another tenant is refused'
);

-- The picker: active people who hold ticket.work, for ticket_config.manage.
select is(
  array(select right(user_id::text, 5) from public.ticket_people() order by 1),
  '{a0001,a0002,a0003,a0004}', 'the picker lists admin, plant manager, planner and technician only'
);
reset role;
update public.user_group_assignment set effective_to = now() where user_id = '00000000-0000-0000-0000-0000000a0003';
update public.tenant_membership set status = 'disabled' where user_id = '00000000-0000-0000-0000-0000000a0004';
update public.user_profile set kind = 'integration' where id = '00000000-0000-0000-0000-0000000a0002';
select tests.act_as('00000000-0000-0000-0000-0000000a0001', '00000000-0000-0000-0000-00000000000a');
select is(
  array(select right(user_id::text, 5) from public.ticket_people() order by 1),
  '{a0001}', 'an ended right, a disabled member and an integration user are left out'
);
select is(
  (select display_name from public.assignment_group_people() where user_id = '00000000-0000-0000-0000-0000000a0004'),
  null, 'someone who left stays in the group without a name'
);
reset role;
update public.user_group_assignment set effective_to = null where user_id = '00000000-0000-0000-0000-0000000a0003';
update public.tenant_membership set status = 'active' where user_id = '00000000-0000-0000-0000-0000000a0004';
update public.user_profile set kind = 'person' where id = '00000000-0000-0000-0000-0000000a0002';

-- L1: Plant Manager changes groups; Technician, Planner, Auditor and Reporter cannot.
select tests.act_as('00000000-0000-0000-0000-0000000a0002', '00000000-0000-0000-0000-00000000000a');
select lives_ok($$select public.save_assignment_group('Stores', false, '{}')$$, 'Plant Manager makes an inactive group');

create function pg_temp.cannot_change(p_who text) returns setof text language plpgsql as $$
begin
  return next throws_ok(
    format('select public.save_assignment_group(%L, true, %L, %L)', 'x', '{}', pg_temp.pune()), '42501', null, p_who || ' cannot save Pune mechanical');
  return next is_empty($q$update public.assignment_group set name = 'x' returning 1$q$, p_who || ' cannot update a group directly');
end;
$$;
select tests.act_as('00000000-0000-0000-0000-0000000a0004', '00000000-0000-0000-0000-00000000000a');
select isnt_empty($$select 1 from public.assignment_group where name = 'Pune mechanical'$$, 'Technician sees Pune mechanical');
select * from pg_temp.cannot_change('Technician');
select tests.act_as('00000000-0000-0000-0000-0000000a0003', '00000000-0000-0000-0000-00000000000a');
select * from pg_temp.cannot_change('Planner');
select tests.act_as('00000000-0000-0000-0000-0000000a0005', '00000000-0000-0000-0000-00000000000a');
select * from pg_temp.cannot_change('Auditor');
select tests.act_as('00000000-0000-0000-0000-0000000a0006', '00000000-0000-0000-0000-00000000000a');
select * from pg_temp.cannot_change('Reporter');

-- Read-only tenant: reads work, writes do not.
select tests.act_as('00000000-0000-0000-0000-0000000b0001', '00000000-0000-0000-0000-00000000000b');
select is((select count(*)::int from public.assignment_group), 1, 'read-only tenant still reads');
select throws_ok($$select public.save_assignment_group('x', true, '{}')$$, '42501', null, 'read-only tenant cannot save');
select throws_ok(
  $$insert into public.assignment_group (tenant_id, name) values ('00000000-0000-0000-0000-00000000000b', 'x')$$,
  '42501', null, 'read-only tenant cannot insert'
);
select is_empty($$update public.assignment_group_member set deleted_at = now() returning 1$$, 'read-only tenant cannot remove a member');

-- Audit: the admin's save is on record.
reset role;
select isnt_empty(
  $$select 1 from public.audit_log where table_name = 'assignment_group' and action = 'insert'
      and actor_user_id = '00000000-0000-0000-0000-0000000a0001' and new_data ->> 'name' = 'Pune mechanical'$$,
  'saving a group is audited'
);

select * from tests.cross_tenant('public.assignment_group', 'ticket_config', '{"name":"ct-row"}');
select * from tests.cross_tenant('public.assignment_group_member', 'ticket_config',
  '{"assignment_group_id":"00000000-0000-0000-0000-0000000122a1","user_id":"00000000-0000-0000-0000-0000000000a1","role":"member"}',
  '{"assignment_group_id":"00000000-0000-0000-0000-0000000122b1"}');

select * from finish();
rollback;
