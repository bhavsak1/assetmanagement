-- Story 12.11: email the vendor from a ticket (docs/data-model-goal12.md §8).
-- Uses the seed: tenant A (...0a, active, Asia/Kolkata) and B (...0b, made active here), one user per starter group
-- (...<a|b>000<n>: 1 admin, 2 plant manager, 3 planner, 4 technician, 5 auditor, 6 reporter).
-- No public table is added, so there is no tests.cross_tenant line. Two sends at the same moment, in two sessions, are
-- in services/api/test/vendor-email.test.ts.
begin;
select no_plan();

-- ---------------------------------------------------------------- Fixtures, as postgres.
delete from public.ticket_rule;
delete from public.ticket_setting;
update private.outbox_event set published_at = now() where published_at is null;
update private.ticket_email set status = 'skipped', claimed_at = now();
delete from private.vendor_email;
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000b';

create function pg_temp.a() returns uuid language sql immutable as $$ select '00000000-0000-0000-0000-00000000000a'::uuid $$;
create function pg_temp.b() returns uuid language sql immutable as $$ select '00000000-0000-0000-0000-00000000000b'::uuid $$;
create function pg_temp.x(p text) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-00001211' || p)::uuid $$;
grant execute on all functions in schema pg_temp to public;

insert into public.location (id, tenant_id, name, parent_id) values
  (pg_temp.x('00e0'), pg_temp.a(), 'T1211 Pune', null), (pg_temp.x('00e1'), pg_temp.a(), 'T1211 Plant 1', pg_temp.x('00e0')),
  (pg_temp.x('00e2'), pg_temp.a(), 'T1211 Mumbai', null);
insert into public.asset_category (id, tenant_id, name) values
  (pg_temp.x('00c1'), pg_temp.a(), 'T1211 Pumps'), (pg_temp.x('00cb'), pg_temp.b(), 'T1211 Pumps');
insert into public.asset (id, tenant_id, tag, name, category_id, location_id, serial_number, model, purchase_value, purchase_currency) values
  (pg_temp.x('00a1'), pg_temp.a(), 'T1211-1', 'Compressor 02', pg_temp.x('00c1'), pg_temp.x('00e1'), 'VX-88121', 'RX-30', 7770001, 'INR'),
  (pg_temp.x('00a2'), pg_temp.a(), 'T1211-2', 'Bare pump', pg_temp.x('00c1'), null, null, null, null, null),
  (pg_temp.x('00ab'), pg_temp.b(), 'T1211-B', 'B pump', pg_temp.x('00cb'), null, null, null, null, null);
insert into public.scope_profile (id, tenant_id, name) values (pg_temp.x('00f2'), pg_temp.a(), 'T1211 Mumbai');
insert into public.scope_profile_rule (tenant_id, scope_profile_id, dimension, location_id) values
  (pg_temp.a(), pg_temp.x('00f2'), 'location', pg_temp.x('00e2'));

insert into public.vendor (id, tenant_id, name) values
  (pg_temp.x('0001'), pg_temp.a(), 'T1211 Warranty Co'), (pg_temp.x('0002'), pg_temp.a(), 'T1211 Amc Co'),
  (pg_temp.x('0003'), pg_temp.a(), 'T1211 Other Co'),    (pg_temp.x('0004'), pg_temp.a(), 'T1211 Past Co'),
  (pg_temp.x('0005'), pg_temp.a(), 'T1211 Future Co'),   (pg_temp.x('0006'), pg_temp.a(), 'T1211 Unrelated Co'),
  (pg_temp.x('000b'), pg_temp.b(), 'T1211 B Co');
insert into public.vendor_contact (id, tenant_id, vendor_id, name, email, is_primary) values
  (pg_temp.x('1001'), pg_temp.a(), pg_temp.x('0001'), 'Asha desk', 'asha@warranty.example', false),
  (pg_temp.x('1002'), pg_temp.a(), pg_temp.x('0001'), 'Zed primary', 'zed@warranty.example', true),
  (pg_temp.x('1003'), pg_temp.a(), pg_temp.x('0001'), 'No email', null, false),
  (pg_temp.x('1004'), pg_temp.a(), pg_temp.x('0001'), 'Two in one', 'a,b@warranty.example', false),
  (pg_temp.x('1005'), pg_temp.a(), pg_temp.x('0001'), 'Name form', 'X<x@warranty.example>', false),
  (pg_temp.x('2001'), pg_temp.a(), pg_temp.x('0002'), 'Amc desk', 'desk@amc.example', true),
  (pg_temp.x('3001'), pg_temp.a(), pg_temp.x('0003'), 'Phone only', null, true),
  (pg_temp.x('4001'), pg_temp.a(), pg_temp.x('0004'), 'Past', 'past@past.example', true),
  (pg_temp.x('5001'), pg_temp.a(), pg_temp.x('0005'), 'Future', 'future@future.example', true),
  (pg_temp.x('6001'), pg_temp.a(), pg_temp.x('0006'), 'Unrelated', 'no@unrelated.example', true),
  (pg_temp.x('b001'), pg_temp.b(), pg_temp.x('000b'), 'B desk', 'desk@b.example', true);

