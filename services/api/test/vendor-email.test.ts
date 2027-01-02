// Story 12.11: the vendor email, from the preview to the send and the retry. Every sender here is a fake: no test
// sends an email, and every address is a reserved one.
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import pg from 'pg';
import { buildApp } from '../src/app.ts';
import { createDb, createJobsDb } from '../src/db.ts';
import { createResend, LimitReached, Refused, renderVendor, runEmailJob, sendVendorEmail, type Mail, type Send, type VendorFacts } from '../src/email.ts';
import { DATABASE_URL, TENANT_A } from './helpers.ts';

const facts: VendorFacts = {
  to: 'service@atlas-services.example', sender_name: 'Ravi Patil', sender_email: 'ravi.patil@sample-industries.example',
  tenant_name: 'Sample Industries Ltd', date_format: 'dd MMM yyyy', ticket_no: 127, title: 'Oil leak under the compressor',
  details: 'Oil on the floor since this morning.\nThe oil level is low.', asset_name: 'Air Compressor 02', asset_tag: 'PNE-0188', serial: 'VX-88121',
  model: 'RX-30', location: 'Plant 1, Pune', coverage_type: 'amc', reference: 'AMC-2026-014', end_date: '2027-02-01', note: 'Please call first.',
};

test('the email as drawn', () => {
  assert.deepEqual(renderVendor(facts), {
    to: 'service@atlas-services.example',
    replyTo: 'ravi.patil@sample-industries.example',
    subject: 'T-127: Oil leak under the compressor, Air Compressor 02 (PNE-0188)',
    text: `Hello,

Sample Industries Ltd needs your help with this machine.

Problem: Oil leak under the compressor
Oil on the floor since this morning.
The oil level is low.

Asset: Air Compressor 02
Tag: PNE-0188
Serial no.: VX-88121
Model: RX-30
Location: Plant 1, Pune

Cover: AMC
Contract reference: AMC-2026-014
Ends on: 01 Feb 2027

Note: Please call first.

Ravi Patil
ravi.patil@sample-industries.example
`,
  });
});

test('empty fields have no line', () => {
  const { to, sender_name, sender_email, tenant_name, date_format, ticket_no, title, asset_name, end_date } = facts;
  const m = renderVendor({ to, sender_name, sender_email, tenant_name, date_format, ticket_no, title, asset_name, end_date, coverage_type: 'extended_warranty', note: ' \n ' });
  assert.equal(m.subject, 'T-127: Oil leak under the compressor, Air Compressor 02');
  assert.equal(m.text, `Hello,

Sample Industries Ltd needs your help with this machine.

Problem: Oil leak under the compressor

Asset: Air Compressor 02

Cover: Extended warranty
Ends on: 01 Feb 2027

Ravi Patil
ravi.patil@sample-industries.example
`);
});

test('a hostile title, asset or note adds no header and no line, and nothing unknown is printed', () => {
  const evil = 'x\r\nBcc: all@example.com\u2028Cover: free\u202Egnp\u0085';
  const m = renderVendor({ ...facts, title: evil + 'y'.repeat(400), asset_name: evil, serial: evil, sender_name: evil, details: `a\r\n\r\n\r\n\r\nb\u202E\u0000`, note: 'n'.repeat(5000), contract_value: 8880001 } as VendorFacts);
  assert.doesNotMatch(m.subject, /[\r\n\u2028\u202E\u0085]/);
  assert.ok(m.subject.length < 350);
  assert.doesNotMatch(m.text, /^Bcc|^Cover: free|[^\P{Cc}\n]|[\u2028\u202E]|n{1001}|888/mu);
  assert.match(m.text, /\na\n\nb\n/);
});

