-- Story 12.13: the AI feature ticket_rule (docs/data-model-goal12.md §9), a rule form filled in from a sentence.
-- OWNER REVIEW (CLAUDE.md §9): ai_begin is a security definer function. The only change from 10.1 is the line for
-- ticket_rule: it needs ticket_config.manage, the right to save a rule. The add-on, cap and rate limit checks are as
-- they were. ai_finish is not changed, so the sentence and the answer are not kept (L79).
alter table public.ai_call drop constraint ai_call_feature_check;
alter table public.ai_call add constraint ai_call_feature_check
  check (feature in ('import_map', 'import_values', 'insights', 'assist', 'check', 'ticket_rule'));

-- create or replace keeps the grants of 10.1.
create or replace function private.ai_begin(p_feature text, p_subject_id uuid, p_est_micro_usd bigint)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  v_tenant uuid := private.current_tenant_id();
  v_user   uuid := (select auth.uid());
  v_cap    bigint;
  v_spent  bigint;
  v_id     uuid;
  v_domain text;
  v_op     text;
begin
  -- The domain of each feature. A new feature adds a line here and to the table check.
  select f.d, f.o into v_domain, v_op
  from (values ('import_map', 'excel_import', 'run'), ('import_values', 'excel_import', 'review'),
               ('insights', 'insights_query', 'ask'), ('assist', 'insights_query', 'ask'),
               ('check', 'ai_usage', 'view'), ('ticket_rule', 'ticket_config', 'manage')) as f (feature, d, o)
  where f.feature = p_feature;
  if v_domain is null or v_tenant is null or v_user is null or p_est_micro_usd is null or p_est_micro_usd < 0 then
    raise exception 'ai_bad_call' using errcode = '22023';
  end if;
  if not private.has_permission(v_domain, v_op) then
    raise exception 'ai_no_right' using errcode = 'P0001';
  end if;

  -- One begin at a time per tenant, so two parallel calls cannot both slip under the cap.
  perform pg_advisory_xact_lock(hashtextextended('ai_call:' || v_tenant::text, 0));

  -- §2.4 (OQ-11 lean, D4): limit_value = monthly cap in US cents of provider cost; null = 500 ($5).
  select coalesce(e.limit_value, 500)::bigint * 10000 into v_cap
  from public.tenant_entitlement e
  where e.tenant_id = v_tenant and e.feature_code = 'ai_addon' and e.deleted_at is null
    and e.valid_from <= now() and (e.valid_to is null or e.valid_to > now())
  order by e.valid_from desc
  limit 1;
  if v_cap is null then
    raise exception 'ai_not_licensed' using errcode = 'P0001';
  end if;

  -- A started or lost row counts at its estimate, so a crash never lets spend escape the cap (§2.2).
  select coalesce(sum(coalesce(c.cost_micro_usd, c.est_micro_usd)), 0) into v_spent
  from public.ai_call c
  where c.tenant_id = v_tenant and c.created_at >= date_trunc('month', now() at time zone 'utc') at time zone 'utc';
  if v_spent + p_est_micro_usd > v_cap then
    raise exception 'ai_cap_reached' using errcode = 'P0001';
  end if;

  -- 20 calls a minute per user, like the /v1 per-key limit.
  if (select count(*) from public.ai_call c
      where c.tenant_id = v_tenant and c.user_id = v_user and c.created_at > now() - interval '1 minute') >= 20 then
    raise exception 'ai_rate_limited' using errcode = 'P0001';
  end if;

  insert into public.ai_call (tenant_id, user_id, feature, subject_id, est_micro_usd)
  values (v_tenant, v_user, p_feature, p_subject_id, p_est_micro_usd)
  returning id into v_id;
  return v_id;
end;
$$;