-- Days from the company's own today. The warranty ends today (still cover), the other cover starts today.
create function pg_temp.day(n int) returns date language sql as $$ select (now() at time zone 'Asia/Kolkata')::date + n $$;
insert into public.coverage (id, tenant_id, coverage_type, vendor_id, reference, start_date, end_date, contract_value, contract_currency) values
  (pg_temp.x('c001'), pg_temp.a(), 'extended_warranty', pg_temp.x('0001'), 'W-1', pg_temp.day(-400), pg_temp.day(0), 8880001, 'INR'),
  (pg_temp.x('c002'), pg_temp.a(), 'amc', pg_temp.x('0002'), 'AMC-2026-014', pg_temp.day(-100), pg_temp.day(300), 8880002, 'INR'),
  (pg_temp.x('c003'), pg_temp.a(), 'other', pg_temp.x('0003'), null, pg_temp.day(0), pg_temp.day(900), 8880003, 'INR'),
  (pg_temp.x('c004'), pg_temp.a(), 'warranty', pg_temp.x('0004'), null, pg_temp.day(-400), pg_temp.day(-1), null, null),
  (pg_temp.x('c005'), pg_temp.a(), 'warranty', pg_temp.x('0005'), null, pg_temp.day(1), pg_temp.day(400), null, null),
  -- The AMC vendor also has other cover that ends later: it is listed once, with its AMC.
  (pg_temp.x('c006'), pg_temp.a(), 'other', pg_temp.x('0002'), 'LATER', pg_temp.day(-10), pg_temp.day(999), null, null),
  (pg_temp.x('c00b'), pg_temp.b(), 'amc', pg_temp.x('000b'), null, pg_temp.day(-10), pg_temp.day(99), null, null);
insert into public.coverage_asset (tenant_id, coverage_id, asset_id)
select pg_temp.a(), pg_temp.x('c00' || n), pg_temp.x('00a1') from generate_series(1, 6) n
union all select pg_temp.b(), pg_temp.x('c00b'), pg_temp.x('00ab');

create temp table person (code text, user_id uuid, starter text, scope uuid);
insert into person values
  ('lead',     pg_temp.x('9001'), 'technician', null), ('backup', pg_temp.x('9002'), 'technician', null),
  ('engineer', pg_temp.x('9003'), 'technician', null), ('member', pg_temp.x('9004'), 'technician', null),
  ('mumbai',   pg_temp.x('9005'), 'planner', pg_temp.x('00f2')),
  ('blind',    pg_temp.x('9006'), null, null),         -- works on tickets, sees no vendors
  ('admin',    '00000000-0000-0000-0000-0000000a0001', null, null), ('plant',      '00000000-0000-0000-0000-0000000a0002', null, null),
  ('planner',  '00000000-0000-0000-0000-0000000a0003', null, null), ('technician', '00000000-0000-0000-0000-0000000a0004', null, null),
  ('auditor',  '00000000-0000-0000-0000-0000000a0005', null, null), ('reporter',   '00000000-0000-0000-0000-0000000a0006', null, null),
  ('b_admin',  '00000000-0000-0000-0000-0000000b0001', null, null);
grant select on person to public;
insert into auth.users (instance_id, id, aud, role, email)
select '00000000-0000-0000-0000-000000000000', user_id, 'authenticated', 'authenticated', 't1211.' || code || '@example.com' from person where user_id::text like '%12119%';
insert into public.user_profile (id, display_name, email)
select user_id, 'T1211 ' || code, 't1211.' || code || '@example.com' from person where user_id::text like '%12119%';
insert into public.tenant_membership (tenant_id, user_id) select pg_temp.a(), user_id from person where user_id::text like '%12119%';
insert into public.user_group_assignment (tenant_id, user_id, security_group_id, scope_profile_id)
select g.tenant_id, p.user_id, g.id, p.scope from person p
join public.security_group g on g.template_code = 'starter.' || p.starter and g.tenant_id = pg_temp.a();
select tests.grant(pg_temp.a(), pg_temp.x('9006'), 'ticket', '{view,create,work}');
select tests.grant(pg_temp.a(), pg_temp.x('9006'), 'asset_core', '{view}');