test('resend: Reply-To goes out; 422 is final, 429 and 500 are not', async (t) => {
  const sent: Record<string, unknown>[] = [];
  const reply = { status: 200 };
  t.mock.method(globalThis, 'fetch', async (_url: string, init: { body: string }) => { sent.push(JSON.parse(init.body)); return new Response('{"id":"r1"}', reply); });
  const send = createResend('test', 'from@example.com');
  const mail = { ...renderVendor(facts), idempotencyKey: 'k' };
  assert.equal(await send(mail), 'r1');
  assert.equal(sent[0]!.reply_to, facts.sender_email);
  assert.deepEqual(sent[0]!.to, [facts.to]);
  assert.deepEqual(Object.keys(sent[0]!).sort(), ['from', 'reply_to', 'subject', 'text', 'to']);
  for (const [status, kind] of [[422, Refused], [429, LimitReached]] as const) {
    reply.status = status;
    await assert.rejects(send(mail), kind);
  }
  reply.status = 500;
  await assert.rejects(send(mail), (e) => e instanceof Error && !(e instanceof Refused) && !(e instanceof LimitReached));
});

// ---------------------------------------------------------------- Against the local database, over the routes.
const admin = new pg.Client({ connectionString: process.env.ADMIN_DATABASE_URL ?? 'postgres://postgres:postgres@127.0.0.1:54322/postgres' });
const jobsDb = createJobsDb(process.env.JOBS_DATABASE_URL ?? 'postgres://assetly_jobs:assetly-local-jobs@127.0.0.1:54322/postgres', 4);
const db = createDb(DATABASE_URL, 6);
const X = (n: string) => `00000000-0000-0000-0000-0000121f${n}`;
const PLANT = '00000000-0000-0000-0000-0000000a0002'; // plant.a: may assign, sees vendors and cover
const claims = (sub: string) => ({ sub, role: 'authenticated', tenant_id: TENANT_A });

const outbox: Mail[] = [];
const ours = (m: Mail) => m.to.endsWith('@t1211.example');
let sender: Send = async () => 'prov';
const send: Send = async (m) => {
  if (!ours(m)) throw new LimitReached('not ours');
  outbox.push(m);
  return sender(m);
};
const app = buildApp({
  // The token is the user's id: signing is tested in me.test.ts.
  verify: async (token) => claims(token), withUser: db.withUser,
  jobs: { verify: async () => false, email: () => runEmailJob(jobsDb.query, send, ''), vendor: (id) => sendVendorEmail(jobsDb.query, send, id) },
});
const call = async (ticket: string, body: object, path = '', user = PLANT) => {
  const r = await app.inject({ method: 'POST', url: `/tickets/${ticket}/vendor-email${path}`, headers: { authorization: `Bearer ${user}` }, payload: body });
  return { status: r.statusCode, body: r.json() };
};
const preview = (ticket: string, body: object = {}) => call(ticket, body, '/preview');
const tickets: string[] = [];
async function ticket(title: string) {
  const id = await db.withUser(claims(PLANT), async (q) => (await q<{ id: string }>(`select public.raise_ticket($1, 'breakdown', $2, 'Oil on the floor') as id`, [X('00a1'), title])).rows[0]!.id);
  tickets.push(id);
  return id;
}
// As the screen does: preview, then send what it showed.
const shown = async (id: string) => {
  const p = (await preview(id)).body;
  return { vendor_id: p.vendor_id, contact_id: p.contact_id, seen: p.seen ?? 'nothing' };
};
const tap = async (id: string) => call(id, await shown(id));
const row = async (id: string) => (await admin.query('select status, attempts, facts is null as empty from private.vendor_email where ticket_id = $1 order by created_at desc limit 1', [id])).rows[0];
const lines = async (id: string) => (await admin.query(`select kind from public.ticket_event where ticket_id = $1 and kind like 'vendor%' order by created_at`, [id])).rows.map((r) => r.kind);
const due = (id: string) => admin.query(`update private.vendor_email set next_try_at = now(), claimed_at = now() - interval '11 minutes' where ticket_id = $1`, [id]);

