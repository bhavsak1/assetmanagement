// Story 12.12: two photos to one ticket at the same moment, in two sessions. pgTAP has one session, so it is here.
// The service itself has no part in photos.
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import pg from 'pg';
import { TENANT_A } from './helpers.ts';

const connectionString = process.env.ADMIN_DATABASE_URL ?? 'postgres://postgres:postgres@127.0.0.1:54322/postgres';
const admin = new pg.Client({ connectionString });
const one = new pg.Client({ connectionString });
const two = new pg.Client({ connectionString });
const X = (n: string) => `00000000-0000-0000-0000-0000121f2${n}`;
const REPORTER = '00000000-0000-0000-0000-0000000a0006';
const ASSET = X('0a1');
let ticket = '';

async function as(c: pg.Client) {
  await c.query(`select set_config('request.jwt.claims', $1, true)`, [JSON.stringify({ sub: REPORTER, role: 'authenticated', tenant_id: TENANT_A })]);
  await c.query('set local role authenticated');
}
const addRow = (c: pg.Client, id: string) => c.query(`insert into public.ticket_attachment (id, tenant_id, ticket_id, file_name) values ($1, $2, $3, 'p.jpg')`, [id, TENANT_A, ticket]);

async function clean() {
  // The timeline is append-only and storage refuses deletes by SQL. No triggers in this one test session.
  await admin.query('set session_replication_role = replica');
  await admin.query(`delete from storage.objects where bucket_id = 'attachments' and name like '%/' || $1 || '%'`, [X('')]);
  await admin.query('delete from public.ticket_attachment where ticket_id in (select id from public.ticket where asset_id = $1)', [ASSET]);
  await admin.query(`delete from private.outbox_event where payload ->> 'asset_id' = $1 or payload #>> '{new,asset_id}' = $1 or payload #>> '{new,ticket_id}' in (select id::text from public.ticket where asset_id = $2)`, [ASSET, ASSET]);
  await admin.query(`with n as (delete from public.notification where asset_id = $1 returning ticket_email_id)
    update private.ticket_email set status = 'skipped', claimed_at = now() where id in (select ticket_email_id from n)`, [ASSET]);
  await admin.query('delete from public.ticket_event where asset_id = $1', [ASSET]);
  await admin.query('delete from public.ticket where asset_id = $1', [ASSET]);
  await admin.query('delete from public.asset where id = $1', [ASSET]);
  await admin.query('delete from public.asset_category where id = $1', [X('0c1')]);
  await admin.query('reset session_replication_role');
}

before(async () => {
  await Promise.all([admin.connect(), one.connect(), two.connect()]);
  await clean();
  await admin.query(`insert into public.asset_category (id, tenant_id, name) values ($1, $2, 'S1212 pumps')`, [X('0c1'), TENANT_A]);
  await admin.query(`insert into public.asset (id, tenant_id, name, category_id) values ($1, $2, 'S1212 pump', $3)`, [ASSET, TENANT_A, X('0c1')]);
  await one.query('begin');
  await as(one);
  ticket = (await one.query(`select public.raise_ticket($1, 'breakdown', 'S1212 two at once') as id`, [ASSET])).rows[0].id;
  await one.query('commit');
  // Eleven stored files and nine photos: room for one.
  await admin.query(
    `insert into storage.objects (bucket_id, name, owner_id, metadata)
     select 'attachments', $1 || '/ticket/' || $2 || '/' || $3 || lpad(n::text, 3, '0'), $4, '{"size": 1, "mimetype": "image/jpeg"}' from generate_series(1, 11) n`,
    [TENANT_A, ticket, X(''), REPORTER],
  );
  for (let n = 1; n <= 9; n++) await addRow(admin, X(String(n).padStart(3, '0')));
});
after(async () => {
  // one and two first: a transaction a failed test left open would hold up the clean-up.
  await Promise.all([one.end(), two.end()]);
  await clean().finally(() => admin.end());
});

test('two at once for the last place: one gets it, the other is told the ticket is full', async () => {
  for (const c of [one, two]) {
    await c.query('begin');
    await as(c);
  }
  await addRow(one, X('010'));
  // The second waits for the first: it cannot count before the first is done.
  let settled = false;
  const second = addRow(two, X('011')).then(() => 'in', (e: { code: string }) => e.code).finally(() => (settled = true));
  await new Promise((r) => setTimeout(r, 300));
  assert.equal(settled, false);
  await one.query('commit');
  assert.equal(await second, '54000');
  await two.query('rollback');
  assert.equal((await admin.query('select count(*)::int as n from public.ticket_attachment where ticket_id = $1 and deleted_at is null', [ticket])).rows[0].n, 10);
});