insert into public.assignment_group (id, tenant_id, name) values (pg_temp.x('0901'), pg_temp.a(), 'T1211 Mechanical');
insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role)
select pg_temp.a(), pg_temp.x('0901'), pg_temp.x(u), r from (values ('9001', 'lead'), ('9002', 'backup'), ('9003', 'member'), ('9004', 'member'), ('9006', 'member')) m (u, r);
insert into public.ticket_setting (tenant_id, default_group_id) values (pg_temp.a(), pg_temp.x('0901'));

create function pg_temp.act(p text) returns void language sql as $$
  select tests.act_as((select user_id from person where code = p), case when p like 'b\_%' then pg_temp.b() else pg_temp.a() end) $$;
create function pg_temp.back() returns void language sql as $$
  select set_config('role', 'postgres', true), set_config('request.jwt.claims', '', true) $$;
create function pg_temp.t(p_title text) returns uuid language sql security definer as $$ select id from public.ticket where title = p_title $$;
-- A breakdown by the reporter, given to p_who by the lead.
create function pg_temp.ticket(p_title text, p_who text default 'engineer', p_asset text default '00a1') returns uuid language plpgsql as $$
declare v uuid;
begin
  perform pg_temp.act('reporter');
  v := public.raise_ticket(pg_temp.x(p_asset), 'breakdown', p_title, 'Oil on the floor');
  if p_who is not null then
    perform pg_temp.act('lead');
    perform public.assign_ticket(v, (select user_id from person where code = p_who));
  end if;
  perform pg_temp.back();
  return v;
end $$;
-- The draft as this person; an error gives its code.
create function pg_temp.draft(p text, p_title text, p_vendor text default null, p_contact text default null) returns jsonb language plpgsql as $$
declare d jsonb; v uuid := pg_temp.t(p_title);
begin
  perform pg_temp.act(p);
  begin
    d := private.vendor_email_draft(v, pg_temp.x(p_vendor), pg_temp.x(p_contact));
  exception when others then d := jsonb_build_object('error', sqlstate);
  end;
  perform pg_temp.back();
  return d;
end $$;
-- Draft and send in one go, as the screen does: the id, or why not.
create function pg_temp.send(p text, p_title text, p_vendor text default null, p_contact text default null, p_note text default null, p_seen text default null)
returns text language plpgsql as $$
declare d jsonb := pg_temp.draft(p, p_title, p_vendor, p_contact); r jsonb; v uuid := pg_temp.t(p_title);
begin
  perform pg_temp.act(p);
  begin
    r := private.send_vendor_email(v, coalesce(pg_temp.x(p_vendor), (d ->> 'vendor_id')::uuid), coalesce(pg_temp.x(p_contact), (d ->> 'contact_id')::uuid), coalesce(p_seen, d ->> 'seen'), p_note);
  exception when others then r := jsonb_build_object('blocked', sqlstate);
  end;
  perform pg_temp.back();
  return coalesce(r ->> 'blocked', 'queued');
end $$;
create function pg_temp.row_of(p_title text) returns private.vendor_email language sql as $$
  select * from private.vendor_email where ticket_id = pg_temp.t(p_title) order by created_at desc, id limit 1 $$;
-- The service's part: claim this ticket's email and finish it.
create function pg_temp.deliver(p_title text, p_error text default null, p_final boolean default false) returns text language plpgsql as $$
declare v uuid := (pg_temp.row_of(p_title)).id; r jsonb;
begin
  perform * from private.claim_vendor_email(v);
  r := private.finish_vendor_email(v, 'prov', p_error, p_final);
  return r ->> 'status';
end $$;
create function pg_temp.kinds(p_title text) returns text language sql as $$
  select coalesce(string_agg(kind, ' ' order by kind collate "C") filter (where kind like 'vendor%'), '') from public.ticket_event where ticket_id = pg_temp.t(p_title) $$;