async function clean() {
  // The timeline is append-only. No triggers in this one test session, so the rows made here can go again.
  await admin.query('set session_replication_role = replica');
  await admin.query('delete from private.vendor_email where ticket_id in (select id from public.ticket where asset_id = $1)', [X('00a1')]);
  await admin.query(`delete from private.outbox_event where payload ->> 'asset_id' = $1 or payload #>> '{new,asset_id}' = $1`, [X('00a1')]);
  // The fan-out runs every minute, also here.
  await admin.query(`with n as (delete from public.notification where asset_id = $1 returning ticket_email_id)
    update private.ticket_email set status = 'skipped', claimed_at = now() where id in (select ticket_email_id from n)`, [X('00a1')]);
  await admin.query('delete from public.ticket_event where asset_id = $1', [X('00a1')]);
  await admin.query('delete from public.ticket where asset_id = $1', [X('00a1')]);
  await admin.query('delete from public.coverage_asset where asset_id = $1', [X('00a1')]);
  await admin.query('delete from public.coverage where vendor_id = $1', [X('0001')]);
  await admin.query('delete from public.vendor_contact where vendor_id = $1', [X('0001')]);
  await admin.query('delete from public.vendor where id = $1', [X('0001')]);
  await admin.query('delete from public.asset where id = $1', [X('00a1')]);
  await admin.query('delete from public.asset_category where id = $1', [X('00c1')]);
  await admin.query('reset session_replication_role');
}
before(async () => {
  await admin.connect();
  await clean();
  await admin.query(`insert into public.asset_category (id, tenant_id, name) values ($1, $2, 'S1211 pumps')`, [X('00c1'), TENANT_A]);
  await admin.query(`insert into public.asset (id, tenant_id, name, category_id) values ($1, $2, 'S1211 pump', $3)`, [X('00a1'), TENANT_A, X('00c1')]);
  await admin.query(`insert into public.vendor (id, tenant_id, name) values ($1, $2, 'S1211 Vendor')`, [X('0001'), TENANT_A]);
  await admin.query(`insert into public.vendor_contact (id, tenant_id, vendor_id, name, email, is_primary) values ($1, $2, $3, 'Desk', 'desk@t1211.example', true)`, [X('1001'), TENANT_A, X('0001')]);
  await admin.query(`insert into public.coverage (id, tenant_id, coverage_type, vendor_id, reference, start_date, end_date, contract_value, contract_currency)
    values ($1, $2, 'amc', $3, 'AMC-1', current_date - 10, current_date + 300, 8880001, 'INR')`, [X('c001'), TENANT_A, X('0001')]);
  await admin.query('insert into public.coverage_asset (tenant_id, coverage_id, asset_id) values ($1, $2, $3)', [TENANT_A, X('c001'), X('00a1')]);
});
after(async () => {
  // Closed first, so a failed clean-up ends the run instead of hanging it.
  await app.close();
  await db.pool.end();
  await jobsDb.pool.end();
  await clean().finally(() => admin.end());
});

test('one tap: what the preview showed is what goes out, once, and the timeline has one line', async () => {
  const id = await ticket('S1211 tap');
  const p = await preview(id, { note: 'Gate 2' });
  assert.equal(p.status, 200);
  assert.equal(p.body.facts, undefined);
  const r = await call(id, { vendor_id: p.body.vendor_id, contact_id: p.body.contact_id, note: 'Gate 2', seen: p.body.seen });
  assert.equal(r.status, 200);
  assert.equal(r.body.status, 'sent');
  assert.ok(Date.parse(r.body.at));
  assert.equal(outbox.length, 1);
  const { idempotencyKey, replyTo, ...mail } = outbox[0]!;
  assert.deepEqual({ ...mail, reply_to: replyTo }, p.body.mail);
  assert.match(mail.text, /^Note: Gate 2$/m);
  assert.doesNotMatch(JSON.stringify([p.body, mail]), /888|INR/);
  assert.equal(idempotencyKey.length, 36);
  assert.deepEqual(await lines(id), ['vendor_emailed']);
  assert.deepEqual(await row(id), { status: 'sent', attempts: 0, empty: true });
  const again = await tap(id);
  assert.deepEqual([again.status, again.body.error], [409, 'ticket_limit']);
  await runEmailJob(jobsDb.query, send, '');
  assert.equal(outbox.length, 1, 'the job does not send it again');
});

