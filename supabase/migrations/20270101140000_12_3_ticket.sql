-- Story 12.3: tickets, their timeline and the ticket number counter.
-- Design: docs/data-model-goal12.md §3, §4.2, §4.3. OWNER REVIEW (CLAUDE.md §9): RLS policies.
-- Written only by the actions in 12_3_ticket_actions: no insert, update or delete grant on any table here.

-- Last number used per tenant. Private, like asset_tag_counter: users never read it.
create table private.ticket_counter (
  tenant_id uuid primary key references public.tenant (id),
  last_no   bigint not null
);
alter table private.ticket_counter enable row level security;
revoke all on private.ticket_counter from public, anon, authenticated;

-- Open means new, assigned, in_progress or on_hold. A ticket is cancelled, never deleted.
create table public.ticket (
  id                    uuid primary key default gen_random_uuid(),
  tenant_id             uuid not null references public.tenant (id),
  ticket_no             bigint not null,  -- shown as T-123
  ticket_type           text not null check (ticket_type in ('breakdown', 'planned', 'request')),
  asset_id              uuid not null,
  title                 text not null check (length(btrim(title)) between 1 and 200 and length(title) <= 200),
  details               text null check (length(details) <= 4000),
  priority              text not null check (priority in ('high', 'medium', 'low')),
  status                text not null default 'new'
                        check (status in ('new', 'assigned', 'in_progress', 'on_hold', 'done', 'cancelled')),
  assignment_group_id   uuid null,         -- null: no rule matched, nobody can take it until it is moved
  assignee_user_id      uuid null,         -- kept on done and cancelled
  reported_by_user_id   uuid null,         -- null: the job (12.8)
  obligation_id         uuid null,
  obligation_due_date   date null,
  started_at            timestamptz null,  -- by the current assignee; the timeline keeps earlier starts
  finished_at           timestamptz null,
  held_at               timestamptz null,
  cancelled_by_user_id  uuid null,         -- null on a cancelled ticket: the system did it
  backup_at             timestamptz null,  -- the group's backup has been used (§3.1)
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  created_by            uuid null references public.user_profile (id),
  updated_by            uuid null references public.user_profile (id),
  deleted_at            timestamptz null,
  unique (tenant_id, id),
  unique (tenant_id, ticket_no),
  foreign key (tenant_id, asset_id) references public.asset (tenant_id, id),
  foreign key (tenant_id, assignment_group_id) references public.assignment_group (tenant_id, id),
  foreign key (tenant_id, obligation_id) references public.obligation (tenant_id, id),
  foreign key (tenant_id, assignee_user_id) references public.tenant_membership (tenant_id, user_id),
  foreign key (tenant_id, reported_by_user_id) references public.tenant_membership (tenant_id, user_id),
  foreign key (tenant_id, cancelled_by_user_id) references public.tenant_membership (tenant_id, user_id),
  check ((ticket_type = 'planned') = (obligation_id is not null)),
  check ((obligation_id is null) = (obligation_due_date is null)),
  check (case status when 'new'         then assignee_user_id is null and started_at is null
                     when 'assigned'    then assignee_user_id is not null and started_at is null
                     when 'in_progress' then assignee_user_id is not null and started_at is not null
                     when 'on_hold'     then assignee_user_id is not null and started_at is not null
                     else true end),
  check ((status = 'on_hold') = (held_at is not null)),
  check ((status = 'done') = (finished_at is not null)),
  check (status = 'cancelled' or cancelled_by_user_id is null)
);
-- Never two tickets for one service: one open at a time, and one ever per due date.
create unique index ticket_open_obligation_uq on public.ticket (tenant_id, obligation_id)
  where obligation_id is not null and deleted_at is null and status in ('new', 'assigned', 'in_progress', 'on_hold');
create unique index ticket_obligation_due_uq on public.ticket (tenant_id, obligation_id, obligation_due_date)
  where obligation_id is not null and deleted_at is null;
create index ticket_open_idx on public.ticket (tenant_id, status, priority, created_at)
  where status in ('new', 'assigned', 'in_progress', 'on_hold');
create index ticket_assignee_idx on public.ticket (tenant_id, assignee_user_id);
create index ticket_group_idx on public.ticket (tenant_id, assignment_group_id);
create index ticket_asset_idx on public.ticket (tenant_id, asset_id);

create trigger check_soft_delete before update of deleted_at on public.ticket
  for each row execute function private.check_soft_delete('ticket', 'manage');
create trigger set_updated_at before update on public.ticket
  for each row execute function private.set_updated_at();
create trigger audit after insert or update or delete on public.ticket
  for each row execute function private.audit_row('data');

-- The timeline. Append-only, and itself the record of who did what, so it has no audit trigger: that would
-- add a second outbox row for every action (see log_ticket_event in 12_3_ticket_actions).
create table public.ticket_event (
  id            uuid primary key default gen_random_uuid(),
  tenant_id     uuid not null references public.tenant (id),
  ticket_id     uuid not null,
  asset_id      uuid not null,  -- the ticket's asset, for the scope clause
  kind          text not null check (kind in ('opened', 'assigned', 'moved', 'started', 'held', 'resumed', 'refused',
                                              'backup', 'edited', 'cancelled', 'reopened', 'commented')),
  actor_user_id uuid null,      -- null: the system
  note          text null check (length(note) <= 2000),
  data          jsonb not null default '{}',
  -- Not now(): a refusal and its hand-over share a transaction, and the timeline must keep their order.
  created_at    timestamptz not null default clock_timestamp(),
  unique (tenant_id, id),
  foreign key (tenant_id, ticket_id) references public.ticket (tenant_id, id),
  foreign key (tenant_id, asset_id) references public.asset (tenant_id, id),
  foreign key (tenant_id, actor_user_id) references public.tenant_membership (tenant_id, user_id)
);
create index ticket_event_ticket_idx on public.ticket_event (tenant_id, ticket_id, created_at);

-- The 1.5 audit_log guard, now naming the table it protects, so the timeline can share it.
create or replace function private.audit_log_append_only()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception '% is append-only', tg_table_name;
end;
$$;
create trigger append_only before update or delete on public.ticket_event
  for each row execute function private.audit_log_append_only();
create trigger append_only_truncate before truncate on public.ticket_event
  for each statement execute function private.audit_log_append_only();

-- RLS: read only, 1.4 pattern with the 6.1 scope clause. The ticket follows its asset's location and category.
alter table public.ticket enable row level security;
create policy ticket_select on public.ticket
  for select to authenticated
  using (tenant_id = (select private.current_tenant_id())
         and (select private.has_permission('ticket', 'view'))
         and ((select private.scope_all('ticket', 'view')) or asset_id in (select private.scope_asset_ids('ticket', 'view'))));

alter table public.ticket_event enable row level security;
create policy ticket_event_select on public.ticket_event
  for select to authenticated
  using (tenant_id = (select private.current_tenant_id())
         and (select private.has_permission('ticket', 'view'))
         and ((select private.scope_all('ticket', 'view')) or asset_id in (select private.scope_asset_ids('ticket', 'view'))));

revoke all on public.ticket, public.ticket_event from anon, authenticated, service_role;
grant select on public.ticket, public.ticket_event to authenticated;
