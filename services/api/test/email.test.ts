// Story 9.1: the email summary job, its OIDC check and the /jobs/email route. Story 12.9: ticket emails.
// Every sender here is a fake: no test sends an email.
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { createLocalJWKSet, exportJWK, generateKeyPair, SignJWT } from 'jose';
import pg from 'pg';
import { buildApp } from '../src/app.ts';
import { createJobsDb, type Query } from '../src/db.ts';
import { createJobsVerifier, createResend, formatDate, LimitReached, render, renderTickets, runEmailJob, type Claimed, type Mail } from '../src/email.ts';
import { TENANT_A } from './helpers.ts';

const ADMIN_DATABASE_URL = process.env.ADMIN_DATABASE_URL ?? 'postgres://postgres:postgres@127.0.0.1:54322/postgres';
const JOBS_DATABASE_URL = process.env.JOBS_DATABASE_URL ?? 'postgres://assetly_jobs:assetly-local-jobs@127.0.0.1:54322/postgres';
const ADMIN_A = '00000000-0000-0000-0000-0000000a0001'; // admin.a, tenant admin: obligation view tenant-wide
const ASSET = '00000000-0000-0000-0000-00000091f0a1';

const claimed: Claimed = {
  id: 'x', email: 'a@example.com', display_name: 'Asha', tenant_name: 'Acme', date_format: 'dd-MM-yyyy',
  lines: [
    { event_type: 'obligation.overdue', asset_id: 'a', payload: { name: 'Service', asset_name: 'Pump\nX', asset_tag: 'P-1', next_due_date: '2026-11-01' } },
    { event_type: 'coverage.expiring', asset_id: 'a', payload: { asset_name: 'Boiler', end_date: '2026-12-31' } },
    { event_type: 'unknown.event', asset_id: 'a', payload: {} },
  ],
};

test('render: plain text lines in the tenant date format, control characters stripped', () => {
  const m = render(claimed, 'https://app.example');
  assert.equal(m.subject, 'Assetly: 2 new alerts for Acme');
  assert.equal(m.to, 'a@example.com');
  assert.match(m.text, /^- Overdue: Service on Pump X \(P-1\), due 01-11-2026$/m);
  assert.match(m.text, /^- Coverage expiring: Boiler, ends 31-12-2026$/m);
  assert.match(m.text, /https:\/\/app\.example\/notifications/);
  assert.doesNotMatch(m.text, /unknown/);
});

test('formatDate', () => {
  assert.equal(formatDate('2026-03-04', 'MM/dd/yyyy'), '03/04/2026');
  assert.equal(formatDate('2026-03-04', 'dd MMM yyyy'), '04 Mar 2026');
  assert.equal(formatDate(null, 'dd-MM-yyyy'), '');
});

const ticket = (event_type: string, no: number, more = {}) => ({
  event_type, asset_id: 'a', payload: { ticket_no: no, title: 'Oil leak', asset_name: 'Press', asset_tag: 'P-7', ticket_id: `id-${no}`, assignment_group_id: 'g', ...more },
});

test('ticket email: what happened, number, title, asset and a link for each ticket', () => {
  const m = renderTickets({ ...claimed, lines: [
    ticket('ticket.assigned', 1), ticket('ticket.opened', 2), ticket('ticket.opened', 3, { assignment_group_id: null }),
    ticket('ticket.backup', 4, { to_you: true }), ticket('ticket.backup', 5, { to_you: false }), ticket('ticket.later', 6),
  ] }, 'https://app.example');
  assert.equal(m.subject, 'Assetly: 6 ticket alerts for Acme');
  assert.equal(m.text, `Hello Asha,

6 ticket alerts for you at Acme:

- Assigned to you: T-1 Oil leak, Press (P-7)
  https://app.example/tickets/id-1
- New ticket: T-2 Oil leak, Press (P-7)
  https://app.example/tickets/id-2
- New ticket, no group yet: T-3 Oil leak, Press (P-7)
  https://app.example/tickets/id-3
- Assigned to you as backup: T-4 Oil leak, Press (P-7)
  https://app.example/tickets/id-4
- Given to the backup: T-5 Oil leak, Press (P-7)
  https://app.example/tickets/id-5
- Ticket changed: T-6 Oil leak, Press (P-7)
  https://app.example/tickets/id-6

Open your alerts: https://app.example/notifications
To stop these emails, turn off "Email me alerts and tickets" on that page.
`);
});

