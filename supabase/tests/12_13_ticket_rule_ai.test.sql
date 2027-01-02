-- Story 12.13: who may call the AI feature ticket_rule, and what is kept (docs/data-model-goal12.md §9).
-- Uses the seed: tenant A (...0a, active, ai_addon) and B (...0b, read_only, no ai_addon) with one user per starter group
-- (...<a|b>000<n>: 1 admin, 2 plant manager, 3 planner, 4 technician, 5 auditor, 6 reporter).
begin;
select plan(18);

create function pg_temp.try(p_user text, p_tenant text default 'a', p_feature text default 'ticket_rule') returns text language plpgsql as $$
begin
  perform tests.act_as(('00000000-0000-0000-0000-0000000' || p_user)::uuid, ('00000000-0000-0000-0000-00000000000' || p_tenant)::uuid);
  perform private.ai_begin(p_feature, null, 100);
  return 'ok';
exception when others then
  return sqlerrm;
end;
$$;

-- Leftover calls of a local database would count against the rate limit.
delete from public.ai_call where tenant_id = '00000000-0000-0000-0000-00000000000a';

select is(pg_temp.try('a0001'), 'ok', 'Tenant Admin may');
reset role;
select is(pg_temp.try('a0002'), 'ok', 'Plant Manager may');
reset role;
select is(pg_temp.try('a0003'), 'ai_no_right', 'Planner may not: ticket_config.view only');
reset role;
select is(pg_temp.try('a0004'), 'ai_no_right', 'Technician may not');
reset role;
select is(pg_temp.try('a0005'), 'ai_no_right', 'Auditor may not');
reset role;
select is(pg_temp.try('a0006'), 'ai_no_right', 'Reporter may not');
reset role;
select is(pg_temp.try('b0001', 'a'), 'ai_no_right', 'an admin of B with a forged claim for A may not');
reset role;
select is(pg_temp.try('b0001', 'b'), 'ai_not_licensed', 'no add-on: ai_not_licensed');
reset role;

-- The right is the rule right, not the right to ask questions, and the other features keep theirs.
select tests.grant('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a1', 'insights_query');
select is(pg_temp.try('000a1'), 'ai_no_right', 'insights_query.ask does not open ticket_rule');
select is(pg_temp.try('000a1', 'a', 'insights'), 'ok', 'insights still needs insights_query.ask only');
select is(pg_temp.try('000a1', 'a', 'assist'), 'ok', 'assist too');
select is(pg_temp.try('000a1', 'a', 'import_map'), 'ai_no_right', 'import_map still needs excel_import.run');
select is(pg_temp.try('000a1', 'a', 'check'), 'ai_no_right', 'check still needs ai_usage.view');
reset role;
select tests.grant('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a1', 'ticket_config', '{manage}');
select is(pg_temp.try('000a1'), 'ok', 'ticket_config.manage opens it');

-- The sentence and the answer are not kept (L79); the cost is.
create temp table t_call as select id from public.ai_call
where user_id = '00000000-0000-0000-0000-0000000000a1' and feature = 'ticket_rule';
select private.ai_finish((select id from t_call), 'ok', 'anthropic', 'claude-haiku-5-5', 900, 300, 0, 240, 800, null,
                         '{"input":"sentence"}', '{"group":"Pune mechanical"}');
select is((select array[status, cost_micro_usd::text, request::text, output::text] from public.ai_call where id = (select id from t_call)),
          array['ok', '240', null, null], 'finish keeps the cost and no text');

-- The function is as 10.1 left it.
reset role;
select ok((select p.prosecdef and p.proconfig @> array['search_path=""'] from pg_proc p
           where p.oid = 'private.ai_begin(text, uuid, bigint)'::regprocedure), 'ai_begin: definer, search_path empty');
select ok(not has_function_privilege('anon', 'private.ai_begin(text, uuid, bigint)', 'execute'), 'anon still cannot call it');
select ok(has_function_privilege('authenticated', 'private.ai_begin(text, uuid, bigint)', 'execute'), 'authenticated still can');

select * from finish();
rollback;
