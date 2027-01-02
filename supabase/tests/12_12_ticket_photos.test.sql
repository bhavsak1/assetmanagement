-- Story 12.12: photos on tickets and the ticket branch of the 'attachments' storage policies (docs/data-model-goal12.md
-- §4.5). The asset and service record branches are covered, unchanged, by 3_6_attachments and 5_2b_service_attachments;
-- a short check that all three work side by side is at the end.
-- Uses the seed: tenant A (...0a, active) and B (...0b, made active here), one user per starter group
-- (...<a|b>000<n>: 1 admin, 2 plant manager, 3 planner, 4 technician, 5 auditor, 6 reporter).
-- Storage rows are written directly, as the Storage API does under the user's role. Two uploads at the same moment, in
-- two sessions, are in services/api/test/ticket-photos.test.ts.
begin;
select no_plan();

-- ---------------------------------------------------------------- Fixtures, as postgres.
delete from public.ticket_rule;
delete from public.ticket_setting;
update private.outbox_event set published_at = now() where published_at is null;
update public.tenant set status = 'active' where id = '00000000-0000-0000-0000-00000000000b';

create function pg_temp.a() returns uuid language sql immutable as $$ select '00000000-0000-0000-0000-00000000000a'::uuid $$;
create function pg_temp.b() returns uuid language sql immutable as $$ select '00000000-0000-0000-0000-00000000000b'::uuid $$;
create function pg_temp.x(p text) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-00001212' || p)::uuid $$;

insert into public.location (id, tenant_id, name) values
  (pg_temp.x('00e1'), pg_temp.a(), 'T1212 Pune'), (pg_temp.x('00e2'), pg_temp.a(), 'T1212 Mumbai');
insert into public.asset_category (id, tenant_id, name) values
  (pg_temp.x('00c1'), pg_temp.a(), 'T1212 Pumps'), (pg_temp.x('00cb'), pg_temp.b(), 'T1212 Pumps');
insert into public.asset (id, tenant_id, name, category_id, location_id) values
  (pg_temp.x('00a1'), pg_temp.a(), 'T1212 pump', pg_temp.x('00c1'), pg_temp.x('00e1')),
  (pg_temp.x('00ab'), pg_temp.b(), 'T1212 B pump', pg_temp.x('00cb'), null);
insert into public.scope_profile (id, tenant_id, name) values (pg_temp.x('00f2'), pg_temp.a(), 'T1212 Mumbai');
insert into public.scope_profile_rule (tenant_id, scope_profile_id, dimension, location_id) values
  (pg_temp.a(), pg_temp.x('00f2'), 'location', pg_temp.x('00e2'));

create temp table person (code text, user_id uuid, starter text, scope uuid);
insert into person values
  ('lead',      pg_temp.x('9001'), 'technician', null), ('engineer', pg_temp.x('9003'), 'technician', null),
  ('reporter2', pg_temp.x('9004'), 'reporter', null),   ('mumbai',   pg_temp.x('9005'), 'planner', pg_temp.x('00f2')),
  ('nobody',    pg_temp.x('9006'), null, null),
  ('admin',   '00000000-0000-0000-0000-0000000a0001', null, null), ('plant',      '00000000-0000-0000-0000-0000000a0002', null, null),
  ('planner', '00000000-0000-0000-0000-0000000a0003', null, null), ('technician', '00000000-0000-0000-0000-0000000a0004', null, null),
  ('auditor', '00000000-0000-0000-0000-0000000a0005', null, null), ('reporter',   '00000000-0000-0000-0000-0000000a0006', null, null),
  ('b_admin', '00000000-0000-0000-0000-0000000b0001', null, null);