test('ticket email: the words for the 12.10 events', () => {
  const m = renderTickets({ ...claimed, lines: [ticket('ticket.fix_missed', 1), ticket('ticket.respond_missed', 2), ticket('ticket.unassigned', 3), ticket('ticket.vendor_email_failed', 4)] }, '');
  assert.deepEqual(m.text.split('\n').filter((l) => l.startsWith('- ')), [
    '- Late to fix: T-1 Oil leak, Press (P-7)', '- Nobody has it in time: T-2 Oil leak, Press (P-7)',
    '- Needs a new person, the last one left: T-3 Oil leak, Press (P-7)', '- Vendor email not sent: T-4 Oil leak, Press (P-7)']);
});

test('ticket email: 500 tickets are 20 lines and a count', () => {
  const m = renderTickets({ ...claimed, lines: Array.from({ length: 500 }, (_, i) => ticket('ticket.opened', i + 1)) }, 'https://app.example');
  assert.equal(m.subject, 'Assetly: 500 ticket alerts for Acme');
  assert.equal(m.text.match(/^- /gm)!.length, 20);
  assert.match(m.text, /^And 480 more\.$/m);
});

test('ticket email: a title cannot add lines, turn the text around or reach the subject; Hindi joiners stay', () => {
  const title = 'x\r\nBcc: all@example.com\u2028- Assigned to you: fake\u202Egnp\u0085' + 'y'.repeat(300);
  const m = renderTickets({ ...claimed, lines: [ticket('ticket.opened', 1, { title, reason: 'secret', cost: 99 })] }, 'https://app.example');
  assert.equal(m.subject, 'Assetly: 1 ticket alert for Acme');
  assert.equal(m.text.match(/^- /gm)!.length, 1);
  assert.doesNotMatch(m.text, /^Bcc|[\r\u2028\u202E\u0085]|y{121}|secret|99/m);
  assert.match(renderTickets({ ...claimed, lines: [ticket('ticket.opened', 1, { title: 'क्\u200Dष पंप' })] }, '').text, /क्\u200Dष पंप/);
});

test('resend: 429 is LimitReached, anything else a plain failure', async (t) => {
  const reply = { status: 429 };
  t.mock.method(globalThis, 'fetch', async () => new Response('{"name":"daily_quota_exceeded"}', reply));
  const mail = { to: 'a@example.com', subject: 's', text: 't', idempotencyKey: 'k' };
  await assert.rejects(createResend('test', 'from@example.com')(mail), LimitReached);
  reply.status = 422;
  await assert.rejects(createResend('test', 'from@example.com')(mail), (e) => e instanceof Error && !(e instanceof LimitReached));
});

// A stand-in for the two queues: what runEmailJob claims and how it finishes each row.
function queues(summaries: string[], tickets: string[]) {
  const done: string[] = [];
  const query = (async (text: string, values: unknown[] = []) => {
    const row = (id: string) => ({ ...claimed, id, email: id, lines: [ticket('ticket.opened', 1)] });
    if (text.includes('claim_emails')) return { rows: summaries.splice(0).map(row) };
    if (text.includes('claim_vendor_email')) return { rows: [] }; // vendor-email.test.ts tests these
    if (text.includes('claim_ticket_email')) return { rows: tickets.splice(0, 1).map(row) };
    done.push(`${/finish_\w+/.exec(text)![0]} ${String(values[0])} ${text.includes('null, $2') ? 'failed' : 'sent'}`);
    return { rows: [] };
  }) as unknown as Query;
  return { query, done, tickets };
}

test('one run: summaries first, then tickets; one bad address does not stop the rest', async () => {
  const q = queues(['s1', 's2'], ['t1', 't2', 't3']);
  const r = await runEmailJob(q.query, async (m) => { if (m.to === 's1' || m.to === 't2') throw new Error('bad address'); return 'id'; }, '');
  assert.deepEqual(q.done, ['finish_email s1 failed', 'finish_email s2 sent', 'finish_ticket_email t1 sent', 'finish_ticket_email t2 failed', 'finish_ticket_email t3 sent']);
  assert.equal(r.sent, 3);
  assert.equal(r.failed, 2);
});