-- ---------------------------------------------------------------- The draft: vendors in T7 order, contacts, facts.
select pg_temp.ticket('T1211 main');
create temp table d as select pg_temp.draft('engineer', 'T1211 main') as j;
select is((select string_agg(v ->> 'name' || ' ' || (v ->> 'coverage_type'), ', ') from d, jsonb_array_elements(j -> 'vendors') v),
  'T1211 Warranty Co extended_warranty, T1211 Amc Co amc, T1211 Other Co other',
  'active warranty, then AMC, then other; a cover that ends or starts today counts, expired and future cover do not, each vendor once');
select is((select string_agg(c ->> 'email', ' ') from d, jsonb_array_elements(j #> '{vendors,0,contacts}') c), 'zed@warranty.example asha@warranty.example',
  'contacts: primary first, and only plain addresses (none, two in one and "name <address>" are left out)');
select is((select j -> 'facts' from d),
  jsonb_build_object('to', 'zed@warranty.example', 'sender_name', 'T1211 engineer', 'sender_email', 't1211.engineer@example.com',
    'tenant_name', (select name from public.tenant where id = pg_temp.a()), 'date_format', (select date_format from public.tenant where id = pg_temp.a()),
    'ticket_no', (select ticket_no from public.ticket where title = 'T1211 main'), 'title', 'T1211 main', 'details', 'Oil on the floor',
    'asset_name', 'Compressor 02', 'asset_tag', 'T1211-1', 'serial', 'VX-88121', 'model', 'RX-30', 'location', 'T1211 Plant 1, T1211 Pune',
    'coverage_type', 'extended_warranty', 'reference', 'W-1', 'end_date', pg_temp.day(0)),
  'exactly these facts are in the email, nothing else');
select is(pg_temp.draft('engineer', 'T1211 main', '0002') #>> '{facts,reference}', 'AMC-2026-014', 'switching the vendor takes its contract');
select is(pg_temp.draft('engineer', 'T1211 main', '0002') #>> '{facts,to}', 'desk@amc.example', 'and its contact');
select is(pg_temp.draft('engineer', 'T1211 main', '0001', '1001') #>> '{facts,to}', 'asha@warranty.example', 'another contact of the vendor');
select is(pg_temp.draft('engineer', 'T1211 main', '0003') ->> 'blocked', 'no_contact', 'a vendor with no contact with an email');

-- No money: not in the draft of somebody who may see all of it, not in the functions.
select doesnt_match(pg_temp.draft('admin', 'T1211 main')::text, '888000|777000|INR|value|cost|rate"', 'no contract value, purchase value or currency, for an admin either');
select is_empty($$select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'private' and p.proname ~ 'vendor_email|vendor_cover|email_vendor|plain_email'
    and p.prosrc ~* 'contract_value|contract_currency|coverage_values|service_values|cost|purchase_|[a-z]\.\*.*coverage'$$,
  'the functions on this path do not read a value, a rate or a cost');

-- ---------------------------------------------------------------- The relay: only ids, and only ids that fit.
select is(pg_temp.draft('engineer', 'T1211 main', '0006') ->> 'error', '23514', 'a vendor that does not cover the asset');
select is(pg_temp.draft('engineer', 'T1211 main', '0004') ->> 'error', '23514', 'a vendor whose cover ended');
select is(pg_temp.draft('engineer', 'T1211 main', '0005') ->> 'error', '23514', 'a vendor whose cover has not started');
select is(pg_temp.draft('engineer', 'T1211 main', '000b') ->> 'error', '23514', 'a vendor of another company');
select is(pg_temp.draft('engineer', 'T1211 main', '0001', '2001') ->> 'error', '23514', 'a contact of another vendor');
select is(pg_temp.draft('engineer', 'T1211 main', '0001', 'b001') ->> 'error', '23514', 'a contact of another company');
select is(pg_temp.draft('engineer', 'T1211 main', '0001', '1003') ->> 'error', '23514', 'a contact without an email');
select is(pg_temp.send('engineer', 'T1211 main', '0001', '2001', p_seen => 'x'), '23514', 'send refuses them too');
select is(pg_temp.send('engineer', 'T1211 main', p_seen => 'x'), 'changed', 'and anything but what the preview showed');
select is(pg_temp.send('engineer', 'T1211 main', p_note => repeat('x', 1001)), '22001', 'a note over 1000 characters');
select is_empty('select 1 from private.vendor_email', 'nothing was queued by all that');
update public.vendor_contact set deleted_at = now() where id = pg_temp.x('1002');
select is(pg_temp.draft('engineer', 'T1211 main', '0001', '1002') ->> 'error', '23514', 'a removed contact');
select is(pg_temp.draft('engineer', 'T1211 main') #>> '{facts,to}', 'asha@warranty.example', 'the next one is offered instead');

-- ---------------------------------------------------------------- Who may send, and who gets the button.
create function pg_temp.button(p text, p_title text) returns boolean language plpgsql as $$
declare r boolean; v uuid := pg_temp.t(p_title);
begin
  perform pg_temp.act(p);
  r := coalesce((select 'email_vendor' = any (x.actions) from public.ticket_detail(v) x), false);
  perform pg_temp.back();
  return r;
end $$;
select pg_temp.ticket('T1211 blind', 'blind');
select results_eq(
  $$select p.code, coalesce(pg_temp.draft(p.code, 'T1211 main') ->> 'error', 'may'), pg_temp.button(p.code, 'T1211 main') from person p order by 1$$,
  $$values ('admin', 'may', true), ('auditor', '42501', false), ('b_admin', 'P0002', false), ('backup', 'may', true), ('blind', '42501', false),
           ('engineer', 'may', true), ('lead', 'may', true), ('member', '42501', false), ('mumbai', 'P0002', false), ('planner', 'may', true),
           ('plant', 'may', true), ('reporter', '42501', false), ('technician', '42501', false)$$,
  'the person who has it, the lead, the backup and ticket managers may; the button says the same');
select is(pg_temp.draft('blind', 'T1211 blind') ->> 'error', '42501', 'the assignee who may not see vendors and cover: no');
select is(pg_temp.button('blind', 'T1211 blind'), false, 'and no button');
select is(pg_temp.send('blind', 'T1211 blind'), '42501', 'send refuses as well');
select tests.grant(pg_temp.a(), pg_temp.x('9006'), 'vendor_core', '{view}');
select is(pg_temp.draft('blind', 'T1211 blind') ->> 'error', '42501', 'seeing vendors alone is not enough');
select tests.grant(pg_temp.a(), pg_temp.x('9006'), 'coverage_contract', '{view}');
select is(pg_temp.draft('blind', 'T1211 blind') ? 'facts', true, 'both are');
select is(pg_temp.draft('blind', 'T1211 blind') #> '{facts,location}', null, 'a sender who may not see locations sends none');

select pg_temp.ticket('T1211 bare', 'engineer', '00a2');
select is(pg_temp.button('engineer', 'T1211 bare'), false, 'no cover: no button');
select is(pg_temp.draft('engineer', 'T1211 bare') ->> 'blocked', 'no_cover', 'and a clear reason on the screen');
update public.user_profile set email = id || '@integration.invalid' where id = pg_temp.x('9003');
select is(pg_temp.draft('engineer', 'T1211 main') ->> 'blocked', 'no_sender_email', 'a sender without a usable email address');
update public.user_profile set email = 't1211.engineer@example.com' where id = pg_temp.x('9003');

-- Status: every open one, no closed one.
select pg_temp.act('engineer');
select public.start_ticket(pg_temp.t('T1211 main'));
select pg_temp.back();
select is(pg_temp.draft('engineer', 'T1211 main') ->> 'blocked', null, 'a ticket in progress can send');
select pg_temp.act('engineer');
select public.hold_ticket(pg_temp.t('T1211 main'), 'Waiting');
select pg_temp.back();
select is(pg_temp.draft('engineer', 'T1211 main') ->> 'blocked', null, 'a ticket on hold can send');
select pg_temp.ticket('T1211 new', null);
select is(pg_temp.draft('lead', 'T1211 new') ->> 'blocked', null, 'the lead on a new ticket too');
select pg_temp.ticket('T1211 closed');
select pg_temp.act('lead');
select public.cancel_ticket(pg_temp.t('T1211 closed'), 'Not needed');
select pg_temp.back();
select is(pg_temp.draft('lead', 'T1211 closed') ->> 'error', '22023', 'a closed ticket cannot');
select is(pg_temp.button('lead', 'T1211 closed'), false, 'and has no button');
update public.tenant set status = 'read_only' where id = pg_temp.a();
select is(pg_temp.draft('admin', 'T1211 main') ->> 'error', '42501', 'a read-only company sends nothing');
select is(pg_temp.button('admin', 'T1211 main'), false, 'and has no button');
update public.tenant set status = 'active' where id = pg_temp.a();

-- ---------------------------------------------------------------- Send: the queue, the timeline, no clock.
create temp table before as select status, respond_by, fix_by, held_at, updated_at from public.ticket where title = 'T1211 main';
select is(pg_temp.send('engineer', 'T1211 main', p_note => E'  Bring a seal kit\nGate 2 '), 'queued', 'sent from the screen');
select is((pg_temp.row_of('T1211 main')).facts ->> 'note', E'Bring a seal kit\nGate 2', 'with the note');
select is(pg_temp.kinds('T1211 main'), '', 'the timeline says nothing while it waits');
select is(pg_temp.send('lead', 'T1211 main'), 'waiting', 'a second one while it waits is refused');
select throws_ok($$insert into private.vendor_email (tenant_id, ticket_id, vendor_id, vendor_contact_id, user_id, facts)
  select tenant_id, ticket_id, vendor_id, vendor_contact_id, user_id, facts from private.vendor_email$$, '23505', null, 'by the table itself as well');
select is_empty('select * from private.claim_vendor_email()', 'the job leaves a new one to the service for two minutes');
select is(pg_temp.deliver('T1211 main'), 'sent', 'the service sends it');
select is((select to_jsonb(r) - '{id,tenant_id,ticket_id,user_id,created_at,claimed_at,sent_at,next_try_at}'::text[] from pg_temp.row_of('T1211 main') r),
  jsonb_build_object('status', 'sent', 'facts', null, 'attempts', 0, 'provider_id', 'prov', 'last_error', null, 'vendor_id', pg_temp.x('0001'), 'vendor_contact_id', pg_temp.x('1001')),
  'no text and no address is kept');
select is(pg_temp.kinds('T1211 main'), 'vendor_emailed', 'one line on the timeline');
select results_eq($$select status, respond_by, fix_by, held_at, updated_at from public.ticket where title = 'T1211 main'$$, 'select * from before',
  'no status and no clock changed');
select is(pg_temp.deliver('T1211 main'), null, 'finishing it again does nothing');
select is((select count(*)::int from private.outbox_event where event_type = 'ticket.vendor_emailed' and aggregate_id = pg_temp.t('T1211 main')), 1, 'one event');
select unalike((select string_agg(payload::text, '') from private.outbox_event where event_type = 'ticket.vendor_emailed'), '%warranty.example%', 'without the address');

create function pg_temp.line(p text) returns text language plpgsql as $$
declare r text; v uuid := pg_temp.t('T1211 main');
begin
  perform pg_temp.act(p);
  select concat_ws(' | ', l.actor_name, coalesce(l.to_name, '-'), l.note, l.data - 'vendor_id') into r from public.ticket_timeline(v) l where l.kind = 'vendor_emailed';
  perform pg_temp.back();
  return r;
end $$;
select is(pg_temp.line('planner'), 'T1211 engineer | T1211 Warranty Co | {}', 'who may see vendors reads who sent it and to which vendor');
select is(pg_temp.line('reporter'), 'T1211 engineer | - | {}', 'the reporter reads that it was sent, not to whom');
select is(pg_temp.line('b_admin'), null, 'another company reads nothing');

-- ---------------------------------------------------------------- Limits.
select is(pg_temp.send('lead', 'T1211 main', '0002'), 'ticket_limit', 'one per ticket per hour, whoever sends and to whom');
select is((pg_temp.draft('lead', 'T1211 main') ->> 'next_at')::timestamptz, (pg_temp.row_of('T1211 main')).sent_at + interval '1 hour', 'and when the next one can go');
update private.vendor_email set sent_at = now() - interval '61 minutes', created_at = now() - interval '61 minutes';
select is(pg_temp.send('lead', 'T1211 main', '0002'), 'queued', 'after an hour it can');
select is(pg_temp.deliver('T1211 main', 'resend 422', true), 'failed', 'an address the provider refuses fails at once');
select is(pg_temp.draft('lead', 'T1211 main') ->> 'blocked', null, 'a failed one does not use up the hour');

-- Company and platform. Rows for the count only, on tickets of their own.
create function pg_temp.fill(n int, p_tenant uuid, p_ticket uuid, p_vendor uuid, p_contact uuid, p_status text default 'sent') returns void language sql as $$
  insert into private.vendor_email (tenant_id, ticket_id, vendor_id, vendor_contact_id, user_id, status, sent_at)
  select p_tenant, p_ticket, p_vendor, p_contact, pg_temp.x('9003'), p_status, case when p_status = 'sent' then now() end from generate_series(1, n) $$;
delete from private.vendor_email;
select pg_temp.fill(5, pg_temp.a(), pg_temp.t('T1211 bare'), pg_temp.x('0002'), pg_temp.x('2001'));
select pg_temp.fill(4, pg_temp.a(), pg_temp.t('T1211 bare'), pg_temp.x('0002'), pg_temp.x('2001'), 'failed');
select is(pg_temp.draft('engineer', 'T1211 main') ->> 'blocked', null, 'the tenth email of a company today can go');
select pg_temp.fill(1, pg_temp.a(), pg_temp.t('T1211 bare'), pg_temp.x('0002'), pg_temp.x('2001'));
select is(pg_temp.send('engineer', 'T1211 main'), 'tenant_limit', 'the next cannot; failed tries count for the day');
select is((pg_temp.draft('engineer', 'T1211 main') ->> 'next_at')::timestamptz, date_trunc('day', now(), 'UTC') + interval '1 day', 'until the next UTC day');
select pg_temp.act('b_admin');
select public.raise_ticket(pg_temp.x('00ab'), 'breakdown', 'T1211 in B');
select pg_temp.back();
select is(pg_temp.draft('b_admin', 'T1211 in B') ->> 'blocked', null, 'another company still can');
select pg_temp.fill(10, pg_temp.a(), pg_temp.t('T1211 bare'), pg_temp.x('0002'), pg_temp.x('2001'));
select is(pg_temp.draft('b_admin', 'T1211 in B') ->> 'blocked', 'all_limit', 'until all companies together used the share');
create or replace function private.vendor_email_limits(out ticket_gap interval, out tenant_day integer, out all_day integer)
language sql immutable set search_path = '' as $$ select interval '1 hour', 50, 500 $$;
select is(pg_temp.draft('engineer', 'T1211 main') ->> 'blocked', null, 'with a bigger plan, 20 a day is fine');
select pg_temp.fill(30, pg_temp.a(), pg_temp.t('T1211 bare'), pg_temp.x('0002'), pg_temp.x('2001'));
select is(pg_temp.draft('engineer', 'T1211 main') ->> 'blocked', 'tenant_limit', 'and 50 per company is the limit (L5)');
update private.vendor_email set sent_at = now() - interval '25 hours', created_at = now() - interval '25 hours';
select is(pg_temp.draft('engineer', 'T1211 main') ->> 'blocked', null, 'yesterday does not count');

-- The ticket alerts share their 60 with them.
update private.ticket_email set sent_at = null, status = 'skipped' where sent_at is not null;
insert into private.ticket_email (tenant_id, user_id, claimed_at, status, sent_at) select pg_temp.a(), pg_temp.x('9003'), now(), 'sent', now() from generate_series(1, 3);
select pg_temp.fill(2, pg_temp.a(), pg_temp.t('T1211 bare'), pg_temp.x('0002'), pg_temp.x('2001'));
select private.fan_out_events();
select ok(exists (select 1 from private.ticket_email where status = 'pending'), 'an alert email waits');
select is_empty('select * from private.claim_ticket_email(5)', '3 alerts and 2 vendor emails are 5 of 5');
select isnt_empty('select * from private.claim_ticket_email(6)', 'and 5 of 6');

-- ---------------------------------------------------------------- Retry, giving up, and who hears of it.
delete from private.vendor_email;
update private.outbox_event set published_at = now() where published_at is null;
select is(pg_temp.send('engineer', 'T1211 main'), 'queued', 'a new one');
create temp table kept as select (pg_temp.row_of('T1211 main')).facts as f;
select is(pg_temp.deliver('T1211 main', 'provider down'), 'waiting', 'a failed try waits');
select is((select string_agg(x, ' ') from (select (r.next_try_at - now())::text x from pg_temp.row_of('T1211 main') r) q), '00:15:00', 'for 15 minutes');
select is((pg_temp.row_of('T1211 main')).facts, (select f from kept), 'with the same words');
select is_empty($$select * from private.claim_vendor_email((pg_temp.row_of('T1211 main')).id)$$, 'the tap cannot claim it a second time');
select is(pg_temp.kinds('T1211 main'), 'vendor_email_failed vendor_emailed', 'the timeline still has only the two from before');
update public.ticket set title = 'T1211 main renamed' where title = 'T1211 main';
update private.vendor_email set next_try_at = now();
select is((select facts from private.claim_vendor_email()), (select f from kept), 'the job claims it; a new title does not change the text');
select is_empty('select * from private.claim_vendor_email()', 'and nobody else can');
update private.vendor_email set claimed_at = now() - interval '11 minutes';
select isnt_empty('select * from private.claim_vendor_email()', 'unless the run stopped: after 10 minutes, under the same id');
update public.ticket set title = 'T1211 main' where title = 'T1211 main renamed';
select is(private.finish_vendor_email((pg_temp.row_of('T1211 main')).id, null, 'down') ->> 'status', 'waiting', 'second try');
update private.vendor_email set next_try_at = now();
select isnt_empty('select * from private.claim_vendor_email()', 'third');
select is(private.finish_vendor_email((pg_temp.row_of('T1211 main')).id, null, 'down') ->> 'status', 'waiting', 'waits');
update private.vendor_email set next_try_at = now();
select isnt_empty('select * from private.claim_vendor_email()', 'fourth');
select is(private.finish_vendor_email((pg_temp.row_of('T1211 main')).id, null, 'down') ->> 'status', 'failed', 'given up after four tries');
select is((pg_temp.row_of('T1211 main')).facts, null, 'the text goes');
select is(pg_temp.kinds('T1211 main'), 'vendor_email_failed vendor_email_failed vendor_emailed', 'and the timeline says so');
select private.fan_out_events();
select results_eq($$select p.code, n.ticket_email_id is not null from public.notification n join person p on p.user_id = n.user_id
                    where n.event_type = 'ticket.vendor_email_failed' and n.payload ->> 'title' = 'T1211 main' order by 1$$,
  $$values ('engineer', true), ('lead', true)$$, 'of the two that failed, each sender is told of their own, in the app and by email, and nobody else');

-- What changed meanwhile stops a waiting email.
create function pg_temp.stops(p_change text) returns text language plpgsql as $$
declare v_title text := 'T1211 stop ' || md5(p_change); r text;
begin
  perform pg_temp.ticket(v_title);
  if pg_temp.send('engineer', v_title) <> 'queued' then return 'not queued'; end if;
  begin
    execute replace(p_change, '$T', quote_literal(pg_temp.t(v_title)));
    update private.vendor_email set next_try_at = now() where ticket_id = pg_temp.t(v_title);
    if exists (select 1 from private.claim_vendor_email()) then r := 'sent'; 
    else select data ->> 'reason' into r from public.ticket_event where ticket_id = pg_temp.t(v_title) and kind = 'vendor_email_failed'; end if;
    raise exception 'undo' using errcode = 'ZZ001';
  exception when sqlstate 'ZZ001' then null;
  end;
  delete from private.vendor_email where ticket_id = pg_temp.t(v_title);
  return r;
end $$;
select is(pg_temp.stops('select 1'), 'sent', 'nothing changed: it goes');
select is(pg_temp.stops($$update public.ticket set status = 'cancelled' where id = $T$$), 'closed', 'the ticket was closed');
select is(pg_temp.stops($$update public.vendor_contact set deleted_at = now() where id = pg_temp.x('1001')$$), 'changed', 'the contact was removed');
select is(pg_temp.stops($$update public.vendor_contact set email = 'new@warranty.example' where id = pg_temp.x('1001')$$), 'changed', 'the address was changed');
select is(pg_temp.stops($$update public.coverage set deleted_at = now() where id = pg_temp.x('c001')$$), 'changed', 'the contract was removed');
select is(pg_temp.stops($$update public.tenant_membership set deleted_at = now() where user_id = pg_temp.x('9003')$$), 'changed', 'the sender left');
select is(pg_temp.stops($$update private.vendor_email set created_at = now() - interval '24 hours' where ticket_id = $T$$), 'failed', 'a day passed');

-- ---------------------------------------------------------------- Grants.
select is_empty($$select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'private' and p.proname in ('vendor_email_limits', 'plain_email', 'vendor_cover', 'may_email_vendor', 'give_up_vendor_email', 'claim_vendor_email', 'finish_vendor_email')
    and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute'))$$, 'users run none of the inner functions');
select is_empty($$select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'private' and p.proname in ('vendor_email_draft', 'send_vendor_email') and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('assetly_jobs', p.oid, 'execute'))$$,
  'the draft and the send are for signed-in people only');
select ok(not has_table_privilege('authenticated', 'private.vendor_email', 'select,insert,update,delete')
      and not has_table_privilege('assetly_jobs', 'private.vendor_email', 'select,insert,update,delete')
      and not has_table_privilege('anon', 'private.vendor_email', 'select,insert,update,delete'), 'nobody reads or writes the queue directly');
select ok((select relrowsecurity from pg_class where oid = 'private.vendor_email'::regclass), 'and it has RLS on');

select * from finish();
rollback;