grant select on person to public;
insert into auth.users (instance_id, id, aud, role, email)
select '00000000-0000-0000-0000-000000000000', user_id, 'authenticated', 'authenticated', 't1212.' || code || '@example.com' from person where user_id::text like '%12129%';
insert into public.user_profile (id, display_name, email)
select user_id, 'T1212 ' || code, 't1212.' || code || '@example.com' from person where user_id::text like '%12129%';
insert into public.tenant_membership (tenant_id, user_id) select pg_temp.a(), user_id from person where user_id::text like '%12129%';
insert into public.user_group_assignment (tenant_id, user_id, security_group_id, scope_profile_id)
select g.tenant_id, p.user_id, g.id, p.scope from person p
join public.security_group g on g.template_code = 'starter.' || p.starter and g.tenant_id = pg_temp.a();
insert into public.assignment_group (id, tenant_id, name) values (pg_temp.x('0901'), pg_temp.a(), 'T1212 Mechanical');
insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role) values
  (pg_temp.a(), pg_temp.x('0901'), pg_temp.x('9001'), 'lead'), (pg_temp.a(), pg_temp.x('0901'), pg_temp.x('9003'), 'member');
insert into public.ticket_setting (tenant_id, default_group_id) values (pg_temp.a(), pg_temp.x('0901'));

create function pg_temp.act(p text) returns void language sql as $$
  select tests.act_as((select user_id from person where code = p), case when p like 'b\_%' then pg_temp.b() else pg_temp.a() end) $$;
create function pg_temp.back() returns void language sql as $$
  select set_config('role', 'postgres', true), set_config('request.jwt.claims', '', true) $$;
create function pg_temp.t(p_title text) returns uuid language sql security definer as $$ select id from public.ticket where title = p_title $$;
create function pg_temp.path(p_ticket uuid, p_photo text, p_tenant uuid default pg_temp.a(), p_kind text default 'ticket') returns text language sql as $$
  select p_tenant || '/' || p_kind || '/' || p_ticket || '/' || pg_temp.x(p_photo) $$;
-- The stored file, as the current user. Returns 'ok' or the error code.
create function pg_temp.upload(p_path text, p_type text default 'image/jpeg', p_size int default 400000) returns text language plpgsql as $$
begin
  insert into storage.objects (bucket_id, name, owner_id, metadata)
  values ('attachments', p_path, auth.uid()::text, jsonb_build_object('size', p_size, 'mimetype', p_type));
  return 'ok';
exception when others then return sqlstate;
end $$;
create function pg_temp.row(p_ticket uuid, p_photo text, p_tenant uuid default pg_temp.a()) returns text language plpgsql as $$
begin
  insert into public.ticket_attachment (id, tenant_id, ticket_id, file_name) values (pg_temp.x(p_photo), p_tenant, p_ticket, 'IMG_1.jpg');
  return 'ok';
exception when others then return sqlstate;
end $$;
-- File, then row, as this person: what the page does. When the file is refused, the row is tried as if the file were
-- there, so the row's own policy is tested too.
create function pg_temp.add(p text, p_ticket uuid, p_photo text) returns text language plpgsql as $$
declare r text; v_row text; v_user uuid;
begin
  perform pg_temp.act(p);
  r := pg_temp.upload(pg_temp.path(p_ticket, p_photo));
  if r = 'ok' then
    v_row := pg_temp.row(p_ticket, p_photo);
  else
    v_user := auth.uid();
    perform pg_temp.back();
    begin
      insert into storage.objects (bucket_id, name, owner_id, metadata)
      values ('attachments', pg_temp.path(p_ticket, p_photo), v_user::text, '{"size": 1, "mimetype": "image/jpeg"}');
      perform pg_temp.act(p);
      v_row := pg_temp.row(p_ticket, p_photo);
      raise exception using errcode = 'T0000';
    exception when sqlstate 'T0000' then null;  -- takes the file away again
    end;
  end if;
  perform pg_temp.back();
  return r || ' ' || v_row;
end $$;
-- Removes as this person. Returns how many rows it touched.
create function pg_temp.remove(p text, p_photo text) returns int language plpgsql as $$
declare n int;
begin
  perform pg_temp.act(p);
  update public.ticket_attachment set deleted_at = now() where id = pg_temp.x(p_photo);
  get diagnostics n = row_count;
  perform pg_temp.back();
  return n;
end $$;
-- What this person gets: files they can open / photos the page lists.
create function pg_temp.sees(p text, p_ticket uuid) returns text language plpgsql as $$
declare r text;
begin
  perform pg_temp.act(p);
  select (select count(*) from storage.objects o where o.bucket_id = 'attachments' and o.name like '%/' || p_ticket || '/%')
         || '/' || (select count(*) from public.ticket_attachments(p_ticket)) into r;
  perform pg_temp.back();
  return r;