test('the daily limit ends the run: no try is counted, and the other ticket emails are left to collect', async () => {
  const full = async (m: Mail) => { if (m.to === 't2' || m.to === 's2') throw new LimitReached('resend 429'); return 'id'; };
  const q = queues(['s1'], ['t1', 't2', 't3']);
  const r = await runEmailJob(q.query, full, '');
  assert.deepEqual(q.done, ['finish_email s1 sent', 'finish_ticket_email t1 sent']);
  assert.deepEqual(q.tickets, ['t3'], 'not claimed');
  assert.deepEqual(r.failures, ['t2: resend 429'], 'and it is reported, so it is logged as an error');
  const s = queues(['s1', 's2', 's3'], ['t1']);
  await runEmailJob(s.query, full, '');
  assert.deepEqual(s.done, ['finish_email s1 sent']);
  assert.deepEqual(s.tickets, ['t1']);
});

test('jobs verifier: Google-style OIDC token, audience and invoker checked', async () => {
  const { privateKey, publicKey } = await generateKeyPair('RS256');
  const jwks = createLocalJWKSet({ keys: [{ ...(await exportJWK(publicKey)), alg: 'RS256' }] });
  const verify = createJobsVerifier('https://api.example', 'sched@p.iam.gserviceaccount.com', jwks);
  const sign = (aud: string, email: string) => new SignJWT({ email, email_verified: true })
    .setProtectedHeader({ alg: 'RS256' }).setIssuer('https://accounts.google.com').setAudience(aud)
    .setExpirationTime('5m').sign(privateKey);
  assert.equal(await verify(await sign('https://api.example', 'sched@p.iam.gserviceaccount.com')), true);
  assert.equal(await verify(await sign('https://other.example', 'sched@p.iam.gserviceaccount.com')), false);
  assert.equal(await verify(await sign('https://api.example', 'someone@p.iam.gserviceaccount.com')), false);
  assert.equal(await verify('not-a-jwt'), false);
});

test('/jobs/email: 401 without a valid token, runs the job with one; absent when not configured', async () => {
  let runs = 0;
  const app = buildApp({
    verify: async () => null, withUser: async () => { throw new Error('unused'); },
    jobs: { verify: async (t) => t === 'good', email: async () => { runs++; return { sent: 1, failed: 0, failures: [] }; }, vendor: async () => null },
  });
  assert.equal((await app.inject({ method: 'POST', url: '/jobs/email' })).statusCode, 401);
  assert.equal((await app.inject({ method: 'POST', url: '/jobs/email', headers: { authorization: 'Bearer bad' } })).statusCode, 401);
  const r = await app.inject({ method: 'POST', url: '/jobs/email', headers: { authorization: 'Bearer good' } });
  assert.equal(r.statusCode, 200);
  assert.deepEqual(r.json(), { sent: 1, failed: 0 });
  assert.equal(runs, 1);
  const off = buildApp({ verify: async () => null, withUser: async () => { throw new Error('unused'); } });
  assert.equal((await off.inject({ method: 'POST', url: '/jobs/email' })).statusCode, 404);
});

// Against the local database, as assetly_jobs. Fixtures by postgres; removed afterwards.
const admin = new pg.Client({ connectionString: ADMIN_DATABASE_URL });
const jobs = createJobsDb(JOBS_DATABASE_URL);
const status = async () => (await admin.query(
  `select status, attempts, provider_id, last_error from private.notification_email where user_id = $1`, [ADMIN_A])).rows[0];

before(async () => {
  await admin.connect();
  await admin.query(`insert into public.asset_category (id, tenant_id, name) values ($1, $2, 'S91 job pumps')`, [ASSET, TENANT_A]);
  await admin.query(`insert into public.asset (id, tenant_id, name, category_id) values ($1, $2, 'S91 job pump', $1)`, [ASSET, TENANT_A]);
  await admin.query(`insert into public.notification (tenant_id, user_id, event_id, event_type, domain, asset_id, payload, emailed_on)
    values ($1, $2, gen_random_uuid(), 'obligation.overdue', 'obligation', $3, '{"name": "Service", "asset_name": "S91 job pump", "next_due_date": "2026-11-01"}', '2026-11-05')`,
  [TENANT_A, ADMIN_A, ASSET]);
  await admin.query(`insert into private.notification_email (tenant_id, user_id, digest_date) values ($1, $2, '2026-11-05')`, [TENANT_A, ADMIN_A]);
});
after(async () => {
  await admin.query(`delete from private.notification_email where user_id = $1`, [ADMIN_A]);
  await admin.query(`with n as (delete from public.notification where asset_id = $1 returning ticket_email_id)
    update private.ticket_email set status = 'skipped', claimed_at = now() where id in (select ticket_email_id from n)`, [ASSET]);
  await admin.query(`delete from private.outbox_event where payload ->> 'asset_id' = $1 and event_type = 'ticket.assigned'`, [ASSET]);
  await admin.query(`delete from public.asset where id = $1`, [ASSET]);
  await admin.query(`delete from public.asset_category where id = $1`, [ASSET]);
  await admin.end();
  await jobs.pool.end();
});