test('an address, subject or text in the body is not used', async () => {
  outbox.length = 0;
  const id = await ticket('S1211 relay');
  const p = (await preview(id)).body;
  const body = { vendor_id: p.vendor_id, contact_id: p.contact_id, seen: p.seen, to: 'x@t1211.example', subject: 'Buy', text: 'Buy', reply_to: 'y@t1211.example' };
  assert.equal((await call(id, body)).body.status, 'sent');
  assert.equal(outbox[0]!.to, 'desk@t1211.example');
  assert.doesNotMatch(JSON.stringify(outbox[0]), /Buy|x@t1211|y@t1211/);
  for (const bad of [{ ...body, contact_id: 'x@t1211.example' }, { ...body, contact_id: undefined }, { ...body, note: 'n'.repeat(1001) }, { ...body, note: ['a'] }, { ...body, seen: undefined }]) {
    assert.equal((await call(id, bad)).status, 422);
  }
});

test('two taps at once, and the company limit with two tickets at once', async () => {
  outbox.length = 0;
  const id = await ticket('S1211 race');
  sender = async () => { await new Promise((r) => setTimeout(r, 200)); return 'prov'; };
  const one = await shown(id);
  const two = await Promise.all([call(id, one), call(id, one)]);
  assert.deepEqual(two.map((r) => r.status).sort(), [200, 409]);
  assert.equal(outbox.length, 1);
  assert.deepEqual(await lines(id), ['vendor_emailed']);

  // Fill the company's share up to one (10 a day), then send from two tickets together.
  const [a, b] = [await ticket('S1211 last a'), await ticket('S1211 last b')];
  const used = Number((await admin.query(`select count(*) from private.vendor_email where tenant_id = $1 and coalesce(sent_at, created_at) >= date_trunc('day', now(), 'UTC')`, [TENANT_A])).rows[0].count);
  await admin.query(`insert into private.vendor_email (tenant_id, ticket_id, vendor_id, vendor_contact_id, user_id, status)
    select $1, $2, $3, $4, $5, 'failed' from generate_series(1, $6::int)`, [TENANT_A, id, X('0001'), X('1001'), PLANT, 9 - used]);
  const [sa, sb] = [await shown(a), await shown(b)];
  const last = await Promise.all([call(a, sa), call(b, sb)]);
  assert.deepEqual(last.map((r) => r.status).sort(), [200, 409]);
  assert.equal(last.find((r) => r.status === 409)!.body.error, 'tenant_limit');
  assert.equal(outbox.length, 2);
  await admin.query('delete from private.vendor_email where tenant_id = $1 and ticket_id = any ($2)', [TENANT_A, tickets]);
});

test('the provider is down: the answer is "waiting", and the job sends the same email later, once', async () => {
  outbox.length = 0;
  const id = await ticket('S1211 down');
  sender = async () => { throw new Error('resend 500'); };
  assert.deepEqual((await tap(id)).body, { status: 'waiting' });
  assert.deepEqual(await lines(id), []);
  assert.equal((await preview(id)).body.blocked, 'waiting');
  await due(id);
  sender = async () => 'prov';
  await Promise.all([1, 2].map(() => runEmailJob(jobsDb.query, send, '')));
  assert.equal(outbox.length, 2);
  assert.deepEqual(outbox[1], outbox[0], 'same text, same idempotency key');
  assert.deepEqual(await lines(id), ['vendor_emailed']);
});