end $$;
create function pg_temp.kinds(p_ticket uuid) returns text language sql security definer as $$
  select string_agg(kind, ' ' order by created_at) from public.ticket_event where ticket_id = p_ticket $$;
grant execute on all functions in schema pg_temp to public;

select pg_temp.act('reporter');
select public.raise_ticket(pg_temp.x('00a1'), 'breakdown', 'T1212 main');
select public.raise_ticket(pg_temp.x('00a1'), 'breakdown', 'T1212 full');
select public.raise_ticket(pg_temp.x('00a1'), 'breakdown', 'T1212 closed');
select pg_temp.act('reporter2');
select public.raise_ticket(pg_temp.x('00a1'), 'breakdown', 'T1212 other');
select pg_temp.act('b_admin');
select public.raise_ticket(pg_temp.x('00ab'), 'breakdown', 'T1212 B');
select pg_temp.act('lead');
select public.assign_ticket(pg_temp.t('T1212 main'), pg_temp.x('9003'));
select pg_temp.back();

-- ---------------------------------------------------------------- Who may add: as comments.
select is(pg_temp.add('reporter', pg_temp.t('T1212 main'), '0101'), 'ok ok', 'a Reporter adds a photo to their own ticket');
select is(pg_temp.add('reporter', pg_temp.t('T1212 other'), '0102'), '42501 42501', 'a Reporter, on somebody else''s ticket: no file and no row');
select is(pg_temp.add('engineer', pg_temp.t('T1212 main'), '0103'), 'ok ok', 'the engineer who has it adds');
select is(pg_temp.add('technician', pg_temp.t('T1212 main'), '0104'), 'ok ok', 'a technician outside the group adds (ticket.work)');
select is(pg_temp.add('planner', pg_temp.t('T1212 other'), '0105'), 'ok ok', 'a Planner adds (ticket.manage)');
select is(pg_temp.add('auditor', pg_temp.t('T1212 main'), '0106'), '42501 42501', 'an Auditor only looks');
select is(pg_temp.add('nobody', pg_temp.t('T1212 main'), '0106'), '42501 42501', 'a member without any group: refused');
select is(pg_temp.add('mumbai', pg_temp.t('T1212 main'), '0106'), '42501 42501', 'a Planner of another location: refused');
select is(pg_temp.add('b_admin', pg_temp.t('T1212 main'), '0106'), '42501 42501', 'another company''s admin, on a path of company A: refused');

-- One rule: for every person and ticket, may add is the same as may comment.
select is_empty($$
  select p.code, k.title from person p cross join public.ticket k,
    lateral (select pg_temp.act(p.code), private.can_add_ticket_photo(k.id) as may,
                    exists (select 1 from public.ticket_detail(k.id) d where 'comment' = any (d.actions)) as comment) r
  where k.title like 'T1212%' and r.may is distinct from r.comment$$, 'may add = may comment, for everybody');
select pg_temp.back();

-- ---------------------------------------------------------------- Paths.
select pg_temp.act('engineer');
select is(pg_temp.upload(pg_temp.path(pg_temp.t('T1212 B'), '0201', pg_temp.b())), '42501', 'another company''s path and ticket: refused');
select is(pg_temp.upload(pg_temp.path(pg_temp.t('T1212 B'), '0201')), '42501', 'own company in front, another company''s ticket: refused');
select is(pg_temp.upload(pg_temp.path(pg_temp.t('T1212 main'), '0201', pg_temp.b())), '42501', 'another company in front, own ticket: refused');
select is(pg_temp.upload(pg_temp.path(pg_temp.t('T1212 main'), '0201', p_kind => 'asset')), '42501', 'a ticket id under asset: refused');
select is(pg_temp.upload(pg_temp.path(pg_temp.x('00a1'), '0201')), '42501', 'an asset id under ticket: refused');
select is(pg_temp.upload(pg_temp.path(pg_temp.t('T1212 main'), '0201', p_kind => 'tickets')), '42501', 'an unknown kind: refused');
select is(pg_temp.upload(pg_temp.path(pg_temp.t('T1212 main'), '0201') || '/x'), '42501', 'an extra path part: refused');
select is(pg_temp.upload(pg_temp.a() || '/ticket/../' || pg_temp.x('0201')), '42501', 'no ticket id: refused, not an error');

