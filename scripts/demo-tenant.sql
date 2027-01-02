-- Story 5.6: the demo tenant "Demo Manufacturing Pvt Ltd" (slug demo-manufacturing). Not a migration, not shipped.
-- Design and owner decisions B1 to B7: docs/data-model-goal5.md §15.2 (accepted 1 Nov 2026).
-- Run as postgres: staging via Supabase MCP execute_sql or psql (the 1.6b way); locally
--   docker exec -i supabase_db_assetly psql -U postgres < scripts/demo-tenant.sql
-- One DO block, so it is all or nothing. Each run retires the previous demo copy (renamed, suspended,
-- memberships disabled; the audit log is append-only, so nothing is deleted) and builds a fresh one.
-- Guards: only the tenant with the demo slug AND the demo name is touched; it stops if a demo email is a
-- member of any non-demo tenant. Auth users are never created here and no password is handled: the owner
-- adds them in the dashboard (auto-confirm); a missing one gives a NOTICE and is skipped (B5).
-- Data is deterministic (no random()), dates are relative to the tenant's today.
-- Story 12.14 adds assignment groups, ticket rules, SLA hours and 18 tickets (docs/data-model-goal12.md, leans L85 on):
--   A run tells nobody and sends no email: the tickets are written without the ticket.<kind> events that the actions send,
--   their late marks are set, so the ticket job leaves them alone, and the service alerts of the new copy are marked handled.
--   Automatic tickets stay off, and there are no photos and no vendor emails. A ticket raised later alerts as usual.
--   A re-run takes out of view what was made by hand in the demo company, its AI add-on and its API keys.
do $$
declare
  c_slug   constant text := 'demo-manufacturing';
  c_name   constant text := 'Demo Manufacturing Pvt Ltd';
  c_retired constant text := '^demo-manufacturing-r[0-9]{14}$';
  c_users  constant text[][] := array[
    ['bhavsar.krunal.h+demo-admin@gmail.com',   'tenant_admin'],
    ['bhavsar.krunal.h+demo-manager@gmail.com', 'plant_manager'],
    ['bhavsar.krunal.h+demo-planner@gmail.com', 'planner'],
    ['bhavsar.krunal.h+demo-tech@gmail.com',    'technician'],
    ['bhavsar.krunal.h+demo-auditor@gmail.com', 'auditor']];
  v_email  text;
  v_bad    text;
  v_old    uuid;
  v_oldname text;
  v_stamp  timestamptz := clock_timestamp();
  v_tid    uuid;
  v_today  date := (now() at time zone 'Asia/Kolkata')::date;
  v_uid    uuid;
  v_gid    uuid;
  v_tech   uuid;
  v_who    jsonb := '{}';  -- starter group code to demo user, only those that exist
  v_n      int;
  v_set    uuid[];
  i        int;
