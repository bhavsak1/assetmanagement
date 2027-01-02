-- Story 12.12: photos on tickets (docs/data-model-goal12.md §4.5, leans L65 to L75).
-- OWNER REVIEW (CLAUDE.md §9): file access. A third entity in the 3.6 bucket 'attachments', a copy of
-- service_record_attachment (5.2b) with ticket_id. The asset and service record branches of the upload check and of
-- the read policy are unchanged. Still no update or delete policy on storage.objects.
-- Path: <tenant_id>/ticket/<ticket_id>/<ticket_attachment.id>

create table public.ticket_attachment (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null references public.tenant (id),
  ticket_id   uuid not null,
  -- Untrusted: shown as text only, never part of a path.
  file_name   text not null check (btrim(file_name) <> '' and length(file_name) <= 255 and file_name !~ '[/\\[:cntrl:]]'),
  -- Both copied from the stored object by the insert trigger, never taken from the client. The page shrinks a photo to
  -- a JPEG of about 0.4 MB before it goes up; 1 MB leaves room for a busy picture (L66).
  mime_type   text not null check (mime_type = 'image/jpeg'),
  size_bytes  bigint not null check (size_bytes between 1 and 1048576),
  object_path text generated always as (tenant_id::text || '/ticket/' || ticket_id::text || '/' || id::text) stored,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  created_by  uuid null default auth.uid() references public.user_profile (id),
  updated_by  uuid null references public.user_profile (id),
  deleted_at  timestamptz null,
  unique (tenant_id, id),
  unique (object_path),
  foreign key (tenant_id, ticket_id) references public.ticket (tenant_id, id)
);
create index ticket_attachment_ticket_idx on public.ticket_attachment (tenant_id, ticket_id, created_at) where deleted_at is null;