-- ---------------------------------------------------------------- File and row belong together.
select is(pg_temp.row(pg_temp.t('T1212 main'), '0202'), '23503', 'a row without a file: refused');
select is(pg_temp.upload(pg_temp.path(pg_temp.t('T1212 main'), '0203')), 'ok', 'a file without a row: stored');
select is((select count(*)::int from storage.objects where name like '%' || pg_temp.x('0203')), 0, 'but its own uploader cannot open it');
select is(pg_temp.row(pg_temp.t('T1212 other'), '0203'), '23503', 'a row on another ticket cannot claim it');
select pg_temp.act('planner');
select is(pg_temp.row(pg_temp.t('T1212 main'), '0203'), '23503', 'nor can another person');
select throws_ok($$insert into public.ticket_attachment (id, tenant_id, ticket_id, file_name, mime_type)
  values (pg_temp.x('0203'), pg_temp.a(), pg_temp.t('T1212 main'), 'x.jpg', 'image/jpeg')$$, '42501', null, 'the browser cannot name the type');
select throws_ok($$insert into public.ticket_attachment (id, tenant_id, ticket_id, file_name, created_by)
  values (pg_temp.x('0203'), pg_temp.a(), pg_temp.t('T1212 main'), 'x.jpg', pg_temp.x('9003'))$$, '42501', null, 'nor who added it');

-- Type and size, from the stored file.
select is(pg_temp.upload(pg_temp.path(pg_temp.t('T1212 main'), '0204'), 'application/pdf') || ' ' || pg_temp.row(pg_temp.t('T1212 main'), '0204'), 'ok 23514', 'a PDF: no row');
select is(pg_temp.upload(pg_temp.path(pg_temp.t('T1212 main'), '0205'), 'image/heic') || ' ' || pg_temp.row(pg_temp.t('T1212 main'), '0205'), 'ok 23514', 'a photo that was not turned into JPEG: no row');
select is(pg_temp.upload(pg_temp.path(pg_temp.t('T1212 main'), '0206'), p_size => 1048577) || ' ' || pg_temp.row(pg_temp.t('T1212 main'), '0206'), 'ok 23514', 'over 1 MB: no row');
select is((select count(*)::int from storage.objects where name ~ '(0204|0205|0206)$'), 0, 'and none of these files can be opened');
select pg_temp.back();

-- ---------------------------------------------------------------- Who may open: whoever sees the ticket. files/listed
select is(pg_temp.sees('reporter', pg_temp.t('T1212 main')), '3/3', 'the reporter opens all photos of the ticket');
select is(pg_temp.sees('reporter2', pg_temp.t('T1212 main')), '3/3', 'another Reporter sees the ticket, so also its photos');
select is(pg_temp.sees('auditor', pg_temp.t('T1212 main')), '3/3', 'an Auditor too');
select is(pg_temp.sees('mumbai', pg_temp.t('T1212 main')), '0/0', 'not a Planner of another location');
select is(pg_temp.sees('nobody', pg_temp.t('T1212 main')), '0/0', 'not a member without the right');
select is(pg_temp.sees('b_admin', pg_temp.t('T1212 main')), '0/0', 'not another company''s admin');
select tests.act_as('00000000-0000-0000-0000-0000000a0002', pg_temp.b());
select is((select count(*)::int from storage.objects) + (select count(*)::int from public.ticket_attachment), 0, 'nor somebody who forges the other company');
select pg_temp.back();
set local role anon;
select is((select count(*)::int from storage.objects), 0, 'without a login: no files');
reset role;

