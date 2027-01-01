-- Story 12.6: a service record can come from a ticket, with or without a scheduled service
-- (docs/data-model-goal12.md §5). The actions are in 12_6_finish_ticket.
-- OWNER REVIEW (CLAUDE.md §9): the service_record change and service_record_view.

alter table public.service_record
  alter column obligation_id drop not null,
  add column ticket_id uuid null,
  -- System only, for undo: the due date and the rule just before this record moved the dates. Null on records
  -- made before 12.6, where undo works the date out from the rule as it did then.
  add column prev_next_due_date date null,
  add column prev_rule jsonb null,
  add constraint service_record_source_check check (obligation_id is not null or ticket_id is not null),
  add constraint service_record_ticket_fkey foreign key (tenant_id, ticket_id) references public.ticket (tenant_id, id);
create unique index service_record_ticket_uq on public.service_record (tenant_id, ticket_id)
  where ticket_id is not null and deleted_at is null;
-- Columns are granted one by one (5.2): the cost and the prev_ columns above stay unreadable here.
grant select (ticket_id) on public.service_record to authenticated;

alter table public.ticket_event drop constraint ticket_event_kind_check;
alter table public.ticket_event add constraint ticket_event_kind_check
  check (kind in ('opened', 'assigned', 'moved', 'started', 'held', 'resumed', 'refused', 'backup', 'edited',
                  'cancelled', 'reopened', 'commented', 'done', 'undone'));

-- As 6.1, with ticket_id added at the end.
create or replace view public.service_record_view as
  select r.id, r.tenant_id, r.obligation_id, r.asset_id, r.done_on, r.done_by_user_id, r.vendor_id, r.outcome,
         r.certificate_expiry, r.notes,
         case when (select private.has_permission('service_values', 'view')) then r.cost_amount end as cost_amount,
         case when (select private.has_permission('service_values', 'view')) then r.cost_currency end as cost_currency,
         r.advanced, r.created_at, r.updated_at, r.created_by, r.updated_by, r.ticket_id
  from public.service_record r
  where r.tenant_id = (select private.current_tenant_id())
    and (select private.has_permission('service_record', 'view'))
    and r.deleted_at is null
    and ((select private.scope_all('service_record', 'view')) or r.asset_id in (select private.scope_asset_ids('service_record', 'view')));

-- As 5.2, with the ticket. Invoker, so its number and title show only with ticket.view.
drop function public.service_history(uuid, uuid);
create function public.service_history(p_asset_id uuid, p_obligation_id uuid default null)
returns table (id uuid, obligation_id uuid, obligation_name text, done_on date, outcome text,
               done_by_user_id uuid, done_by_name text, vendor_id uuid, vendor_name text,
               certificate_expiry date, notes text, cost_amount numeric, cost_currency text, advanced boolean,
               ticket_id uuid, ticket_no bigint, ticket_title text)
language sql stable set search_path = '' as $$
  select r.id, r.obligation_id, o.name, r.done_on, r.outcome, r.done_by_user_id, private.member_name(r.done_by_user_id),
         r.vendor_id, v.name, r.certificate_expiry, r.notes, r.cost_amount, r.cost_currency::text, r.advanced,
         r.ticket_id, k.ticket_no, k.title
  from public.service_record_view r
  left join public.obligation o on o.tenant_id = r.tenant_id and o.id = r.obligation_id
  left join public.vendor v on v.tenant_id = r.tenant_id and v.id = r.vendor_id
  left join public.ticket k on k.tenant_id = r.tenant_id and k.id = r.ticket_id
  where r.asset_id = p_asset_id and (p_obligation_id is null or r.obligation_id = p_obligation_id)
  order by r.done_on desc, r.created_at desc, r.id
$$;
revoke all on function public.service_history(uuid, uuid) from public, anon;
grant execute on function public.service_history(uuid, uuid) to authenticated;

-- As 5.3, with the ticket columns at the end.
create or replace function private.completion_list_sql(
  p_term text, p_category_id uuid, p_location_id uuid, p_type text, p_vendor_id uuid, p_coverage text,
  p_after_value text, p_after_id uuid, p_limit integer)
returns text language plpgsql stable set search_path = '' as $$
declare
  v_sql text;
