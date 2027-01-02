-- Story 5.6: read-only check for scripts/demo-tenant.sql. Run as postgres before and after a run:
-- the non-demo rows must not change; the demo rows must match the targets in docs/data-model-goal5.md §15.2.

-- 1. Rows per tenant (every tenant). Compare the non-demo lines before and after.
select t.slug, t.status,
  (select count(*) from public.asset x where x.tenant_id = t.id) as assets,
  (select count(*) from public.obligation x where x.tenant_id = t.id) as obligations,
  (select count(*) from public.service_record x where x.tenant_id = t.id) as service_records,
  (select count(*) from public.coverage x where x.tenant_id = t.id) as coverage,
  (select count(*) from public.vendor x where x.tenant_id = t.id) as vendors,
  (select count(*) from public.location x where x.tenant_id = t.id) as locations,
  (select count(*) from public.asset_category x where x.tenant_id = t.id) as categories,
  (select count(*) from public.tenant_membership x where x.tenant_id = t.id and x.status = 'active') as active_members,
  (select count(*) from public.audit_log x where x.tenant_id = t.id) as audit_rows
from public.tenant t order by t.slug;

-- 2. The live demo tenant: assets per status, obligations per state, assets per coverage state.
select 'asset' as what, status as bucket, count(*) from public.asset
where tenant_id = (select id from public.tenant where slug = 'demo-manufacturing') group by status
union all
select 'obligation', due_state, count(*) from public.obligation
where tenant_id = (select id from public.tenant where slug = 'demo-manufacturing') group by due_state
union all
select 'coverage_state', coalesce(coverage_state, '(null)'), count(*) from public.asset
where tenant_id = (select id from public.tenant where slug = 'demo-manufacturing') group by coverage_state
order by 1, 2;

-- 3. Demo logins: each demo email has exactly one active membership, in the demo tenant, with its starter group.
select u.email, t.slug, m.status, string_agg(g.template_code, ', ') as groups
from auth.users u
join public.tenant_membership m on m.user_id = u.id
join public.tenant t on t.id = m.tenant_id
left join public.user_group_assignment a on a.tenant_id = m.tenant_id and a.user_id = u.id and a.deleted_at is null
left join public.security_group g on g.id = a.security_group_id
where u.email like 'bhavsar.krunal.h+demo-%@gmail.com' and m.status = 'active'
group by u.email, t.slug, m.status order by u.email;

-- 4. Tickets (12.14) per demo copy, the retired ones too. Each run makes the same numbers, so a re-run makes no doubles.
-- last_no must equal tickets. alerts and ticket_emails stay 0 until somebody works with the tickets. Service and cover
-- alerts are in other_alerts.
select t.slug,
  (select count(*) from public.assignment_group x where x.tenant_id = t.id) as groups,
  (select count(*) from public.assignment_group_member x where x.tenant_id = t.id) as group_people,
  (select count(*) from public.ticket_rule x where x.tenant_id = t.id) as rules,
  (select count(*) from public.ticket x where x.tenant_id = t.id) as tickets,
  (select last_no from private.ticket_counter x where x.tenant_id = t.id) as last_no,
  (select count(*) from public.ticket_event x where x.tenant_id = t.id) as timeline,
  (select count(*) from public.service_record x where x.tenant_id = t.id and x.ticket_id is not null) as ticket_records,
  (select count(*) from public.notification x where x.tenant_id = t.id and x.domain = 'ticket') as ticket_alerts,
  (select count(*) from private.ticket_email x where x.tenant_id = t.id) as ticket_emails,
  (select count(*) from public.notification x where x.tenant_id = t.id and x.domain <> 'ticket') as other_alerts,
  (select count(*) from private.notification_email x where x.tenant_id = t.id) as summary_emails
from public.tenant t where t.slug ~ '^demo-manufacturing(-r[0-9]{14})?$' order by t.slug;

-- 5. The live demo tenant's tickets by type and status, with late ones (respond, fix).
select k.ticket_type, k.status, count(*),
  count(*) filter (where k.respond_by < coalesce(k.responded_at, now()) and k.status <> 'cancelled') as late_respond,
  count(*) filter (where k.fix_by < coalesce(k.finished_at, k.held_at, now()) and k.status <> 'cancelled') as late_fix
from public.ticket k where k.tenant_id = (select id from public.tenant where slug = 'demo-manufacturing')
group by 1, 2 order by 1, 2;

-- 6. Must return no row: a ticket that does not fit its own timeline, service, service record or group.
select k.ticket_no, k.status, p.problem
from public.ticket k
left join public.service_record r on r.tenant_id = k.tenant_id and r.ticket_id = k.id and r.deleted_at is null
left join public.obligation o on o.tenant_id = k.tenant_id and o.id = k.obligation_id
cross join lateral (values
  ('a step is in the future, or before the ticket was opened', exists (select 1 from public.ticket_event e
     where e.tenant_id = k.tenant_id and e.ticket_id = k.id and (e.created_at > now() or e.created_at < k.created_at))),
  ('done without a service record, or a record without done', (k.status = 'done') <> (r.id is not null)),
  ('service record on another asset, service or day', r.id is not null and (r.asset_id <> k.asset_id or r.obligation_id is distinct from k.obligation_id
     or r.done_on <> (k.finished_at at time zone 'Asia/Kolkata')::date)),
  ('open planned ticket with another due date than its service', k.status not in ('done', 'cancelled') and o.next_due_date <> k.obligation_due_date),
  ('assignee is not in the group', k.assignee_user_id is not null and not exists (select 1 from public.assignment_group_member m
     where m.tenant_id = k.tenant_id and m.assignment_group_id = k.assignment_group_id and m.user_id = k.assignee_user_id and m.deleted_at is null)),
  ('late mark does not fit the finish time', k.status = 'done' and (k.fix_missed_at is not null) <> (k.finished_at > k.fix_by))
) p (problem, found)
where k.tenant_id = (select id from public.tenant where slug = 'demo-manufacturing') and p.found;