-- ---------------------------------------------------------------- Timeline: one line for photos added in a row, no alert.
select is(pg_temp.kinds(pg_temp.t('T1212 main')), 'opened assigned photo_added photo_added photo_added', 'one line per person here');
select is(pg_temp.add('technician', pg_temp.t('T1212 main'), '0107'), 'ok ok', 'the technician adds a second one');
select is(pg_temp.kinds(pg_temp.t('T1212 main')), 'opened assigned photo_added photo_added photo_added', 'on the same line');
select private.fan_out_events();
select is((select count(*)::int from public.notification where event_type like 'ticket.photo%' or event_type like 'ticket_attachment%'), 0, 'nobody is alerted');
select is((select count(*)::int from private.outbox_event where event_type like 'ticket.photo%' and published_at is null), 0, 'and no event is left waiting');

-- ---------------------------------------------------------------- Who may remove: who added it, or who can assign.
select pg_temp.act('reporter');
select is((select string_agg(right(id::text, 4), ' ' order by id) from public.ticket_attachments(pg_temp.t('T1212 main')) where can_remove), '0101', 'the page offers the reporter only their own');
select pg_temp.act('lead');
select is((select count(*)::int from public.ticket_attachments(pg_temp.t('T1212 main')) where can_remove), 4, 'and the lead all');
select throws_ok(format('delete from public.ticket_attachment where id = %L', pg_temp.x('0101')), '42501', null, 'never a hard delete');
select throws_ok(format('update public.ticket_attachment set file_name = ''x'' where id = %L', pg_temp.x('0101')), '42501', null, 'and no other change');
select pg_temp.back();
select is(pg_temp.remove('reporter', '0103'), 0, 'a Reporter cannot remove the engineer''s photo');
select is(pg_temp.remove('engineer', '0101'), 0, 'the engineer cannot remove the reporter''s');
select is(pg_temp.remove('auditor', '0101') + pg_temp.remove('mumbai', '0101') + pg_temp.remove('b_admin', '0101'), 0, 'nor an Auditor, another location, another company');
select is(pg_temp.remove('reporter', '0101'), 1, 'the reporter removes their own');
select is(pg_temp.sees('reporter', pg_temp.t('T1212 main')), '3/3', 'a removed photo cannot be opened, by the person who added it');
select is(pg_temp.sees('admin', pg_temp.t('T1212 main')), '3/3', 'nor by an admin');
select is((select count(*)::int from storage.objects where name like '%' || pg_temp.x('0101')), 1, 'the file itself stays in storage');
select is(pg_temp.remove('lead', '0103'), 1, 'the lead removes the engineer''s');
select is(pg_temp.remove('plant', '0104'), 1, 'a Plant Manager too');
select is(pg_temp.kinds(pg_temp.t('T1212 main')), 'opened assigned photo_added photo_added photo_added photo_removed photo_removed photo_removed', 'each remover has a line');
select pg_temp.act('lead');
update public.ticket_attachment set deleted_at = null where id = pg_temp.x('0103');
select is((select count(*)::int from public.ticket_attachment where id = pg_temp.x('0103') and deleted_at is null), 0, 'a removed photo is not put back');
select is((select count(*)::int from storage.objects where name like '%' || pg_temp.x('0103')), 0, 'and stays closed');
select is(pg_temp.upload(pg_temp.path(pg_temp.t('T1212 main'), '0103')) <> 'ok', true, 'and its file is not replaced');
update storage.objects set metadata = '{}' where bucket_id = 'attachments';
select pg_temp.back();
select is((select count(*)::int from storage.objects where metadata = '{}'), 0, 'no stored photo can be overwritten');
select is((select count(*)::int from public.audit_log where table_name = 'ticket_attachment' and record_id = pg_temp.x('0101')), 2, 'audit: added and removed');

-- ---------------------------------------------------------------- The limit: 10.
select is((select string_agg(distinct pg_temp.add('reporter', pg_temp.t('T1212 full'), '030' || to_hex(n)), ',') from generate_series(1, 10) n), 'ok ok', 'ten photos');
select is(pg_temp.add('reporter', pg_temp.t('T1212 full'), '030b'), '42501 54000', 'the 11th: the file is refused, and the row says why');
select is(pg_temp.kinds(pg_temp.t('T1212 full')), 'opened photo_added', 'ten photos in a row are one line');
select is(pg_temp.remove('reporter', '0301'), 1, 'one can be removed from a full ticket');
select is(pg_temp.add('reporter', pg_temp.t('T1212 full'), '030b'), 'ok ok', 'then there is room again');
-- A file that was stored before the ticket became full.
insert into storage.objects (bucket_id, name, owner_id, metadata)
values ('attachments', pg_temp.path(pg_temp.t('T1212 full'), '030c'), '00000000-0000-0000-0000-0000000a0006', '{"size": 1, "mimetype": "image/jpeg"}');
select pg_temp.act('reporter');
select is(pg_temp.row(pg_temp.t('T1212 full'), '030c'), '54000', 'the row counts again, whatever the upload said');
select pg_temp.back();