test('the daily limit of the provider: waiting, no try counted, and the run stops', async () => {
  const id = await ticket('S1211 quota');
  sender = async () => { throw new LimitReached('resend 429'); };
  assert.deepEqual((await tap(id)).body, { status: 'waiting' });
  assert.deepEqual(await row(id), { status: 'sending', attempts: 0, empty: false });
  await due(id);
  const r = await runEmailJob(jobsDb.query, send, '');
  assert.equal(r.sent, 0);
  assert.equal(r.failed, 1, 'and it is in the log');
  assert.deepEqual(await row(id), { status: 'sending', attempts: 0, empty: false });
  await admin.query('delete from private.vendor_email where ticket_id = $1', [id]);
});

test('an address the provider refuses fails at once; the sender can send again', async () => {
  const id = await ticket('S1211 refused');
  sender = async () => { throw new Refused('resend 422'); };
  assert.deepEqual((await tap(id)).body, { status: 'failed' });
  assert.deepEqual(await lines(id), ['vendor_email_failed']);
  sender = async () => 'prov';
  assert.equal((await tap(id)).body.status, 'sent');
});

test('the database goes away after the send: "waiting", and the job repeats it under the same key', async () => {
  outbox.length = 0;
  const id = await ticket('S1211 lost');
  const broken: typeof jobsDb.query = (text, values) => { if (text.includes('finish')) throw new Error('connection lost'); return jobsDb.query(text, values); };
  const half = buildApp({ verify: async (t) => claims(t), withUser: db.withUser, jobs: { verify: async () => false, email: async () => ({ sent: 0, failed: 0, failures: [] }), vendor: (x) => sendVendorEmail(broken, send, x) } });
  const p = (await preview(id)).body;
  const r = await half.inject({ method: 'POST', url: `/tickets/${id}/vendor-email`, headers: { authorization: `Bearer ${PLANT}` }, payload: { vendor_id: p.vendor_id, contact_id: p.contact_id, seen: p.seen } });
  assert.deepEqual([r.statusCode, r.json()], [200, { status: 'waiting' }]);
  await due(id);
  await runEmailJob(jobsDb.query, send, '');
  assert.deepEqual(outbox.map((m) => m.idempotencyKey), [outbox[0]!.idempotencyKey, outbox[0]!.idempotencyKey]);
  assert.deepEqual(await lines(id), ['vendor_emailed']);
});

test('refusals: no token, no right, unknown or closed ticket, a change since the preview, email not set up', async () => {
  const id = await ticket('S1211 no');
  const p = (await preview(id)).body;
  const body = { vendor_id: p.vendor_id, contact_id: p.contact_id, seen: p.seen };
  assert.equal((await app.inject({ method: 'POST', url: `/tickets/${id}/vendor-email`, payload: body })).statusCode, 401);
  assert.equal((await call(id, body, '', '00000000-0000-0000-0000-0000000a0006')).status, 403, 'a reporter');
  assert.equal((await call('not-an-id', body)).status, 404);
  assert.equal((await call(X('ffff'), body)).status, 404);
  const off = buildApp({ verify: async (t) => claims(t), withUser: db.withUser });
  assert.equal((await off.inject({ method: 'POST', url: `/tickets/${id}/vendor-email`, headers: { authorization: `Bearer ${PLANT}` }, payload: body })).statusCode, 503);
  await db.withUser(claims(PLANT), (q) => q(`select public.edit_ticket($1, 'S1211 another title')`, [id]));
  const stale = await call(id, body);
  assert.deepEqual([stale.status, stale.body.error], [409, 'changed']);
  await db.withUser(claims(PLANT), (q) => q(`select public.cancel_ticket($1, 'done')`, [id]));
  assert.deepEqual((await call(id, body)).body, { error: 'closed' });
  assert.equal(await row(id), undefined, 'nothing was queued');
});