test('email job: a failed send is recorded for retry, then a good send is recorded once', async () => {
  const fail = await runEmailJob(jobs.query, async () => { throw new Error('provider down'); }, 'https://app.example');
  assert.equal(fail.failed, 1);
  assert.deepEqual(await status(), { status: 'pending', attempts: 1, provider_id: null, last_error: 'provider down' });

  const nothing = await runEmailJob(jobs.query, async () => 'never', 'https://app.example');
  assert.equal(nothing.sent, 0, 'backoff: not retried at once');

  await admin.query(`update private.notification_email set next_try_at = now() - interval '1 second' where user_id = $1`, [ADMIN_A]);
  const mails: Mail[] = [];
  const ok = await runEmailJob(jobs.query, async (m) => { mails.push(m); return 'prov-1'; }, 'https://app.example');
  assert.equal(ok.sent, 1);
  assert.equal(mails[0]!.to, 'admin.a@example.com');
  assert.match(mails[0]!.text, /Overdue: Service on S91 job pump, due 01-11-2026/);
  assert.equal(mails[0]!.idempotencyKey.length, 36, 'the row id is the idempotency key');
  assert.deepEqual(await status(), { status: 'sent', attempts: 1, provider_id: 'prov-1', last_error: null });
});

// Story 12.9. A ticket given to admin.a, as the 12.3 action writes it, and the fan-out.
const assign = async (title: string) => {
  await admin.query(`insert into private.outbox_event (tenant_id, event_type, aggregate_type, aggregate_id, payload)
    values ($1, 'ticket.assigned', 'ticket', gen_random_uuid(), jsonb_build_object('asset_id', $2::text, 'to', $3::text, 'ticket_no', 1, 'title', $4::text))`,
  [TENANT_A, ASSET, ADMIN_A, title]);
  await admin.query('select private.fan_out_events()');
};

test('ticket emails: an alert that comes during a send goes in the next one; none is lost or sent twice', async () => {
  await assign('S129 first');
  await assign('S129 second');
  const mails: Mail[] = [];
  const send = async (m: Mail) => {
    if (m.to !== 'admin.a@example.com') throw new LimitReached('not ours');
    mails.push(m);
    if (mails.length === 1) await assign('S129 meanwhile');
    return 'prov';
  };
  await runEmailJob(jobs.query, send, 'https://app.example');
  await runEmailJob(jobs.query, send, 'https://app.example');
  const titles = mails.map((m) => m.text.match(/S129 \w+/g));
  assert.deepEqual(titles, [['S129 first', 'S129 second'], ['S129 meanwhile']]);
  assert.notEqual(mails[0]!.idempotencyKey, mails[1]!.idempotencyKey);
});

test('ticket emails: two runs at once send one', async () => {
  await assign('S129 race');
  const mails: Mail[] = [];
  const send = async (m: Mail) => { mails.push(m); await new Promise((r) => setTimeout(r, 200)); return 'prov'; };
  await Promise.all([1, 2].map(() => runEmailJob(jobs.query, send, 'https://app.example')));
  assert.equal(mails.filter((m) => m.text.includes('S129 race')).length, 1);
});

test('assetly_jobs reads no tables', async () => {
  await assert.rejects(jobs.query('select 1 from public.asset limit 1'), /permission denied/);
  await assert.rejects(jobs.query('select 1 from private.notification_email limit 1'), /permission denied/);
  await assert.rejects(jobs.query('select 1 from private.ticket_email limit 1'), /permission denied/);
});