begin
  if p_limit is null or p_limit not between 1 and 100 then
    raise exception 'limit must be 1 to 100' using errcode = '22023';
  end if;
  -- Obligation, vendor and ticket through invoker joins: each shows only with the view right of its own domain.
  v_sql := 'select r.id, r.obligation_id, r.asset_id, r.done_on, r.outcome, private.member_name(r.done_by_user_id),'
        || ' r.vendor_id, vn.name, r.cost_amount, r.cost_currency::text,'
        || ' (select count(*)::int from public.service_record_attachment f'
        || '   where f.tenant_id = r.tenant_id and f.service_record_id = r.id and f.deleted_at is null),'
        || ' o.name, o.obligation_type, v.tag, v.name, v.location_id, v.category_id,'
        || ' v.in_service_date, v.purchase_date, v.purchase_value, v.purchase_currency::text,'
        || ' r.ticket_id, k.ticket_no, k.title'
        || ' from public.service_record_view r'
        || ' join public.asset_view v on v.tenant_id = r.tenant_id and v.id = r.asset_id'
        || ' left join public.obligation o on o.tenant_id = r.tenant_id and o.id = r.obligation_id'
        || ' left join public.vendor vn on vn.tenant_id = r.tenant_id and vn.id = r.vendor_id'
        || ' left join public.ticket k on k.tenant_id = r.tenant_id and k.id = r.ticket_id'
        || ' where ' || private.maintenance_where(p_term, p_category_id, p_location_id, p_type, p_vendor_id, p_coverage);
  -- service_record_done_idx is (done_on desc, id): start at the cursor date, then skip ids already shown.
  if p_after_id is not null then
    v_sql := v_sql || format(' and r.done_on <= %1$L::date and (r.done_on < %1$L::date or r.id > %2$L::uuid)',
                             p_after_value, p_after_id);
  end if;
  return v_sql || format(' order by r.done_on desc, r.id limit %s', p_limit);
end;
$$;

drop function public.list_completions(text, uuid, uuid, text, uuid, text, text, uuid, integer);
create function public.list_completions(
  p_term text default null, p_category_id uuid default null, p_location_id uuid default null,
  p_type text default null, p_vendor_id uuid default null, p_coverage text default null,
  p_after_value text default null, p_after_id uuid default null, p_limit integer default 50)
returns table (id uuid, obligation_id uuid, asset_id uuid, done_on date, outcome text, done_by_name text,
               vendor_id uuid, vendor_name text, cost_amount numeric, cost_currency text, attachments integer,
               obligation_name text, obligation_type text, tag text, asset_name text, location_id uuid,
               category_id uuid, in_service_date date, purchase_date date, purchase_value numeric,
               purchase_currency text, ticket_id uuid, ticket_no bigint, ticket_title text)
language plpgsql stable set search_path = '' as $$
begin
  return query execute private.completion_list_sql(p_term, p_category_id, p_location_id, p_type, p_vendor_id,
                                                   p_coverage, p_after_value, p_after_id, p_limit);
end;
$$;
revoke all on function public.list_completions(text, uuid, uuid, text, uuid, text, text, uuid, integer) from public, anon;
grant execute on function public.list_completions(text, uuid, uuid, text, uuid, text, text, uuid, integer) to authenticated;

-- As 12.4. A planned ticket's "done" line has no note of its own: the record's notes need service_record.view,
-- which someone who only reports problems does not hold. RLS of service_record decides that here.
create or replace function public.ticket_timeline(p_ticket_id uuid)
returns table (id uuid, kind text, actor_user_id uuid, actor_name text, note text, data jsonb, to_name text,
               created_at timestamptz)
language sql stable set search_path = '' as $$
  select e.id, e.kind, e.actor_user_id, private.member_name(e.actor_user_id),
         coalesce(e.note, (select r.notes from public.service_record r
                           where e.kind = 'done' and r.tenant_id = e.tenant_id and r.id = (e.data ->> 'service_record_id')::uuid)),
         e.data,
         case when e.kind = 'moved'
              then (select g.name from public.assignment_group g where g.tenant_id = e.tenant_id and g.id = (e.data ->> 'to')::uuid)
              else private.member_name((e.data ->> 'to')::uuid) end,
         e.created_at
  from public.ticket_event e
  where e.ticket_id = p_ticket_id
  order by e.created_at desc, e.id;
$$;