-- ---------------------------------------------------------------- Who may add and who may remove.
-- L65: 10 photos per ticket. The one place with the number; the page only repeats it to hide its buttons.
create function private.ticket_photos_full(p_ticket_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select count(*) >= 10 from public.ticket_attachment a
  where a.tenant_id = private.current_tenant_id() and a.ticket_id = p_ticket_id and a.deleted_at is null;
$$;
revoke all on function private.ticket_photos_full(uuid) from public, anon, authenticated;

-- Add: whoever may comment on this ticket now. ticket_actions already checks ticket.view, the asset's scope, the role
-- and a tenant that can write. Used by the upload and by the row.
create function private.can_add_ticket_photo(p_ticket_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.ticket t
                 where t.tenant_id = private.current_tenant_id() and t.id = p_ticket_id and t.deleted_at is null
                   and 'comment' = any (private.ticket_actions(t)))
     and not private.ticket_photos_full(p_ticket_id);
$$;

-- Remove (L67): the person who added it, while they may still comment, and whoever can assign the ticket.
create function private.can_remove_ticket_photo(p_ticket_id uuid, p_created_by uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.ticket t
                 where t.tenant_id = private.current_tenant_id() and t.id = p_ticket_id and t.deleted_at is null
                   and 'comment' = any (private.ticket_actions(t))
                   and (p_created_by = auth.uid() or 'assign' = any (private.ticket_roles(t))));
$$;
revoke all on function private.can_add_ticket_photo(uuid), private.can_remove_ticket_photo(uuid, uuid) from public, anon;
grant execute on function private.can_add_ticket_photo(uuid), private.can_remove_ticket_photo(uuid, uuid) to authenticated;

-- ---------------------------------------------------------------- Triggers.
-- As check_service_attachment_object (5.2b): the object must already be uploaded (Z6), by the caller. Plus the limit:
-- the lock makes two uploads to one ticket wait for each other, so the second one counts the first.
-- shortcut: reads Supabase's storage.objects, the one Supabase-only piece; a move off Supabase rewrites this function.
create function private.check_ticket_attachment()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_meta jsonb;
begin
  perform 1 from public.ticket t where t.tenant_id = new.tenant_id and t.id = new.ticket_id for update;
  if private.ticket_photos_full(new.ticket_id) then
    raise exception 'this ticket has its 10 photos' using errcode = '54000';
  end if;
  select o.metadata into v_meta
  from storage.objects o
  where o.bucket_id = 'attachments'
    and o.name = new.tenant_id::text || '/ticket/' || new.ticket_id::text || '/' || new.id::text
    and (auth.uid() is null or o.owner_id = auth.uid()::text);
  if v_meta is null then
    raise exception 'attachment file not found' using errcode = '23503';
  end if;
  new.mime_type  := v_meta ->> 'mimetype';
  new.size_bytes := (v_meta ->> 'size')::bigint;
  return new;
end;
$$;

-- L69: a line on the timeline, and no alert (fan_out_events does not name these kinds). Photos that one person adds
-- one after another, within 10 minutes, share a line.
create function private.log_ticket_photo()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_kind text := case tg_op when 'INSERT' then 'photo_added' else 'photo_removed' end;
  t      public.ticket;
  v_last public.ticket_event;
begin
  select * into t from public.ticket k where k.tenant_id = new.tenant_id and k.id = new.ticket_id;
  select * into v_last from public.ticket_event e
  where e.tenant_id = new.tenant_id and e.ticket_id = new.ticket_id order by e.created_at desc limit 1;
  if (v_last.kind = v_kind and v_last.created_at > clock_timestamp() - interval '10 minutes'
      and v_last.actor_user_id is not distinct from auth.uid()) is not true then
    perform private.log_ticket_event(t, v_kind);
  end if;
  return null;
end;
$$;
revoke all on function private.check_ticket_attachment(), private.log_ticket_photo() from public, anon, authenticated;

alter table public.ticket_event drop constraint ticket_event_kind_check;
alter table public.ticket_event add constraint ticket_event_kind_check
  check (kind in ('opened', 'assigned', 'moved', 'started', 'held', 'resumed', 'refused', 'backup', 'edited', 'cancelled',
                  'reopened', 'commented', 'done', 'undone', 'respond_missed', 'fix_missed', 'unassigned',
                  'vendor_emailed', 'vendor_email_failed', 'photo_added', 'photo_removed'));

create trigger check_attachment_object before insert on public.ticket_attachment
  for each row execute function private.check_ticket_attachment();
create trigger set_updated_at before update on public.ticket_attachment
  for each row execute function private.set_updated_at();
-- The policy below decides who removes which photo; a Reporter holds only view and create.
create trigger check_soft_delete before update of deleted_at on public.ticket_attachment
  for each row execute function private.check_soft_delete('ticket', 'view');
create trigger log_added after insert on public.ticket_attachment
  for each row execute function private.log_ticket_photo();
create trigger log_removed after update of deleted_at on public.ticket_attachment
  for each row when (old.deleted_at is null and new.deleted_at is not null) execute function private.log_ticket_photo();
create trigger audit after insert or update or delete on public.ticket_attachment
  for each row execute function private.audit_row('data');

-- ---------------------------------------------------------------- RLS. Removed rows stay readable, their files do not.
alter table public.ticket_attachment enable row level security;

create policy ticket_attachment_select on public.ticket_attachment
  for select to authenticated
  using (tenant_id = (select private.current_tenant_id())
         and (select private.has_permission('ticket', 'view'))
         and ((select private.scope_all('ticket', 'view'))
              or ticket_id in (select t.id from public.ticket t
                               where t.asset_id in (select private.scope_asset_ids('ticket', 'view')))));
create policy ticket_attachment_insert on public.ticket_attachment
  for insert to authenticated
  with check (tenant_id = (select private.current_tenant_id())
              and (select private.tenant_can_write())
              and private.can_add_ticket_photo(ticket_id));
-- The only user update is the removal. It cannot be undone, or a put-back photo would pass the limit.
create policy ticket_attachment_update on public.ticket_attachment
  for update to authenticated
  using (tenant_id = (select private.current_tenant_id())
         and (select private.tenant_can_write())
         and deleted_at is null
         and private.can_remove_ticket_photo(ticket_id, created_by))
  with check (tenant_id = (select private.current_tenant_id())
              and (select private.tenant_can_write())
              and deleted_at is not null
              and private.can_remove_ticket_photo(ticket_id, created_by));

revoke all on public.ticket_attachment from anon, authenticated;
grant select on public.ticket_attachment to authenticated;
grant insert (id, tenant_id, ticket_id, file_name) on public.ticket_attachment to authenticated;
grant update (deleted_at) on public.ticket_attachment to authenticated;

-- Live photos of one ticket, in the order they came. Invoker, so the RLS above decides.
create function public.ticket_attachments(p_ticket_id uuid)
returns table (id uuid, file_name text, object_path text, created_at timestamptz, uploaded_by text, can_remove boolean)
language sql stable set search_path = '' as $$
  select a.id, a.file_name, a.object_path, a.created_at, private.member_name(a.created_by),
         private.can_remove_ticket_photo(a.ticket_id, a.created_by)
  from public.ticket_attachment a
  where a.ticket_id = p_ticket_id and a.deleted_at is null
  order by a.created_at, a.id
$$;
revoke all on function public.ticket_attachments(uuid) from public, anon;
grant execute on function public.ticket_attachments(uuid) to authenticated;

-- ---------------------------------------------------------------- Storage.
-- As 6.1, plus the ticket branch.
create or replace function private.can_upload_attachment(p_name text)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare
  v_uuid constant text := '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
  v_id   uuid;
begin
  if p_name is null or p_name !~ ('^' || v_uuid || '/(asset|service_record|ticket)/' || v_uuid || '/' || v_uuid || '$') then
    return false;
  end if;
  v_id := split_part(p_name, '/', 3)::uuid;
  -- A null anywhere (no tenant claim) makes the whole result null, which the policy treats as refused.
  return split_part(p_name, '/', 1)::uuid = private.current_tenant_id()
     and private.tenant_can_write()
     and case split_part(p_name, '/', 2)
           -- A live asset of the current tenant, in asset_attachment.create scope.
           when 'asset' then private.has_permission('asset_attachment', 'create')
             and exists (select 1 from public.asset a
                         where a.tenant_id = private.current_tenant_id() and a.id = v_id and a.deleted_at is null)
             and private.asset_in_scope('asset_attachment', 'create', v_id)
           -- A live (not undone) service record of the current tenant, its asset in service_record.create scope.
           when 'service_record' then private.has_permission('service_record', 'create')
             and exists (select 1 from public.service_record r
                         where r.tenant_id = private.current_tenant_id() and r.id = v_id and r.deleted_at is null
                           and private.asset_in_scope('service_record', 'create', r.asset_id))
           -- A ticket of the current tenant the caller may comment on, with room for one more.
           when 'ticket' then private.can_add_ticket_photo(v_id)
         end;
end;
$$;

-- As 5.2b, plus the ticket photos. Each row's own RLS checks the tenant, the view right and the scope.
alter policy attachments_select on storage.objects
  using (bucket_id = 'attachments'
         and (exists (select 1 from public.asset_attachment a
                      where a.object_path = objects.name and a.deleted_at is null)
              or exists (select 1 from public.service_record_attachment a
                         join public.service_record r on r.tenant_id = a.tenant_id and r.id = a.service_record_id
                         where a.object_path = objects.name and a.deleted_at is null and r.deleted_at is null)
              or exists (select 1 from public.ticket_attachment a
                         join public.ticket t on t.tenant_id = a.tenant_id and t.id = a.ticket_id
                         where a.object_path = objects.name and a.deleted_at is null and t.deleted_at is null)));