-- ---------------------------------------------------------------- Closed tickets (as comments, L13).
select pg_temp.act('lead');
select public.cancel_ticket(pg_temp.t('T1212 closed'), 'Not needed');
select pg_temp.back();
select is(pg_temp.add('reporter', pg_temp.t('T1212 closed'), '0401'), 'ok ok', 'a photo on a cancelled ticket');
update public.ticket set status = 'done', assignee_user_id = pg_temp.x('9003'), finished_at = now(), cancelled_by_user_id = null where id = pg_temp.t('T1212 closed');
select is(pg_temp.add('engineer', pg_temp.t('T1212 closed'), '0402'), 'ok ok', 'and on a done one');
select is(pg_temp.remove('engineer', '0402'), 1, 'and removed again');

-- ---------------------------------------------------------------- A person who lost the right, and a read-only company.
update public.user_group_assignment set deleted_at = now() where user_id = pg_temp.x('9004');
select is(pg_temp.sees('reporter2', pg_temp.t('T1212 other')), '0/0', 'without the right the photos are closed at once');
update public.tenant set status = 'read_only' where id = pg_temp.a();
select is(pg_temp.add('engineer', pg_temp.t('T1212 main'), '0501'), '42501 42501', 'a read-only company: nothing added');
select is(pg_temp.remove('lead', '0107'), 0, 'nothing removed');
select is(pg_temp.sees('engineer', pg_temp.t('T1212 main')), '1/1', 'still opened');
update public.tenant set status = 'active' where id = pg_temp.a();

-- ---------------------------------------------------------------- The older branches beside it.
select policies_are('storage', 'objects', array['attachments_insert', 'attachments_select'], 'storage: still only insert and select policies');
select pg_temp.act('planner');
select is(pg_temp.upload(pg_temp.path(pg_temp.x('00a1'), '0601', p_kind => 'asset'), 'application/pdf'), 'ok', 'a PDF on an asset still goes up');
insert into public.asset_attachment (id, tenant_id, asset_id, file_name) values (pg_temp.x('0601'), pg_temp.a(), pg_temp.x('00a1'), 'Manual.pdf');
select is((select count(*)::int from storage.objects where name like '%' || pg_temp.x('0601')), 1, 'and can be opened');
select pg_temp.act('reporter');
select is((select count(*)::int from storage.objects where name like '%' || pg_temp.x('0601')), 0, 'but not by a Reporter, who has no right to asset files');
select is(pg_temp.upload(pg_temp.path(pg_temp.x('00a1'), '0602', p_kind => 'asset')), '42501', 'nor can a Reporter add one');
select pg_temp.back();

-- ---------------------------------------------------------------- Harness. Inserted as postgres, so the uploader is not checked.
insert into storage.objects (bucket_id, name, owner_id, metadata) values
  ('attachments', pg_temp.path(pg_temp.t('T1212 main'), '0a0a'), '00000000-0000-0000-0000-0000000000a1', '{"size": 1, "mimetype": "image/jpeg"}'),
  ('attachments', pg_temp.path(pg_temp.t('T1212 B'), '0b0b', pg_temp.b()), '00000000-0000-0000-0000-0000000000a1', '{"size": 1, "mimetype": "image/jpeg"}');
select * from tests.cross_tenant('public.ticket_attachment', 'ticket',
  jsonb_build_object('id', pg_temp.x('0a0a'), 'ticket_id', pg_temp.t('T1212 main'), 'file_name', 'ct-row.jpg'),
  jsonb_build_object('id', pg_temp.x('0b0b'), 'ticket_id', pg_temp.t('T1212 B')));

select * from finish();
rollback;