begin
  -- Guard 1: no demo email may already reach a real tenant (a typo must not give a real user demo access).
  select string_agg(u.email || ' in ' || t.name, ', ') into v_bad
  from auth.users u
  join public.tenant_membership m on m.user_id = u.id and m.deleted_at is null
  join public.tenant t on t.id = m.tenant_id
  where lower(u.email) in (select lower(c_users[k][1]) from generate_subscripts(c_users, 1) k)
    and t.slug <> c_slug and t.slug !~ c_retired;
  if v_bad is not null then
    raise exception 'Stopped: demo users belong to a non-demo tenant: %', v_bad;
  end if;

  -- Guard 2: the slug must hold the demo tenant, by name, before it is retired.
  select id, name into v_old, v_oldname from public.tenant where slug = c_slug;
  if v_old is not null and v_oldname <> c_name then
    raise exception 'Stopped: tenant % is "%", not "%". This script only touches the demo tenant.', c_slug, v_oldname, c_name;
  end if;

  -- Reset (B3): retire the old copy.
  if v_old is not null then
    update public.tenant
    set name = 'Demo Manufacturing (retired ' || to_char(v_stamp at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS') || ')',
        slug = c_slug || '-r' || to_char(v_stamp at time zone 'UTC', 'YYYYMMDDHH24MISS'),
        status = 'suspended'
    where id = v_old;
    update public.tenant_membership set status = 'disabled' where tenant_id = v_old and status = 'active';
    raise notice 'Retired the previous demo tenant %', v_old;
  end if;

  -- Tenant, starter groups, statuses (5 defaults come from the tenant trigger).
  insert into public.tenant (name, slug, currency_code, locale, time_zone, date_format, fiscal_year_start_month, asset_tag_pattern)
  values (c_name, c_slug, 'INR', 'en-IN', 'Asia/Kolkata', 'dd-MM-yyyy', 4, '{LOC}-{CAT}-{SEQ:4}')
  returning id into v_tid;
  perform private.seed_starter_groups(v_tid);
  insert into public.asset_status (tenant_id, code, label, system_status, tone) values
    (v_tid, 'standby',      'Standby',      'in_stock',          'neutral'),
    (v_tid, 'under_repair', 'Under repair', 'under_maintenance', 'warn');

  -- Demo users (B4, B5): link existing auth users only.
  for i in 1 .. array_length(c_users, 1) loop
    v_email := c_users[i][1];
    select id into v_uid from auth.users where lower(email) = lower(v_email);
    if v_uid is null then
      raise notice 'Skipped %: no auth user. Add it in the dashboard (auto-confirm), then run again.', v_email;
      continue;
    end if;
    select id into v_gid from public.security_group where tenant_id = v_tid and template_code = 'starter.' || c_users[i][2];
    insert into public.user_profile (id, display_name, email)
    values (v_uid, split_part(v_email, '@', 1), v_email)
    on conflict (id) do nothing;
    insert into public.tenant_membership (tenant_id, user_id) values (v_tid, v_uid);
    insert into public.user_group_assignment (tenant_id, user_id, security_group_id) values (v_tid, v_uid, v_gid);
    v_who := v_who || jsonb_build_object(c_users[i][2], v_uid);
  end loop;
  v_tech := (v_who ->> 'technician')::uuid;

  -- Locations: 3 plants (codes feed {LOC} in tags), shops, bays and stores. 14 nodes.
  insert into public.location (tenant_id, name, code, location_type) values
    (v_tid, 'Plant 1 · Pune (Chakan)',      'PUN', 'Plant'),
    (v_tid, 'Plant 2 · Nashik (Satpur)',    'NSK', 'Plant'),
    (v_tid, 'Plant 3 · Aurangabad (Waluj)', 'AUR', 'Plant');
  insert into public.location (tenant_id, parent_id, name, location_type)
  select v_tid, p.id, c.name, c.type
  from (values ('PUN', 'Machine Shop', 'Shop'), ('PUN', 'Utility Bay', 'Bay'), ('PUN', 'Quality Lab', 'Lab'), ('PUN', 'Stores', 'Store'),
               ('NSK', 'Press Shop', 'Shop'), ('NSK', 'Paint Shop', 'Shop'), ('NSK', 'Utility Bay', 'Bay'), ('NSK', 'Stores', 'Store'),
               ('AUR', 'Assembly Line', 'Shop'), ('AUR', 'Utility Bay', 'Bay'), ('AUR', 'Stores', 'Store')) c (plant, name, type)
  join public.location p on p.tenant_id = v_tid and p.code = c.plant;

  -- Vendors: 8, with roles, GSTIN as the optional custom field (vendor_tax_ids), a primary contact each.
  insert into public.field_definition (tenant_id, entity, key, label, type, security_domain_id, pattern)
  select v_tid, 'vendor', 'gstin', 'GSTIN', 'text', d.id, '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][0-9A-Z]Z[0-9A-Z]$'
  from public.security_domain d where d.code = 'vendor_tax_ids';
  insert into public.vendor (tenant_id, name, code, roles, phone, email, address, custom_values)
  select v_tid, v.name, v.code, v.roles, v.phone, v.email, v.address,
         case when v.gstin is null then '{}'::jsonb else jsonb_build_object('gstin', v.gstin) end
  from (values
    ('Deccan Machine Tools Pvt Ltd',       'DMT', '{oem}'::text[],       '+91 20 2712 4400', 'service@deccanmt.example',   'MIDC Bhosari, Pune',       '27AADCD4821K1Z3'),
    ('Sahyadri Compressors & Boilers Ltd', 'SCB', '{oem,om}',            '+91 20 2565 1180', 'care@sahyadricb.example',    'Hadapsar, Pune',           '27AAECS7310M1Z8'),
    ('Godavari Power Systems',             'GPS', '{oem,om}',            '+91 253 235 9020', 'amc@godavaripower.example',  'Ambad MIDC, Nashik',       '27AAFFG2205P1ZQ'),
    ('Polar HVAC Services',                'PHS', '{om}',                '+91 98220 41736',  'desk@polarhvac.example',     'Wakad, Pune',              null),
    ('Shree Ganesh Engineering Works',     'SGE', '{om}',                '+91 98500 22914',  'works@sgew.example',     'Chakan MIDC, Pune',        '27ABHPG6634E1ZK'),
    ('Precision Metrology Labs',           'PML', '{om}',                '+91 240 255 7012', 'calib@pmlabs.example',       'Chikalthana, Aurangabad',  '27AAKCP9047H1Z2'),
    ('Konkan Cranes & Forklifts',          'KCF', '{oem,om}',            '+91 22 2778 6650', 'support@konkancf.example',   'Turbhe MIDC, Navi Mumbai', '27AACCK5518R1ZB'),
    ('Western India Industrial Supplies',  'WIS', '{supplier}',          '+91 20 2444 3091', 'orders@wiis.example',        'Bhawani Peth, Pune',       null)
  ) v (name, code, roles, phone, email, address, gstin);
  insert into public.vendor_contact (tenant_id, vendor_id, name, title, phone, email, is_primary)
  select v_tid, v.id, c.name, c.title, c.phone, c.email, true
  from (values ('DMT', 'Rahul Kulkarni', 'Service Manager',  '+91 98230 11872', 'rahul.k@deccanmt.example'),
               ('SCB', 'Sneha Patil',    'Key Accounts',     '+91 98221 50431', 'sneha.p@sahyadricb.example'),
               ('GPS', 'Amit Deshmukh',  'AMC Coordinator',  '+91 98902 66310', 'amit.d@godavaripower.example'),
               ('PHS', 'Imran Shaikh',   'Site Supervisor',  '+91 98220 41736', 'imran@polarhvac.example'),
               ('SGE', 'Ganesh Jadhav',  'Proprietor',       '+91 98500 22914', 'works@sgew.example'),
               ('PML', 'Priya Joshi',    'Lab In-charge',    '+91 94220 70815', 'priya.j@pmlabs.example'),
               ('KCF', 'Sanjay Naik',    'Service Engineer', '+91 98670 33528', 'sanjay.n@konkancf.example'),
               ('WIS', 'Meera Shah',     'Sales',            '+91 98810 47291', 'meera@wiis.example')) c (code, name, title, phone, email)
  join public.vendor v on v.tenant_id = v_tid and v.code = c.code;

  -- Categories: 7 groups, 14 leaves with warranty term, default obligations and vendor tags.
  insert into public.asset_category (tenant_id, name, code) values
    (v_tid, 'Machine tools', 'MT'), (v_tid, 'Utilities', 'UT'), (v_tid, 'HVAC', 'HV'),
    (v_tid, 'Material handling', 'MH'), (v_tid, 'Electrical', 'EL'), (v_tid, 'Quality lab', 'QL'), (v_tid, 'IT', 'ITG');

  create temp table demo_leaf (ord int, grp text, name text, code text, asset_name text, n int, months smallint,
    oem text, om text, crit text, maker text, model text, value numeric, obligations jsonb) on commit drop;
  insert into demo_leaf values
    (1,  'MT',  'CNC lathe',    'CNC', 'CNC Turning Centre',          20, 24, 'DMT', 'SGE', 'A', 'Deccan Machine Tools',   'DT-250',  2800000,
     '[{"name":"Quarterly PM service","obligation_type":"service","interval_count":3,"interval_unit":"month","anchor":"completion"},
       {"name":"Half-yearly spindle check","obligation_type":"service","interval_count":6,"interval_unit":"month","anchor":"completion"},
       {"name":"Annual geometry inspection","obligation_type":"inspection","interval_count":1,"interval_unit":"year","anchor":"fixed"}]'),
    (2,  'MT',  'VMC',          'VMC', 'Vertical Machining Centre',   12, 24, 'DMT', 'SGE', 'A', 'Deccan Machine Tools',   'VM-850',  4200000,
     '[{"name":"Quarterly PM service","obligation_type":"service","interval_count":3,"interval_unit":"month","anchor":"completion"},
       {"name":"Half-yearly spindle check","obligation_type":"service","interval_count":6,"interval_unit":"month","anchor":"completion"},
       {"name":"Annual geometry inspection","obligation_type":"inspection","interval_count":1,"interval_unit":"year","anchor":"fixed"}]'),
    (3,  'UT',  'Air compressor', 'CMP', 'Screw Air Compressor',      9, 12, 'SCB', 'SCB', 'B', 'Sahyadri Compressors',   'SC-37',    650000,
     '[{"name":"Quarterly service","obligation_type":"service","interval_count":3,"interval_unit":"month","anchor":"completion"},
       {"name":"Annual pressure vessel inspection","obligation_type":"inspection","interval_count":1,"interval_unit":"year","anchor":"fixed"}]'),
    (4,  'UT',  'DG set',       'DG',  'DG Set 500 kVA',               4, 12, 'GPS', 'GPS', 'A', 'Godavari Power Systems', 'GP-500',  3500000,
     '[{"name":"Quarterly service","obligation_type":"service","interval_count":3,"interval_unit":"month","anchor":"completion"},
       {"name":"Annual load bank test","obligation_type":"inspection","interval_count":1,"interval_unit":"year","anchor":"fixed"}]'),
    (5,  'UT',  'Boiler',       'BLR', 'Steam Boiler 2 TPH',           3, 12, 'SCB', 'SCB', 'A', 'Sahyadri Boilers',       'SB-2T',   2200000,
     '[{"name":"Half-yearly service","obligation_type":"service","interval_count":6,"interval_unit":"month","anchor":"completion"},
       {"name":"Annual boiler inspection (statutory)","obligation_type":"inspection","interval_count":1,"interval_unit":"year","anchor":"fixed"}]'),
    (6,  'HV',  'Chiller',      'CHL', 'Water-cooled Chiller',         6, 12, null,  'PHS', 'B', 'Polar Climate',          'WC-120',  1800000,
     '[{"name":"Quarterly service","obligation_type":"service","interval_count":3,"interval_unit":"month","anchor":"completion"},
       {"name":"Half-yearly condenser cleaning","obligation_type":"service","interval_count":6,"interval_unit":"month","anchor":"completion"}]'),
    (7,  'HV',  'AHU',          'AHU', 'Air Handling Unit',           12, 12, null,  'PHS', 'B', 'Polar Climate',          'AH-20',    350000,
     '[{"name":"Quarterly filter service","obligation_type":"service","interval_count":3,"interval_unit":"month","anchor":"completion"},
       {"name":"Half-yearly belt and bearing check","obligation_type":"service","interval_count":6,"interval_unit":"month","anchor":"completion"}]'),
    (8,  'MH',  'Forklift',     'FLT', 'Forklift 3T',                  9, 12, 'KCF', 'KCF', 'B', 'Konkan Forklifts',       'KF-30D',  1400000,
     '[{"name":"Quarterly service","obligation_type":"service","interval_count":3,"interval_unit":"month","anchor":"completion"},
       {"name":"Annual load test","obligation_type":"inspection","interval_count":1,"interval_unit":"year","anchor":"fixed"}]'),
    (9,  'MH',  'EOT crane',    'EOT', 'EOT Crane 10T',                6, 24, 'KCF', 'KCF', 'A', 'Konkan Cranes',          'KC-10',   2600000,
     '[{"name":"Half-yearly service","obligation_type":"service","interval_count":6,"interval_unit":"month","anchor":"completion"},
       {"name":"Annual statutory inspection","obligation_type":"inspection","interval_count":1,"interval_unit":"year","anchor":"fixed"}]'),
    (10, 'EL',  'Transformer',  'TRF', 'Transformer 1000 kVA',         4, 36, 'GPS', 'GPS', 'A', 'Godavari Power Systems', 'GT-1000', 2400000,
     '[{"name":"Annual oil test","obligation_type":"service","interval_count":1,"interval_unit":"year","anchor":"fixed"},
       {"name":"Half-yearly inspection","obligation_type":"inspection","interval_count":6,"interval_unit":"month","anchor":"completion"}]'),
    (11, 'EL',  'Panel',        'PNL', 'LT Distribution Panel',       15, 12, 'GPS', 'SGE', 'B', 'Godavari Power Systems', 'LT-800',   480000,
     '[{"name":"Half-yearly thermography","obligation_type":"inspection","interval_count":6,"interval_unit":"month","anchor":"completion"},
       {"name":"Annual maintenance","obligation_type":"service","interval_count":1,"interval_unit":"year","anchor":"completion"}]'),
    (12, 'QL',  'CMM',          'CMM', 'Coordinate Measuring Machine', 3, 12, null,  'PML', 'A', 'Metrix',                 'CM-564',  3200000,
     '[{"name":"Annual calibration","obligation_type":"calibration","interval_count":1,"interval_unit":"year","anchor":"fixed"},
       {"name":"Half-yearly service","obligation_type":"service","interval_count":6,"interval_unit":"month","anchor":"completion"}]'),
    (13, 'QL',  'Gauges',       'GAU', 'Gauge Set',                   25, 12, null,  'PML', 'C', 'Mitron',                 'GS-150',    25000,
     '[{"name":"Annual calibration","obligation_type":"calibration","interval_count":1,"interval_unit":"year","anchor":"fixed"}]'),
    (14, 'ITG', 'IT equipment', 'IT',  'Workstation',                 22, 36, null,  null,  'C', 'Infotech',               'WS-5',      85000,
     '[{"name":"Annual preventive maintenance","obligation_type":"service","interval_count":1,"interval_unit":"year","anchor":"completion"}]');

  insert into public.asset_category (tenant_id, parent_id, name, code, default_warranty_months, default_obligations,
                                     oem_vendor_ids, om_vendor_ids)
  select v_tid, g.id, l.name, l.code, l.months, l.obligations,
         array_remove(array[(select v.id from public.vendor v where v.tenant_id = v_tid and v.code = l.oem)], null),
         array_remove(array[(select v.id from public.vendor v where v.tenant_id = v_tid and v.code = l.om)], null)
  from demo_leaf l
  join public.asset_category g on g.tenant_id = v_tid and g.code = l.grp
  order by l.ord;

  -- Tenant statuses on two categories (and their children): Standby and Under repair come first.
  select array_agg(s.id order by array_position(array['active', 'standby', 'in_stock', 'under_repair', 'under_maintenance',
                                                      'inactive', 'disposed'], s.code))
  into v_set from public.asset_status s where s.tenant_id = v_tid;
  update public.asset_category set status_ids = v_set where tenant_id = v_tid and code in ('UT', 'MH');

  -- Assets: 150. i drives every choice, so two runs give the same counts.
  create temp table demo_asset (i int, id uuid, cov_id uuid, leaf text, grp text, months smallint, status text,
    purchase_date date, location_id uuid, skip_cover boolean) on commit drop;
  insert into demo_asset
  select x.i, gen_random_uuid(), gen_random_uuid(), x.code, x.grp, x.months, x.status, x.purchase_date, loc.id,
         x.i % 5 = 0  -- about 20% never covered
  from (
    select s.*,
           case when (s.i * 37) % 100 < 75 then 'active' when (s.i * 37) % 100 < 83 then 'under_maintenance'
                when (s.i * 37) % 100 < 91 then 'in_stock' when (s.i * 37) % 100 < 96 then 'inactive' else 'disposed' end as status,
           -- About 10 bought so their warranty ends within the 60-day window; the rest up to about 5 years ago.
           case when s.i % 15 = 1 then (v_today + 5 + s.i % 50 - make_interval(months => s.months))::date
                else v_today - (60 + (s.i * 53) % 1700) end as purchase_date,
           (array['PUN', 'NSK', 'AUR'])[s.k % 3 + 1] as plant
    from (select l.*, k, row_number() over (order by l.ord, k)::int as i from demo_leaf l cross join generate_series(1, l.n) k) s
  ) x
  join public.location p on p.tenant_id = v_tid and p.code = x.plant
  join lateral (
    select coalesce(
      (select c.id from public.location c where c.tenant_id = v_tid and c.parent_id = p.id
       and c.name = case when x.status = 'in_stock' then 'Stores'
                         when x.grp in ('UT', 'HV', 'EL') then 'Utility Bay'
                         when x.grp = 'QL' and x.plant = 'PUN' then 'Quality Lab'
                         when x.grp = 'ITG' then null
                         when x.plant = 'PUN' then 'Machine Shop'
                         when x.plant = 'NSK' then case when x.grp = 'MH' then 'Paint Shop' else 'Press Shop' end
                         else 'Assembly Line' end),
      p.id) as id
  ) loc on true;

  insert into public.asset (id, tenant_id, name, category_id, location_id, status, status_reason, status_changed_at,
                            criticality, serial_number, manufacturer, model, purchase_date, purchase_value, purchase_currency,
                            in_service_date, oem_vendor_id, om_vendor_id)
  select a.id, v_tid, l.asset_name || ' ' || lpad(row_number() over (partition by l.code order by a.i)::text, 2, '0'),
         c.id, a.location_id, a.status,
         case a.status when 'under_maintenance' then 'Breakdown, waiting for spares' when 'inactive' then 'Idle, no orders on this line'
                       when 'disposed' then 'Scrapped after condition survey' end,
         case when a.status <> 'active' then now() - make_interval(days => a.i % 20) end,
         l.crit, l.code || '-' || to_char(a.purchase_date, 'YYMM') || '-' || lpad(a.i::text, 4, '0'), l.maker, l.model,
         a.purchase_date, l.value * (1 + (a.i % 5) * 0.05), 'INR',
         case when a.status <> 'in_stock' then a.purchase_date + 7 end,
         (select v.id from public.vendor v where v.tenant_id = v_tid and v.code = l.oem),
         (select v.id from public.vendor v where v.tenant_id = v_tid and v.code = l.om)
  from demo_asset a
  join demo_leaf l on l.code = a.leaf
  join public.asset_category c on c.tenant_id = v_tid and c.code = a.leaf
  order by a.i;

  -- Coverage: a warranty per covered asset from the category term (OEM, else the supplier), then 4 AMCs.
  insert into public.coverage (id, tenant_id, coverage_type, vendor_id, reference, start_date, end_date)
  select a.cov_id, v_tid, 'warranty', v.id, 'WTY-' || x.tag, a.purchase_date,
         (a.purchase_date + make_interval(months => a.months))::date - 1
  from demo_asset a
  join public.asset x on x.tenant_id = v_tid and x.id = a.id
  join demo_leaf l on l.code = a.leaf
  join public.vendor v on v.tenant_id = v_tid and v.code = coalesce(l.oem, 'WIS')
  where not a.skip_cover;
  insert into public.coverage_asset (tenant_id, coverage_id, asset_id)
  select v_tid, a.cov_id, a.id from demo_asset a where not a.skip_cover;

  insert into public.coverage (tenant_id, coverage_type, vendor_id, reference, start_date, end_date, contract_value, contract_currency, notes)
  select v_tid, 'amc', v.id, m.ref, m.end_date - 364, m.end_date, m.value, 'INR', m.notes
  from (values ('PHS', 'AMC/PHS/HVAC',   v_today + 20,  540000, 'Comprehensive chiller AMC, all plants. Renewal quote awaited.'),
               ('SCB', 'AMC/SCB/UTIL',   v_today - 15,  380000, 'Compressor and boiler AMC. Lapsed, renewal under negotiation.'),
               ('GPS', 'AMC/GPS/POWER',  v_today + 200, 720000, 'DG, transformer and LT panel AMC.'),
               ('WIS', 'AMC/WIS/IT',     v_today + 300, 260000, 'IT hardware AMC, on-site next business day.')) m (vendor, ref, end_date, value, notes)
  join public.vendor v on v.tenant_id = v_tid and v.code = m.vendor;
  insert into public.coverage_asset (tenant_id, coverage_id, asset_id)
  select v_tid, c.id, a.id
  from demo_asset a
  join public.coverage c on c.tenant_id = v_tid and c.reference = case
    when a.leaf = 'CHL' then 'AMC/PHS/HVAC' when a.leaf in ('CMP', 'BLR') then 'AMC/SCB/UTIL'
    when a.leaf in ('DG', 'TRF', 'PNL') then 'AMC/GPS/POWER' when a.grp = 'ITG' then 'AMC/WIS/IT' end
  where not a.skip_cover;

  -- Obligations came from the category defaults (copy trigger). Set dates so about 10% are overdue, 10% due
  -- soon, the rest scheduled: next due N, last done N - step, first due N - step x records (so fixed anchors
  -- stay on their slots). The rule trigger recomputes next_due_date from these.
  create temp table demo_obl on commit drop as
  select o.id, o.asset_id, o.obligation_type, a.om_vendor_id, a.in_service_date,
         private.obligation_step(o.interval_count, o.interval_unit) as step,
         row_number() over (order by a.tag, o.name)::int as j
  from public.obligation o join public.asset a on a.tenant_id = o.tenant_id and a.id = o.asset_id
  where o.tenant_id = v_tid;
  alter table demo_obl add column n date, add column cnt int;
  update demo_obl set cnt = 2 + j % 2,
    n = case j % 10 when 0 then v_today - (3 + j % 40)
                    when 1 then v_today + 2 + j % 25
                    else v_today + 31 + (j * 17) % greatest((extract(epoch from step) / 86400)::int - 31, 1) end;
  update public.obligation o set first_due_date = (d.n - d.step * d.cnt)::date, last_done_date = (d.n - d.step)::date
  from demo_obl d where o.tenant_id = v_tid and o.id = d.id;

  -- Service history: complete_obligation's record write, 1 to 3 per obligation (the latest always, older ones
  -- within the last 12 months). A vendor or the demo technician did it; outcomes on inspections and calibrations.
  insert into public.service_record (tenant_id, obligation_id, asset_id, done_on, done_by_user_id, vendor_id, outcome,
                                     certificate_expiry, notes, cost_amount, cost_currency, advanced, prev_last_done_date)
  select v_tid, d.id, d.asset_id, r.done_on,
         case when v_tech is not null and (d.j + r.r) % 3 = 0 then v_tech end,
         case when d.obligation_type = 'calibration' then (select v.id from public.vendor v where v.tenant_id = v_tid and v.code = 'PML')
              when v_tech is null or (d.j + r.r) % 3 <> 0 then d.om_vendor_id end,
         case when d.obligation_type in ('inspection', 'calibration') then case when (d.j + r.r) % 9 = 0 then 'fail' else 'pass' end end,
         case when d.obligation_type in ('inspection', 'calibration') and (d.j + r.r) % 9 <> 0 then r.done_on + 365 end,
         case when d.obligation_type in ('inspection', 'calibration') and (d.j + r.r) % 9 = 0 then 'Failed: adjusted and retest booked'
              when (d.j + r.r) % 5 = 0 then 'Issues found: worn belt and seal replaced'
              else 'Done as per checklist' end,
         case when (d.j + r.r) % 3 = 0 then 2500 + (d.j * 137 % 20) * 500 end,
         case when (d.j + r.r) % 3 = 0 then 'INR' end,
         true,
         case when r.r < d.cnt then (d.n - d.step * (r.r + 1))::date end
  from demo_obl d
  cross join lateral (select g as r, (d.n - d.step * g)::date as done_on from generate_series(1, d.cnt) g) r
  where r.r = 1 or r.done_on >= greatest(v_today - 365, coalesce(d.in_service_date, v_today - 365));

  -- Stored states now, not after the 15-minute jobs.
  perform private.refresh_coverage_state(array(select id from public.asset where tenant_id = v_tid));
  perform private.refresh_obligation_state(array(select id from public.obligation where tenant_id = v_tid));

  -- ------------------------------------------------------------ Tickets (12.14)
  -- Groups. A missing lead is replaced by the admin, so that somebody can assign; a missing backup or member is left out.
  insert into public.assignment_group (tenant_id, name) values
    (v_tid, 'Pune mechanical'), (v_tid, 'Pune electrical'), (v_tid, 'Plant maintenance'), (v_tid, 'Calibration desk');
  insert into public.assignment_group_member (tenant_id, assignment_group_id, user_id, role)
  select v_tid, g.id, m.user_id, m.role
  from (values ('Pune mechanical',   'plant_manager', 'planner',       'technician'),
               ('Pune electrical',   'planner',       'technician',    'plant_manager'),
               ('Plant maintenance', 'planner',       'plant_manager', 'technician'),
               ('Calibration desk',  'plant_manager', 'technician',    'planner')) c (name, lead, backup, member)
  join public.assignment_group g on g.tenant_id = v_tid and g.name = c.name
  cross join lateral (values (coalesce(v_who ->> c.lead, v_who ->> 'tenant_admin')::uuid, 'lead'),
                             ((v_who ->> c.backup)::uuid, 'backup'), ((v_who ->> c.member)::uuid, 'member')) m (user_id, role)
  where m.user_id is not null;

  -- Rules, top to bottom. No rule takes planned work on the Pune compressors: that is the rule to write in the demo
  -- ("For compressors in Pune, open a ticket 10 days before and give it to Pune mechanical"). A new rule goes last.
  insert into public.ticket_rule (tenant_id, sort_order, ticket_type, obligation_type, category_id, location_id, lead_days, assignment_group_id)
  select v_tid, r.ord, r.type, r.service,
         (select c.id from public.asset_category c where c.tenant_id = v_tid and c.code = r.category),
         (select l.id from public.location l where l.tenant_id = v_tid and l.code = r.plant), r.days, g.id
  from (values (1, 'planned',   'calibration', null, null,  14,   'Calibration desk'),
               (2, null,        null,          'EL', 'PUN', null, 'Pune electrical'),
               (3, 'planned',   null,          'MT', 'PUN', 10,   'Pune mechanical'),
               (4, 'breakdown', null,          null, 'PUN', null, 'Pune mechanical')) r (ord, type, service, category, plant, days, grp)
  join public.assignment_group g on g.tenant_id = v_tid and g.name = r.grp;
  -- The default group and days, and the SLA hours (the defaults of the product). auto_create_from stays null: off.
  insert into public.ticket_setting (tenant_id, default_group_id, default_lead_days, respond_breakdown_hours, respond_planned_hours,
                                     respond_request_hours, fix_high_hours, fix_medium_hours, fix_low_hours)
  select v_tid, g.id, 7, 4, 24, 24, 24, 72, 168
  from public.assignment_group g where g.tenant_id = v_tid and g.name = 'Plant maintenance';

  -- The people in the tickets. Somebody else from the same groups stands in for a demo user that is missing.
  create temp table demo_person on commit drop as
  select c.code, coalesce(v_who ->> c.a, v_who ->> c.b, v_who ->> c.c, v_who ->> c.d)::uuid as user_id
  from (values ('admin',   'tenant_admin',  'plant_manager', 'planner',       'technician'),
               ('manager', 'plant_manager', 'planner',       'technician',    'tenant_admin'),
               ('planner', 'planner',       'plant_manager', 'technician',    'tenant_admin'),
               ('tech',    'technician',    'planner',       'plant_manager', 'tenant_admin')) c (code, a, b, c, d);

  -- base: what the times of a ticket's steps count from: now, today 00:00 or the service's due date 00:00.
  -- service and done_late: planned only. done_late null: the service's next due date. Else the ticket of its last
  -- completion, which was that many days after the due date.
  create temp table demo_ticket (k int, type text, base text, tag text, service text, done_late int, vendor text, cost numeric,
                                 title text, details text) on commit drop;
  insert into demo_ticket values
    (1,  'breakdown', 'now',   'PUN-CNC-0001', null, null, null, null, 'Spindle overload alarm, machine stopped', 'Alarm came twice this shift. Operator heard a grinding noise before the stop.'),
    (2,  'breakdown', 'today', 'NSK-FLT-0003', null, null, null, null, 'Forks drop slowly under load', 'Seen with a 2 tonne pallet. Small oil patch under the mast.'),
    (3,  'request',   'now',   'NSK-IT-0001',  null, null, null, null, 'Install the drawing viewer', 'Needed for the new shop drawings.'),
    (4,  'request',   'today', 'PUN-PNL-0001', null, null, null, null, 'Fit a lockable cover on the main isolator', 'Point from the last safety walk.'),
    (5,  'breakdown', 'today', 'PUN-FLT-0001', null, null, null, null, 'Horn and reverse buzzer not working', null),
    (6,  'breakdown', 'today', 'PUN-VMC-0001', null, null, null, null, 'Tool changer stuck between pockets', 'Stopped during a tool change. Door is closed and the area is safe.'),
    (7,  'breakdown', 'today', 'NSK-CHL-0001', null, null, null, null, 'Chilled water stays above 14 degrees', 'Set point is 7 degrees. Both pumps are running.'),
    (8,  'breakdown', 'today', 'PUN-BLR-0001', null, null, null, null, 'Feed water pump trips on overload', 'Trips after about 10 minutes.'),
    (9,  'breakdown', 'today', 'AUR-CMP-0001', null, null, null, 4500, 'High oil temperature trip', 'Tripped three times since morning.'),
    (10, 'breakdown', 'today', 'PUN-DG-0001',  null, null, 'GPS', 18500, 'DG set does not start on mains failure', 'Found during the weekly test.'),
    (11, 'request',   'today', 'PUN-CMP-0003', null, null, null, null, 'Isolator switch is loose', null),
    (12, 'request',   'today', 'PUN-IT-0001',  null, null, null, null, 'Screen flickers', null),
    (13, 'planned',   'now',   'PUN-GAU-0005', 'Annual calibration',      null, null, null, null, null),
    (14, 'planned',   'today', 'PUN-CNC-0005', 'Quarterly PM service',    null, null, null, null, null),
    (15, 'planned',   'today', 'NSK-TRF-0002', 'Annual oil test',         null, null, null, null, null),
    (16, 'planned',   'due',   'PUN-AHU-0003', 'Quarterly filter service', null, null, null, null, null),
    (17, 'planned',   'due',   'PUN-CNC-0003', 'Quarterly PM service',    0, null, 3200, null, null),
    (18, 'planned',   'due',   'PUN-CMP-0002', 'Quarterly service',       3, null, 2800, null, null);

  -- The timeline, in order. The ticket's status, people and times are worked out from it below. who null: the system.
  -- target: the person or group it went to. A fix_missed step stands just after the fix target that was missed.
  -- The note of a backup step is its reason: late means nobody took the ticket in time.
  create temp table demo_step (k int, off interval, kind text, who text, target text, note text) on commit drop;
  insert into demo_step values
    (1,  '-25 minutes',       'opened',     'tech',    null,      null),
    (2,  '-1 day +14:10',     'opened',     'tech',    null,      null),
    (2,  '-1 day +18:13',     'backup',     null,      'manager', 'late'),
    (3,  '-3 hours',          'opened',     'admin',   null,      null),
    (4,  '-2 days +10:05',    'opened',     'manager', null,      null),
    (4,  '-2 days +11:30',    'assigned',   'planner', 'tech',    null),
    (4,  '-1 day +09:40',     'commented',  'tech',    null,      'Measured the isolator. Cover can be made in our own shop.'),
    (5,  '-1 day +11:00',     'opened',     'planner', null,      null),
    (5,  '-1 day +11:20',     'assigned',   'manager', 'tech',    null),
    (5,  '-1 day +11:45',     'refused',    'tech',    null,      'I am in Nashik until tomorrow evening.'),
    (5,  '-1 day +11:45:01',  'backup',     null,      'planner', null),
    (6,  '-1 day +15:10',     'opened',     'planner', null,      null),
    (6,  '-1 day +15:25',     'assigned',   'tech',    'tech',    null),
    (6,  '-1 day +15:50',     'started',    'tech',    null,      null),
    (6,  '-1 day +17:30',     'commented',  'tech',    null,      'Arm is free again. Proximity switch on pocket 14 gives no signal.'),
    (7,  '-5 days +09:20',    'opened',     'tech',    null,      null),
    (7,  '-5 days +10:10',    'assigned',   'planner', 'tech',    null),
    (7,  '-5 days +11:00',    'started',    'tech',    null,      null),
    (7,  '-4 days +12:15',    'commented',  'tech',    null,      'Condenser cleaned, no change. Gas pressure is low, looks like a leak.'),
    (7,  '-2 days +09:23',    'fix_missed', null,      null,      null),
    (7,  '-1 day +10:30',     'commented',  'planner', null,      'It is under the chiller AMC. Please email the vendor from this ticket.'),
    (8,  '-4 days +08:40',    'opened',     'planner', null,      null),
    (8,  '-4 days +08:55',    'assigned',   'manager', 'tech',    null),
    (8,  '-4 days +09:30',    'started',    'tech',    null,      null),
    (8,  '-4 days +13:45',    'held',       'tech',    null,      'Waiting for the bearing kit, expected in 5 days.'),
    (9,  '-9 days +10:15',    'opened',     'manager', null,      null),
    (9,  '-9 days +10:40',    'assigned',   'planner', 'tech',    null),
    (9,  '-9 days +11:30',    'started',    'tech',    null,      null),
    (9,  '-8 days +12:20',    'done',       'tech',    null,      'Oil cooler was blocked. Cleaned it, changed the oil filter and ran it for 2 hours.'),
    (10, '-7 days +11:20',    'opened',     'planner', null,      null),
    (10, '-7 days +12:00',    'assigned',   'manager', 'tech',    null),
    (10, '-7 days +12:30',    'started',    'tech',    null,      null),
    (10, '-7 days +15:10',    'commented',  'tech',    null,      'Battery is fine. Control card gives no start signal, vendor called.'),
    (10, '-6 days +11:22',    'fix_missed', null,      null,      null),
    (10, '-5 days +16:30',    'done',       'tech',    null,      'Vendor replaced the control card. Three test starts were good.'),
    (11, '-6 days +09:30',    'opened',     'tech',    null,      null),
    (11, '-6 days +10:10',    'moved',      'manager', 'Pune electrical', 'This is electrical work.'),
    (11, '-6 days +11:00',    'assigned',   'planner', 'tech',    null),
    (11, '-5 days +09:15',    'started',    'tech',    null,      null),
    (11, '-5 days +10:05',    'done',       'tech',    null,      'Tightened the mounting and the terminals.'),
    (12, '-3 days +10:00',    'opened',     'admin',   null,      null),
    (12, '-3 days +10:35',    'cancelled',  'admin',   null,      'It was a loose cable. Fixed.'),
    (13, '-2 hours',          'opened',     'planner', null,      null),
    (14, '-1 day +10:00',     'opened',     'planner', null,      null),
    (14, '-1 day +10:20',     'assigned',   'manager', 'tech',    null),
    (15, '-3 days +09:50',    'opened',     'planner', null,      null),
    (15, '-3 days +10:30',    'assigned',   'planner', 'manager', null),
    (15, '-1 day +11:15',     'started',    'manager', null,      null),
    (16, '-7 days +09:10',    'opened',     'planner', null,      null),
    (16, '-7 days +12:00',    'assigned',   'planner', 'tech',    null),
    (16, '1 day +00:03',      'fix_missed', null,      null,      null),
    (16, '1 day +09:30',      'started',    'tech',    null,      null),
    (16, '1 day +16:00',      'commented',  'tech',    null,      'Two filters are out of stock. The rest are changed.'),
    (17, '-8 days +09:05',    'opened',     'planner', null,      null),
    (17, '-8 days +10:00',    'assigned',   'manager', 'tech',    null),
    (17, '09:15',             'started',    'tech',    null,      null),
    (17, '13:40',             'done',       'tech',    null,      'Done as per checklist. Way oil topped up.'),
    (18, '-7 days +09:05',    'opened',     'planner', null,      null),
    (18, '-7 days +09:45',    'assigned',   'planner', 'tech',    null),
    (18, '1 day +00:04',      'fix_missed', null,      null,      null),
    (18, '3 days +10:00',     'started',    'tech',    null,      null),
    (18, '3 days +14:20',     'done',       'tech',    null,      'Oil, oil filter and air filter changed. Late because the filters came late.');
  -- A refusal goes to somebody else, so it needs both people.
  if (select count(distinct user_id) from demo_person where code in ('tech', 'planner')) < 2 then
    delete from demo_ticket where k = 5;
  end if;

  -- Nobody who can work on a ticket: no tickets. Groups without people, rules and hours are there.
  if exists (select 1 from demo_person where user_id is null) then
    delete from demo_ticket;
    raise notice 'No demo user who can work on tickets, so no tickets. Add the users, then run again.';
  end if;

  -- match_ticket_rule picks the group, as for a real ticket; a moved ticket is in the group it went to.
  create temp table demo_open on commit drop as
  select d.*, gen_random_uuid() as id, a.id as asset_id, o.id as obligation_id, u.due, m.rule_id, m.assignment_group_id as first_group_id,
         case a.criticality when 'A' then 'high' when 'C' then 'low' else 'medium' end as priority,  -- T6
         case d.base when 'now' then now() at time zone 'Asia/Kolkata' when 'today' then v_today::timestamp else u.due::timestamp end as base_at
  from demo_ticket d
  left join public.asset a on a.tenant_id = v_tid and a.tag = d.tag
  left join public.obligation o on o.tenant_id = v_tid and o.asset_id = a.id and o.name = d.service
  cross join lateral (select case when d.done_late is null then o.next_due_date else o.last_done_date - d.done_late end as due) u
  cross join lateral private.match_ticket_rule(v_tid, d.type, a.id, o.obligation_type) m;
  create temp table demo_event on commit drop as
  select o.id as ticket_id, o.asset_id, s.kind, w.user_id as actor, p.user_id as to_user, g.id as to_group, s.note,
         (o.base_at + s.off) at time zone 'Asia/Kolkata' as at
  from demo_open o
  join demo_step s on s.k = o.k
  left join demo_person w on w.code = s.who
  left join demo_person p on p.code = s.target
  left join public.assignment_group g on g.tenant_id = v_tid and g.name = s.target;

  -- The ticket after its last step. The targets are given, so the ticket_clocks trigger keeps them. An open ticket gets
  -- its missed marks now, also before its target has passed: the job acts once per mark, so it never hands these tickets
  -- over and never alerts about them. The screens show late from the targets, not from the marks. A move, or work on
  -- hold that is resumed, clears the mark, and from then on the ticket behaves like any other.
  insert into public.ticket (id, tenant_id, ticket_no, ticket_type, asset_id, title, details, priority, status, assignment_group_id,
                             assignee_user_id, reported_by_user_id, obligation_id, obligation_due_date, started_at, finished_at,
                             held_at, cancelled_by_user_id, backup_at, respond_by, responded_at, respond_missed_at, fix_by,
                             fix_hours, fix_missed_at, created_at, created_by, updated_by)
  select o.id, v_tid, row_number() over (order by e.opened_at, o.k), o.type, o.asset_id, coalesce(o.title, o.service), o.details, o.priority,
         e.status, coalesce(e.moved_to, o.first_group_id), e.assignee, e.reporter, o.obligation_id, o.due, e.started_at, e.finished_at,
         e.held_at, e.cancelled_by, e.backup_at,
         coalesce(e.moved_at, e.opened_at) + make_interval(hours => case o.type when 'breakdown' then c.respond_breakdown_hours
           when 'planned' then c.respond_planned_hours else c.respond_request_hours end),
         e.responded_at, case when e.status = 'new' then now() else e.late_backup_at end,
         case when o.type = 'planned' then ((o.due + 1)::timestamp - interval '1 second') at time zone 'Asia/Kolkata'
              else e.opened_at + make_interval(hours => h.fix) end,
         case when o.type <> 'planned' then h.fix end,
         coalesce(e.fix_missed_at, case when e.status in ('new', 'assigned', 'in_progress') then now() end),
         e.opened_at, e.reporter, e.last_actor
  from demo_open o
  join public.ticket_setting c on c.tenant_id = v_tid
  cross join lateral (select case o.priority when 'high' then c.fix_high_hours when 'medium' then c.fix_medium_hours else c.fix_low_hours end as fix) h
  cross join lateral (
    select min(x.at) filter (where x.kind = 'opened') as opened_at,
           (array_agg(x.actor) filter (where x.kind = 'opened'))[1] as reporter,
           max(x.at) filter (where x.kind = 'moved') as moved_at,
           (array_agg(x.to_group) filter (where x.kind = 'moved'))[1] as moved_to,
           min(x.at) filter (where x.kind in ('assigned', 'backup')) as responded_at,
           (array_agg(x.to_user order by x.at desc) filter (where x.kind in ('assigned', 'backup')))[1] as assignee,
           max(x.at) filter (where x.kind = 'backup') as backup_at,
           max(x.at) filter (where x.kind = 'backup' and x.note = 'late') as late_backup_at,
           max(x.at) filter (where x.kind = 'started') as started_at,
           max(x.at) filter (where x.kind = 'held') as held_at,
           max(x.at) filter (where x.kind = 'done') as finished_at,
           max(x.at) filter (where x.kind = 'fix_missed') as fix_missed_at,
           (array_agg(x.actor) filter (where x.kind = 'cancelled'))[1] as cancelled_by,
           (array_agg(x.actor order by x.at desc))[1] as last_actor,
           (array_agg(case x.kind when 'opened' then 'new' when 'moved' then 'new' when 'backup' then 'assigned' when 'started' then 'in_progress'
                                  when 'held' then 'on_hold' else x.kind end order by x.at desc)
              filter (where x.kind in ('opened', 'moved', 'assigned', 'backup', 'started', 'held', 'done', 'cancelled')))[1] as status
    from demo_event x where x.ticket_id = o.id) e;
  get diagnostics v_n = row_count;
  -- The trigger compares a finished ticket with the clock of today. These were finished in time.
  update public.ticket set fix_missed_at = null where tenant_id = v_tid and status = 'done' and finished_at <= fix_by;
  -- The next real ticket gets the next number.
  if v_n > 0 then
    insert into private.ticket_counter (tenant_id, last_no) values (v_tid, v_n);
  end if;

  -- Service records as finish_ticket leaves them: a repair adds one, planned work is linked to the completion that the
  -- history above already has, with what undo needs.
  insert into public.service_record (tenant_id, ticket_id, asset_id, done_on, done_by_user_id, vendor_id, notes, cost_amount, cost_currency, advanced, created_at)
  select v_tid, t.id, t.asset_id, (e.at at time zone 'Asia/Kolkata')::date, case when o.vendor is null then t.assignee_user_id end,
         (select v.id from public.vendor v where v.tenant_id = v_tid and v.code = o.vendor), e.note, o.cost,
         case when o.cost is not null then 'INR' end, false, e.at
  from demo_open o
  join public.ticket t on t.tenant_id = v_tid and t.id = o.id and t.ticket_type <> 'planned'
  join demo_event e on e.ticket_id = o.id and e.kind = 'done';
  update public.service_record r
  set ticket_id = t.id, prev_next_due_date = t.obligation_due_date, prev_rule = private.obligation_rule(b),
      done_by_user_id = t.assignee_user_id, vendor_id = null, notes = e.note, cost_amount = o.cost, cost_currency = 'INR'
  from demo_open o
  join public.ticket t on t.tenant_id = v_tid and t.id = o.id and t.ticket_type = 'planned'
  join public.obligation b on b.tenant_id = v_tid and b.id = t.obligation_id
  join demo_event e on e.ticket_id = o.id and e.kind = 'done'
  where r.tenant_id = v_tid and r.obligation_id = b.id and r.done_on = b.last_done_date;
  -- Work done late was due on an earlier day, so the completion before it was that much earlier too. Undo then gives the
  -- ticket's due date back.
  update public.service_record r
  set done_on = case when r.ticket_id is null then r.done_on - o.done_late else r.done_on end,
      prev_last_done_date = case when r.ticket_id is not null then r.prev_last_done_date - o.done_late else r.prev_last_done_date end
  from demo_open o, public.service_record l
  where o.done_late > 0 and l.tenant_id = v_tid and l.ticket_id = o.id
    and r.tenant_id = v_tid and r.obligation_id = o.obligation_id and (r.id = l.id or r.done_on = l.prev_last_done_date);

  -- The timeline, with the data each action writes. Not through log_ticket_event: that also writes the event that alerts.
  insert into public.ticket_event (tenant_id, ticket_id, asset_id, kind, actor_user_id, note, data, created_at)
  select v_tid, e.ticket_id, e.asset_id, e.kind, e.actor,
         case when e.kind = 'backup' or (e.kind = 'done' and o.type = 'planned') then null else e.note end,
         case e.kind when 'opened'   then jsonb_build_object('to', o.first_group_id, 'rule_id', o.rule_id)
                     when 'moved'    then jsonb_build_object('from', o.first_group_id, 'to', e.to_group)
                     when 'assigned' then jsonb_build_object('from', null, 'to', e.to_user)
                     when 'refused'  then jsonb_build_object('from', e.actor)
                     when 'backup'   then jsonb_strip_nulls(jsonb_build_object('to', e.to_user, 'reason', e.note))
                     when 'done'     then jsonb_build_object('service_record_id', r.id, 'done_on', r.done_on)
                     else '{}' end,
         e.at
  from demo_event e
  join demo_open o on o.id = e.ticket_id
  left join public.service_record r on r.tenant_id = v_tid and r.ticket_id = e.ticket_id
  order by e.at;

  -- Nobody is told about the demo history. Without this line the service states above give the admin, manager and planner
  -- about 90 alerts each and a summary email. Only this new tenant's events.
  update private.outbox_event set published_at = now() where tenant_id = v_tid and published_at is null;

  raise notice 'Demo tenant % ready: % assets, % obligations, % service records, % tickets',
    v_tid, (select count(*) from public.asset where tenant_id = v_tid),
    (select count(*) from public.obligation where tenant_id = v_tid),
    (select count(*) from public.service_record where tenant_id = v_tid), v_n;
end;
$$;
