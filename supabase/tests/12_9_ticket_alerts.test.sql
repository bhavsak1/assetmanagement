-- Story 12.9: who is told about a ticket, in the app and by email (docs/data-model-goal12.md §7).
-- Uses the seed: tenant A (...0a, active, Asia/Kolkata) and B (...0b, made active here), one user per starter group
-- (...<a|b>000<n>: 1 admin, 2 plant manager, 3 planner, 4 technician, 5 auditor, 6 reporter).
-- Two sessions at once, and an alert that arrives during a send, are in services/api/test/email.test.ts.
begin;
select plan(67);

-- ---------------------------------------------------------------- Fixtures, as postgres.
-- Left over in a local database, these would change who is told and what is claimed.
delete from public.ticket_rule;
delete from public.ticket_setting;
update private.outbox_event set published_at = now() where published_at is null;
update private.ticket_email set status = 'skipped', claimed_at = now();
update private.notification_email set status = 'skipped';
update public.notification set emailed_on = '2000-01-01' where emailed_on is null;
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000b';

insert into public.location (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000129e1', '00000000-0000-0000-0000-00000000000a', 'T129 Pune'),
  ('00000000-0000-0000-0000-0000000129e2', '00000000-0000-0000-0000-00000000000a', 'T129 Mumbai');
insert into public.asset_category (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000129c1', '00000000-0000-0000-0000-00000000000a', 'T129 Pumps'),
  ('00000000-0000-0000-0000-0000000129cb', '00000000-0000-0000-0000-00000000000b', 'T129 Pumps');
insert into public.asset (id, tenant_id, tag, name, category_id, location_id) values
  ('00000000-0000-0000-0000-0000000129a1', '00000000-0000-0000-0000-00000000000a', 'T129-1', 'Pune pump', '00000000-0000-0000-0000-0000000129c1', '00000000-0000-0000-0000-0000000129e1'),
  ('00000000-0000-0000-0000-0000000129ab', '00000000-0000-0000-0000-00000000000b', 'T129-B', 'B pump', '00000000-0000-0000-0000-0000000129cb', null);
insert into public.scope_profile (id, tenant_id, name) values
  ('00000000-0000-0000-0000-0000000129f2', '00000000-0000-0000-0000-00000000000a', 'T129 Mumbai');
insert into public.scope_profile_rule (tenant_id, scope_profile_id, dimension, location_id) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000129f2', 'location', '00000000-0000-0000-0000-0000000129e2');

create temp table person (code text, user_id uuid, starter text, scope uuid);
insert into person values
  ('lead',      '00000000-0000-0000-0000-000000012901', 'technician', null),
  ('backup',    '00000000-0000-0000-0000-000000012902', 'technician', null),
  ('engineer',  '00000000-0000-0000-0000-000000012903', 'technician', null),
  ('mumbai',    '00000000-0000-0000-0000-000000012904', 'planner',    '00000000-0000-0000-0000-0000000129f2'),
  ('elead',     '00000000-0000-0000-0000-000000012905', 'technician', null),
  ('admin',     '00000000-0000-0000-0000-0000000a0001', null, null),
  ('plant',     '00000000-0000-0000-0000-0000000a0002', null, null),
  ('planner',   '00000000-0000-0000-0000-0000000a0003', null, null),
  ('reporter',  '00000000-0000-0000-0000-0000000a0006', null, null),
  ('b_admin',   '00000000-0000-0000-0000-0000000b0001', null, null);
insert into auth.users (instance_id, id, aud, role, email)
select '00000000-0000-0000-0000-000000000000', user_id, 'authenticated', 'authenticated', 't129.' || code || '@example.com' from person where starter is not null;
insert into public.user_profile (id, display_name, email)
select user_id, 'T129 ' || code, 't129.' || code || '@example.com' from person where starter is not null;
-- The lead works in both companies.
insert into public.tenant_membership (tenant_id, user_id)
select '00000000-0000-0000-0000-00000000000a'::uuid, user_id from person where starter is not null
union all select '00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-000000012901';
insert into public.user_group_assignment (tenant_id, user_id, security_group_id, scope_profile_id)
select g.tenant_id, p.user_id, g.id, p.scope
from person p join public.security_group g on g.template_code = 'starter.' || p.starter
where g.tenant_id = '00000000-0000-0000-0000-00000000000a' or (g.tenant_id = '00000000-0000-0000-0000-00000000000b' and p.code = 'lead');

insert into public.assignment_group (id, tenant_id, name) values
  ('00000000-0000-0000-0000-000000012911', '00000000-0000-0000-0000-00000000000a', 'T129 Mechanical'),
  ('00000000-0000-0000-0000-000000012912', '00000000-0000-0000-0000-00000000000a', 'T129 Electrical'),
  ('00000000-0000-0000-0000-000000012913', '00000000-0000-0000-0000-00000000000a', 'T129 No lead'),
  ('00000000-0000-0000-0000-00000001291b', '00000000-0000-0000-0000-00000000000b', 'T129 B group');
insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000012911', '00000000-0000-0000-0000-000000012901', 'lead'),
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000012911', '00000000-0000-0000-0000-000000012902', 'backup'),
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000012911', '00000000-0000-0000-0000-000000012903', 'member'),
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000012912', '00000000-0000-0000-0000-000000012905', 'lead'),
  ('00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000001291b', '00000000-0000-0000-0000-000000012901', 'lead');
insert into public.ticket_setting (tenant_id, default_group_id) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000012911'),
  ('00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000001291b');

create function pg_temp.u(p text) returns uuid language sql security definer as $$ select user_id from person where code = p $$;
create function pg_temp.act(p text, p_tenant text default 'a') returns void language sql as $$
  select tests.act_as(pg_temp.u(p), ('00000000-0000-0000-0000-00000000000' || p_tenant)::uuid) $$;
create function pg_temp.back() returns void language sql as $$
  select set_config('role', 'postgres', true), set_config('request.jwt.claims', '', true) $$;
-- Raises a breakdown as this person; returns the ticket.
create function pg_temp.raise_as(p text, p_title text, p_tenant text default 'a') returns uuid language plpgsql as $$
declare v uuid;
begin
  perform pg_temp.act(p, p_tenant);
  v := public.raise_ticket(('00000000-0000-0000-0000-0000000129a' || case p_tenant when 'a' then '1' else 'b' end)::uuid, 'breakdown', p_title);
  perform pg_temp.back();
  return v;
end $$;
create function pg_temp.t(p_title text) returns uuid language sql security definer as $$ select id from public.ticket where title = p_title $$;
-- Runs the fan-out and says who was told what since the last call: "assigned engineer*", * meaning by email too.
create temp table seen (id uuid primary key);
insert into seen select id from public.notification;
create function pg_temp.told() returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.back();
  perform private.fan_out_events();
  select string_agg(x.kind || ' ' || x.who, '; ' order by x.kind) into v from (
    select substr(n.event_type, 8) as kind,
           string_agg(coalesce(p.code, n.user_id::text) || case when n.ticket_email_id is not null then '*' else '' end, ' ' order by p.code) as who
    from public.notification n left join person p on p.user_id = n.user_id
    where n.event_type like 'ticket.%' and not exists (select 1 from seen s where s.id = n.id)
    group by n.event_id, n.event_type) x;
  insert into seen select id from public.notification on conflict do nothing;
  return v;
end $$;
-- Act as someone, run one statement, and say who was told.
create function pg_temp.after(p text, p_sql text) returns text language plpgsql as $$
begin
  perform pg_temp.act(p);
  execute p_sql;
  return pg_temp.told();
end $$;

-- ---------------------------------------------------------------- 1. Each event and who hears of it.
select pg_temp.raise_as('reporter', 'T129 one');
select is(pg_temp.told(), 'opened lead*', 'a new ticket: the lead of its group');
select is(pg_temp.told(), null, 'the fan-out again: nobody twice');
select is(pg_temp.after('lead', $$select public.assign_ticket(pg_temp.t('T129 one'), pg_temp.u('engineer'))$$), 'assigned engineer*',
  'assigned: the engineer, not the lead who did it');
select is(pg_temp.after('engineer', $$select public.refuse_ticket(pg_temp.t('T129 one'), 'secret reason')$$), 'backup backup* lead*; refused lead*',
  'refused with a backup: the lead hears of both steps, the backup of theirs');
select results_eq($$select user_id, payload ->> 'to_you' from public.notification where event_type = 'ticket.backup' and payload ->> 'ticket_id' = pg_temp.t('T129 one')::text order by 1$$,
  $$values (pg_temp.u('lead'), 'false'), (pg_temp.u('backup'), 'true')$$, 'and the alert says to whom the ticket went');
select is(pg_temp.after('backup', $$select public.start_ticket(pg_temp.t('T129 one'))$$), null, 'started: nobody');
select is(pg_temp.after('backup', $$select public.hold_ticket(pg_temp.t('T129 one'), 'secret reason')$$), null, 'on hold: nobody');
select is(pg_temp.after('backup', $$select public.comment_ticket(pg_temp.t('T129 one'), 'secret comment')$$), null, 'a comment: nobody');
select is(pg_temp.after('backup', $$select public.resume_ticket(pg_temp.t('T129 one'))$$), null, 'resumed: nobody');
select is(pg_temp.after('backup', $$select public.finish_ticket(pg_temp.t('T129 one'), current_date, 'secret notes')$$), 'done reporter',
  'finished: the reporter, in the app only');
select is(pg_temp.after('plant', $$select public.undo_completion((select id from public.service_record where ticket_id = pg_temp.t('T129 one')))$$), 'undone backup*',
  'undone: the person who has the ticket again');

select pg_temp.raise_as('reporter', 'T129 two');
select is(pg_temp.told(), 'opened lead*', 'a second ticket');
select is(pg_temp.after('engineer', $$select public.take_ticket(pg_temp.t('T129 two'))$$), null, 'taken: nobody, the taker knows');
select is(pg_temp.after('engineer', $$select public.move_ticket(pg_temp.t('T129 two'), '00000000-0000-0000-0000-000000012912', 'secret reason')$$), 'moved elead*',
  'moved: the lead of the new group, not of the old one');
select is(pg_temp.after('elead', $$select public.edit_ticket(pg_temp.t('T129 two'), null, 'low')$$), null, 'edited: nobody');
select is(pg_temp.after('elead', $$select public.cancel_ticket(pg_temp.t('T129 two'), 'secret reason')$$), 'cancelled reporter', 'cancelled: the reporter, in the app only');
select is(pg_temp.after('plant', $$select public.reopen_ticket(pg_temp.t('T129 two'))$$), 'reopened elead*', 'reopened: the lead, as for a new one');
select is(pg_temp.after('elead', $$select public.cancel_ticket(pg_temp.t('T129 two'), 'x'); select public.reopen_ticket(pg_temp.t('T129 two'))$$), 'cancelled reporter',
  'the lead who reopens is not told, and nobody else is');
select pg_temp.raise_as('reporter', 'T129 mine');
select pg_temp.told();
select is(pg_temp.after('reporter', $$select public.cancel_ticket(pg_temp.t('T129 mine'), 'x')$$), null, 'cancelled by the reporter: nobody');
select is_empty($$select 1 from public.notification where event_type like 'ticket.%' and payload::text ~ 'secret'$$, 'no reason, comment or note in an alert');

-- One person in two roles, and the lead's own ticket.
select pg_temp.raise_as('lead', 'T129 lead raised');
select is(pg_temp.told(), null, 'the lead raises one: no alert about it, and no manager instead');
select pg_temp.back();
update public.assignment_group_member set role = 'member' where user_id = pg_temp.u('backup') and assignment_group_id = '00000000-0000-0000-0000-000000012911';
select is(pg_temp.after('plant', $$select public.assign_ticket(pg_temp.t('T129 lead raised'), pg_temp.u('lead'))$$), 'assigned lead*', 'assigned to the lead');
select pg_temp.back();
insert into private.outbox_event (tenant_id, event_type, aggregate_type, aggregate_id, payload)
values ('00000000-0000-0000-0000-00000000000a', 'ticket.backup', 'ticket', pg_temp.t('T129 lead raised'), jsonb_build_object(
  'asset_id', '00000000-0000-0000-0000-0000000129a1', 'assignment_group_id', '00000000-0000-0000-0000-000000012911', 'to', pg_temp.u('lead')));
select is(pg_temp.told(), 'backup lead*', 'lead and backup in one person: one alert');

-- ---------------------------------------------------------------- 2. No lead to tell: the managers, within their scope.
select is(pg_temp.after('plant', $$select public.move_ticket(pg_temp.t('T129 lead raised'), '00000000-0000-0000-0000-000000012913', 'x')$$), 'moved admin* planner*',
  'a group with no lead: who holds ticket.manage, without the one who moved it or the planner for Mumbai');
update public.ticket_setting set default_group_id = null where tenant_id = '00000000-0000-0000-0000-00000000000a';
select pg_temp.raise_as('reporter', 'T129 no group');
select is(pg_temp.told(), 'opened admin* planner* plant*', 'no rule and no default group: the managers');
update public.ticket_setting set default_group_id = '00000000-0000-0000-0000-000000012911' where tenant_id = '00000000-0000-0000-0000-00000000000a';

-- The lead works in Mumbai only: may not see this ticket.
select pg_temp.back();
update public.user_group_assignment set scope_profile_id = '00000000-0000-0000-0000-0000000129f2'
where user_id = pg_temp.u('lead') and tenant_id = '00000000-0000-0000-0000-00000000000a';
select pg_temp.raise_as('reporter', 'T129 out of scope');
select is(pg_temp.told(), 'opened admin* planner* plant*', 'a lead who may not see the ticket is not told; the managers are');
update public.user_group_assignment set scope_profile_id = null where user_id = pg_temp.u('lead') and tenant_id = '00000000-0000-0000-0000-00000000000a';

-- Lost the right, or left the company, between the action and the fan-out.
select pg_temp.act('lead');
select public.assign_ticket(pg_temp.t('T129 out of scope'), pg_temp.u('engineer'));
select pg_temp.back();
update public.tenant_membership set status = 'disabled' where user_id = pg_temp.u('engineer');
select is(pg_temp.told(), null, 'an engineer who left is not told');
update public.tenant_membership set status = 'active' where user_id = pg_temp.u('engineer');
select pg_temp.raise_as('reporter', 'T129 lost right');
delete from public.user_group_assignment where user_id = pg_temp.u('reporter') and tenant_id = '00000000-0000-0000-0000-00000000000a';
select pg_temp.told();
select is(pg_temp.after('lead', $$select public.cancel_ticket(pg_temp.t('T129 lost right'), 'x')$$), null, 'a reporter who lost the right is not told');
insert into public.user_group_assignment (tenant_id, user_id, security_group_id)
select tenant_id, pg_temp.u('reporter'), id from public.security_group where tenant_id = '00000000-0000-0000-0000-00000000000a' and template_code = 'starter.reporter';

-- ---------------------------------------------------------------- 3. What the system does.
insert into public.obligation (tenant_id, asset_id, name, obligation_type, interval_count, interval_unit, anchor, first_due_date)
values ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000129a1', 'T129 service', 'service', 3, 'month', 'completion', (now() at time zone 'Asia/Kolkata')::date + 5);
update public.ticket_setting set auto_create_from = (now() at time zone 'Asia/Kolkata')::date where tenant_id = '00000000-0000-0000-0000-00000000000a';
select private.run_ticket_job();
-- Only this service: a local database may have others that are due.
update private.outbox_event set published_at = now() where published_at is null and event_type like 'ticket.%' and aggregate_id <> pg_temp.t('T129 service');
select is(pg_temp.told(), 'opened lead*', 'opened by the job: the lead');
update public.obligation set is_active = false where name = 'T129 service';
select private.run_ticket_job();
select is(pg_temp.told(), null, 'cancelled by the job, opened by the job: nobody');
update public.obligation set is_active = true where name = 'T129 service';
select private.run_ticket_job();
select is(pg_temp.told(), 'reopened lead*', 'opened again by the job: the lead');
update public.ticket set reported_by_user_id = pg_temp.u('planner') where id = pg_temp.t('T129 service');
update public.obligation set is_active = false where name = 'T129 service';
select private.run_ticket_job();
select is(pg_temp.told(), 'cancelled planner', 'cancelled by the job, opened by hand: the one who opened it');
select results_eq($$select payload ->> 'actor_user_id', payload ->> 'reason' from public.notification where event_type = 'ticket.cancelled' and user_id = pg_temp.u('planner')$$,
  $$values (null::text, 'paused'::text)$$, 'and the alert has no person in it, so the page does not name one');
update public.ticket_setting set auto_create_from = null;

-- ---------------------------------------------------------------- 4. One email per person and company.
select is((select count(*)::int from private.ticket_email where claimed_at is null and user_id = pg_temp.u('lead')), 1, 'all of the lead''s alerts wait in one email');
select pg_temp.raise_as('b_admin', 'T129 in B', 'b');
select is(pg_temp.told(), 'opened lead*', 'the lead leads a group in company B too');
select results_eq($$select q.tenant_id, count(distinct q.id)::int, bool_and(n.tenant_id = q.tenant_id)
    from private.ticket_email q join public.notification n on n.ticket_email_id = q.id where q.user_id = pg_temp.u('lead') group by q.tenant_id order by 1$$,
  $$values ('00000000-0000-0000-0000-00000000000a'::uuid, 1, true), ('00000000-0000-0000-0000-00000000000b'::uuid, 1, true)$$,
  'two companies: two emails, each with its own tickets');
select is(
  (select string_agg(distinct m.user_id::text, ',') from public.notification n join public.tenant_membership m on m.user_id = n.user_id
   where n.tenant_id = '00000000-0000-0000-0000-00000000000b' and n.event_type like 'ticket.%' and n.payload ->> 'title' = 'T129 in B'),
  pg_temp.u('lead')::text, 'nobody of company A hears of a ticket in B');
select is((select count(*)::int from public.notification where event_type like 'ticket.%' and ticket_email_id is not null
           and emailed_on is distinct from (now() at time zone (select time_zone from public.tenant t where t.id = tenant_id))::date and payload ->> 'title' like 'T129%'),
  0, 'emailed_on is set at once, on the company''s own day');

-- 500 at once.
update private.ticket_email set status = 'skipped', claimed_at = now() where claimed_at is null;
insert into private.outbox_event (tenant_id, event_type, aggregate_type, aggregate_id, payload)
select '00000000-0000-0000-0000-00000000000a', 'ticket.opened', 'ticket', gen_random_uuid(), jsonb_build_object('ticket_no', n, 'title', 'T129 many',
  'asset_id', '00000000-0000-0000-0000-0000000129a1', 'assignment_group_id', '00000000-0000-0000-0000-000000012911', 'actor_user_id', null)
from generate_series(1, 500) n;
select is(private.fan_out_events(), 500, '500 tickets in one run');
select results_eq($$select count(*)::int, count(distinct ticket_email_id)::int from public.notification where payload ->> 'title' = 'T129 many'$$, $$values (500, 1)$$,
  '500 alerts, one email');
select results_eq($$select email, tenant_name = (select name from public.tenant where id = '00000000-0000-0000-0000-00000000000a'), jsonb_array_length(lines), lines -> 0 -> 'payload' ->> 'ticket_no' from private.claim_ticket_email()$$,
  $$values ('t129.lead@example.com'::text, true, 500, '1'::text)$$, 'claimed: one email with all 500, lowest number first');

insert into seen select id from public.notification on conflict do nothing;

-- ---------------------------------------------------------------- 5. Claim, retry, and an alert that comes meanwhile.
create function pg_temp.mail() returns uuid language sql as $$
  select id from private.ticket_email where user_id = pg_temp.u('lead') and tenant_id = '00000000-0000-0000-0000-00000000000a' and status in ('sending', 'pending') order by created_at, claimed_at nulls last limit 1 $$;
create temp table first_mail as select pg_temp.mail() as id;
select is((select count(*)::int from private.claim_ticket_email()), 0, 'a claimed email is not claimed twice');
select pg_temp.raise_as('reporter', 'T129 meanwhile');
select is(pg_temp.told(), 'opened lead*', 'an alert while the email is on its way');
select is((select count(*)::int from public.notification where ticket_email_id = (select id from first_mail)), 500, 'does not join it');
select is((select count(*)::int from private.ticket_email q join public.notification n on n.ticket_email_id = q.id where n.payload ->> 'title' = 'T129 meanwhile' and q.claimed_at is null), 1,
  'but waits in the next one');
select private.finish_ticket_email((select id from first_mail), null, 'timeout');
select results_eq($$select status, attempts, last_error, next_try_at > now() + interval '14 minutes' from private.ticket_email where id = (select id from first_mail)$$,
  $$values ('pending'::text, 1, 'timeout'::text, true)$$, 'a failed send goes back with a pause of 15 minutes');
select is((select jsonb_array_length(lines) from private.claim_ticket_email()), 1, 'the next email goes meanwhile, with the one new alert');
select pg_temp.raise_as('reporter', 'T129 after failure');
select pg_temp.told();
select is((select count(*)::int from public.notification where ticket_email_id = (select id from first_mail)), 500, 'a failed email takes no new alert either: its text must not change');
-- Put that new alert's email aside, so that only the failed one is due.
update private.ticket_email set claimed_at = now() - interval '1 day', next_try_at = now() + interval '1 day' where claimed_at is null;
update private.ticket_email set next_try_at = now() - interval '1 second' where id = (select id from first_mail);
select is((select c.id from private.claim_ticket_email() c), (select id from first_mail), 'after the pause it is tried again, under the same id');
update private.ticket_email set claimed_at = now() - interval '11 minutes' where id = (select id from first_mail);
select is((select c.id from private.claim_ticket_email() c), (select id from first_mail), 'a run that died in between: taken again after 10 minutes');
select private.finish_ticket_email((select id from first_mail), 'prov-1', null);
select results_eq($$select status, provider_id, attempts from private.ticket_email where id = (select id from first_mail)$$, $$values ('sent'::text, 'prov-1'::text, 1)$$, 'sent, with the provider''s id');
select private.finish_ticket_email((select id from first_mail), null, 'late answer');
select is((select status from private.ticket_email where id = (select id from first_mail)), 'sent', 'a late answer changes nothing');
update private.ticket_email set status = 'sending', attempts = 4 where id = (select id from first_mail);
select private.finish_ticket_email((select id from first_mail), null, 'still no');
select is((select status from private.ticket_email where id = (select id from first_mail)), 'failed', 'given up after 5 tries');

-- The daily share.
update private.ticket_email set status = 'skipped', claimed_at = now() where status <> 'skipped';
update private.ticket_email set status = 'sent', sent_at = now() where id = (select id from first_mail);
select pg_temp.raise_as('reporter', 'T129 cap');
select pg_temp.told();
select is((select count(*)::int from private.claim_ticket_email(1)), 0, 'the day''s share is used up: nothing more goes');
select is((select count(*)::int from private.ticket_email where claimed_at is null), 1, 'the email stays open and goes on collecting');
update private.ticket_email set sent_at = date_trunc('day', now(), 'UTC') - interval '1 second' where id = (select id from first_mail);
select is((select count(*)::int from private.claim_ticket_email(1)), 1, 'the next day (UTC, as the provider counts) it goes');

-- ---------------------------------------------------------------- 6. The switch, and rights lost before the send.
update public.tenant_membership set email_digest = false where user_id = pg_temp.u('lead');
select pg_temp.raise_as('reporter', 'T129 switch off');
select is(pg_temp.told(), 'opened lead', 'switch off: an alert in the app and no email');
update public.tenant_membership set email_digest = true where user_id = pg_temp.u('lead');
select pg_temp.raise_as('reporter', 'T129 switch later');
select pg_temp.told();
update public.tenant_membership set email_digest = false where user_id = pg_temp.u('lead');
select is((select count(*)::int from private.claim_ticket_email()), 0, 'switched off before the send: not sent');
update public.tenant_membership set email_digest = true where user_id = pg_temp.u('lead');
select pg_temp.raise_as('reporter', 'T129 gone'), pg_temp.told();
update public.tenant_membership set status = 'disabled' where user_id = pg_temp.u('lead');
select is((select count(*)::int from private.claim_ticket_email()), 0, 'left the company before the send: not sent');
update public.tenant_membership set status = 'active' where user_id = pg_temp.u('lead');

-- ---------------------------------------------------------------- 7. The daily summary leaves tickets out.
update public.notification set emailed_on = null where ticket_email_id is null and event_type like 'ticket.%';
-- The test service above made due-soon alerts, which do belong in a summary. The day is one no local row can have.
update public.notification set emailed_on = '2000-01-01' where emailed_on is null and event_type not like 'ticket.%';
select private.queue_email_digests('2040-01-02 03:30Z');
select is((select count(*)::int from private.notification_email where status = 'pending'), 0, 'ticket alerts alone make no summary');
insert into public.notification (tenant_id, user_id, event_id, event_type, domain, asset_id, payload, emailed_on) values
  ('00000000-0000-0000-0000-00000000000a', pg_temp.u('planner'), gen_random_uuid(), 'obligation.overdue', 'obligation', '00000000-0000-0000-0000-0000000129a1', '{"name": "T129 due"}', null);
-- Ten days on, so that a summary row of today in a local database is not in the way.
select private.queue_email_digests(now() + interval '10 days', 0);
update public.notification set emailed_on = (select max(digest_date) from private.notification_email) where event_type like 'ticket.%' and user_id = pg_temp.u('planner');
select results_eq($$select bool_or(l -> 'payload' ->> 'name' = 'T129 due'), bool_or(l ->> 'event_type' like 'ticket.%')
    from private.claim_emails() c, jsonb_array_elements(c.lines) l where c.email = 'planner.a@example.com'$$, $$values (true, false)$$,
  'a summary of the same day has the overdue service and no ticket');

-- ---------------------------------------------------------------- 8. Reading, and the jobs role.
select pg_temp.act('lead');
select cmp_ok((select count(*)::int from public.notification where event_type like 'ticket.%'), '>=', 500, 'the lead reads the alerts of company A');
select is_empty($$select 1 from public.notification where payload ->> 'title' = 'T129 in B'$$, 'and not those of company B there');
select pg_temp.back();
select is(array(select p.proname::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                where n.nspname = 'private' and exists (select 1 from aclexplode(p.proacl) a where a.grantee = 'assetly_jobs'::regrole) order by 1),
  '{claim_emails,claim_ticket_email,claim_vendor_email,finish_email,finish_ticket_email,finish_vendor_email}', 'assetly_jobs runs these six functions');
select is_empty($$select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace, unnest('{select,insert,update,delete}'::text[]) r
                  where n.nspname in ('public', 'private') and c.relkind in ('r', 'p', 'v') and has_table_privilege('assetly_jobs', c.oid, r)$$, 'and reads or writes no table');
select is_empty($$select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                  where n.nspname = 'private' and p.proname in ('ticket_alert_users', 'fan_out_events', 'claim_ticket_email', 'finish_ticket_email', 'claim_emails', 'queue_email_digests')
                    and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute'))$$, 'users run none of them');
select ok(not has_table_privilege('authenticated', 'private.ticket_email', 'select'), 'nor read the email queue');

select * from finish();
rollback;
