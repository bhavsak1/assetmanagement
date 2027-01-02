// Story 9.1: the daily email summary job (docs/data-model-goal9.md §3, §6, §10), and 12.9: ticket emails
// (docs/data-model-goal12.md §7), and 12.11: emails to vendors (§8). Runs as role assetly_jobs, which can only call the
// claim and finish functions of the three. Plain text only: tenant data (asset names, ticket titles) is untrusted, so nothing is rendered as HTML.
import { createRemoteJWKSet, errors, jwtVerify, type JWTVerifyGetKey } from 'jose';
import type { Query } from './db.ts';

export type Line = { event_type: string; asset_id: string; payload: Record<string, unknown> };
export type Claimed = { id: string; email: string; display_name: string; tenant_name: string; date_format: string; lines: Line[] };
export type Mail = { to: string; subject: string; text: string; replyTo?: string; idempotencyKey: string };
export type Send = (mail: Mail) => Promise<string>;

// English only for now (CLAUDE.md §3); the web app's strings are in apps/web/src/i18n/en.json.
const EN = {
  subject: (n: number, tenant: string) => `Assetly: ${n} new ${n === 1 ? 'alert' : 'alerts'} for ${tenant}`,
  hello: (name: string) => `Hello ${name},`,
  intro: (n: number, tenant: string) => `${tenant} has ${n} new ${n === 1 ? 'alert' : 'alerts'}:`,
  'obligation.overdue': (p: P) => `Overdue: ${p.name} on ${p.asset}, due ${p.date}`,
  'obligation.due_soon': (p: P) => `Due soon: ${p.name} on ${p.asset}, due ${p.date}`,
  'coverage.expiring': (p: P) => `Coverage expiring: ${p.asset}, ends ${p.date}`,
  'coverage.expired': (p: P) => `Coverage expired: ${p.asset}, ended ${p.date}`,
  open: (url: string) => `Open your alerts: ${url}/notifications`,
  stop: 'To stop these emails, turn off "Email me alerts and tickets" on that page.',
  ticketSubject: (n: number, tenant: string) => `Assetly: ${n} ticket ${n === 1 ? 'alert' : 'alerts'} for ${tenant}`,
  ticketIntro: (n: number, tenant: string) => `${n} ticket ${n === 1 ? 'alert' : 'alerts'} for you at ${tenant}:`,
  more: (n: number) => `And ${n} more.`,
};
// The same words as notifications.types in the web app.
function ticketWhat(type: string, p: Record<string, unknown>) {
  switch (type) {
    case 'ticket.opened': return p.assignment_group_id ? 'New ticket' : 'New ticket, no group yet';
    case 'ticket.reopened': return 'Open again';
    case 'ticket.moved': return 'Moved to another group';
    case 'ticket.assigned': return 'Assigned to you';
    case 'ticket.refused': return 'Refused';
    case 'ticket.backup': return p.to_you ? 'Assigned to you as backup' : 'Given to the backup';
    case 'ticket.undone': return 'Work undone, open again';
    case 'ticket.respond_missed': return 'Nobody has it in time';
    case 'ticket.fix_missed': return 'Late to fix';
    case 'ticket.unassigned': return 'Needs a new person, the last one left';
    case 'ticket.vendor_email_failed': return 'Vendor email not sent';
    default: return 'Ticket changed';
  }
}
type P = { name: string; asset: string; date: string };

// One line of untrusted text: no control characters, line separators or text-direction marks (no fake lines), bounded
// length. The zero-width joiners stay: Indian scripts need them.
// eslint-disable-next-line no-control-regex -- stripping control characters is the point
const clean = (v: unknown, max = 120) => String(v ?? '').replace(/[\u0000-\u001F\u007F-\u009F\u2028\u2029\u200E\u200F\u202A-\u202E\u2066-\u2069]/g, ' ').trim().slice(0, max);
// The same for text of several lines: every line cleaned, at most one empty line in a row.
const cleanLines = (v: unknown, max: number) => String(v ?? '').slice(0, max).split(/\r\n|\r|\n/).map((l) => clean(l, max)).join('\n').replace(/\n{3,}/g, '\n\n').trim();
const assetName = (p: Record<string, unknown>) => {
  const tag = clean(p.asset_tag);
  return clean(p.asset_name) + (tag ? ` (${tag})` : '');
};

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
// Tenant date format tokens used by Settings (dd, MM, MMM, yyyy) on an ISO date.
export function formatDate(iso: unknown, format: string) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(iso ?? ''));
  return m ? format.replace('yyyy', m[1]!).replace('MMM', MONTHS[Number(m[2]) - 1]!).replace('MM', m[2]!).replace('dd', m[3]!) : '';
}

export function render(c: Claimed, appUrl: string): Omit<Mail, 'idempotencyKey'> {
  const tenant = clean(c.tenant_name);
  const lines = c.lines.map((l) => {
    const p = l.payload;
    const asset = assetName(p);
    const date = formatDate(p.next_due_date ?? p.end_date, c.date_format);
    const line = EN[l.event_type as keyof typeof EN];
    return typeof line === 'function' ? `- ${(line as (p: P) => string)({ name: clean(p.name), asset, date })}` : null;
  }).filter((l) => l !== null);
  return {
    to: c.email,
    subject: EN.subject(lines.length, tenant),
    text: [EN.hello(clean(c.display_name)), '', EN.intro(lines.length, tenant), '', ...lines, '', EN.open(appUrl), EN.stop, ''].join('\n'),
  };
}

// No reason, comment or cost is in a ticket alert, so none can be in here.
const MAX_LINES = 20;
export function renderTickets(c: Claimed, appUrl: string): Omit<Mail, 'idempotencyKey'> {
  const tenant = clean(c.tenant_name);
  const n = c.lines.length;
  const lines = c.lines.slice(0, MAX_LINES).flatMap(({ event_type, payload: p }) => [
    `- ${ticketWhat(event_type, p)}: T-${clean(p.ticket_no)} ${clean(p.title)}, ${assetName(p)}`,
    `  ${appUrl}/tickets/${clean(p.ticket_id)}`,
  ]);
  if (n > MAX_LINES) lines.push(EN.more(n - MAX_LINES));
  return {
    to: c.email,
    subject: EN.ticketSubject(n, tenant),
    text: [EN.hello(clean(c.display_name)), '', EN.ticketIntro(n, tenant), '', ...lines, '', EN.open(appUrl), EN.stop, ''].join('\n'),
  };
}

// Story 12.11: what private.vendor_email_draft gives, plus the note. No value or cost is in there. This one template
// makes the preview and the email, and a field that is empty has no line.
export type VendorFacts = {
  to: string; sender_name: string; sender_email: string; tenant_name: string; date_format: string; ticket_no: number; title: string;
  details?: string; asset_name: string; asset_tag?: string; serial?: string; model?: string; location?: string;
  coverage_type: string; reference?: string; end_date: string; note?: string;
};
const COVER: Record<string, string> = { warranty: 'Warranty', extended_warranty: 'Extended warranty', amc: 'AMC', other: 'Other' };
export function renderVendor(f: VendorFacts): Omit<Mail, 'idempotencyKey'> {
  const line = (label: string, value: unknown) => { const v = clean(value, 300); return v ? [`${label}: ${v}`] : []; };
  const details = cleanLines(f.details, 4000);
  const note = cleanLines(f.note, 1000);
  return {
    to: f.to,
    replyTo: f.sender_email,
    subject: `T-${f.ticket_no}: ${clean(f.title, 200)}, ${assetName(f)}`,
    text: [
      'Hello,', '', `${clean(f.tenant_name)} needs your help with this machine.`, '',
      ...line('Problem', f.title), ...(details ? [details] : []), '',
      ...line('Asset', f.asset_name), ...line('Tag', f.asset_tag), ...line('Serial no.', f.serial), ...line('Model', f.model), ...line('Location', f.location), '',
      ...line('Cover', COVER[f.coverage_type]), ...line('Contract reference', f.reference), ...line('Ends on', formatDate(f.end_date, f.date_format)), '',
      ...(note ? [`Note: ${note}`, ''] : []),
      clean(f.sender_name), f.sender_email, '',
    ].join('\n'),
  };
}

// The provider takes no more for now (its daily limit, mostly). It did not send this one.
export class LimitReached extends Error {}
// The provider says this email itself is wrong, an address it does not accept for example. Trying again cannot help.
export class Refused extends Error {}

// Of the 100 emails a day on the Resend free plan; the rest is for summaries and password resets. What does not fit
// waits and is grouped into fewer emails. Vendor emails sent today count in it, and have their own limit in
// private.vendor_email_limits (20). Raise both with the plan.
const TICKET_EMAILS_PER_DAY = 60;

// Story 12.11: one vendor email. With an id: the one the user just asked for. Without: the next that is due. Null:
// there is none. "waiting": the job tries again. A claimed row that is not finished (the daily limit, or a database
// that went away after the send) is taken again after 10 minutes under the same key, so it is never sent twice.
export type VendorResult = { status: 'sent' | 'waiting' | 'failed'; at?: string; failure?: string; limit?: boolean };
export async function sendVendorEmail(query: Query, send: Send, id: string | null): Promise<VendorResult | null> {
  const c = (await query<{ id: string; facts: VendorFacts }>('select * from private.claim_vendor_email($1)', [id])).rows[0];
  if (!c) return null;
  const finish = async (providerId: string | null, error: string | null, final: boolean) =>
    (await query<{ r: VendorResult | null }>('select private.finish_vendor_email($1, $2, $3, $4) as r', [c.id, providerId, error, final])).rows[0]?.r ?? { status: 'waiting' as const };
  let providerId: string;
  try {
    providerId = await send({ ...renderVendor(c.facts), idempotencyKey: c.id });
  } catch (e) {
    const message = e instanceof Error ? e.message : String(e);
    const failure = `${c.id}: ${message}`;
    if (e instanceof LimitReached) return { status: 'waiting', failure, limit: true };
    return { ...await finish(null, message, e instanceof Refused), failure };
  }
  return finish(providerId, null, false);
}

// Claim, send, finish: vendor emails that did not go at once, then the daily summaries, then ticket emails one at a time. A failure is recorded on the row
// (retry with backoff, failed after 5) and logged by the caller; one bad address never stops the batch. The row id is
// the idempotency key (N2). LimitReached ends the run: the claimed rows are not marked, so they count no try and
// are taken again after 10 minutes, and ticket emails not claimed yet go on collecting alerts.
export async function runEmailJob(query: Query, send: Send, appUrl: string, limit = 50) {
  const failures: string[] = [];
  let sent = 0;
  const deliver = async (id: string, mail: Omit<Mail, 'idempotencyKey'>, finish: 'finish_email' | 'finish_ticket_email') => {
    try {
      const providerId = await send({ ...mail, idempotencyKey: id });
      await query(`select private.${finish}($1, $2, null)`, [id, providerId]);
      sent++;
    } catch (e) {
      const message = e instanceof Error ? e.message : String(e);
      failures.push(`${id}: ${message}`);
      if (e instanceof LimitReached) return false;
      await query(`select private.${finish}($1, null, $2)`, [id, message]);
    }
    return true;
  };
  let open = true;
  for (let i = 0; open && i < limit; i++) {
    const r = await sendVendorEmail(query, send, null);
    if (!r) break;
    if (r.status === 'sent') sent++;
    if (r.failure) failures.push(r.failure);
    open = !r.limit;
  }
  if (!open) return { sent, failed: failures.length, failures };
  for (const c of (await query<Claimed>('select * from private.claim_emails($1)', [limit])).rows) {
    open = await deliver(c.id, render(c, appUrl), 'finish_email');
    if (!open) break;
  }
  for (let i = 0; open && i < limit; i++) {
    const c = (await query<Claimed>('select * from private.claim_ticket_email($1)', [TICKET_EMAILS_PER_DAY])).rows[0];
    open = !!c && (await deliver(c.id, renderTickets(c, appUrl), 'finish_ticket_email'));
  }
  return { sent, failed: failures.length, failures };
}

// Resend's HTTP API (owner choice N5, 4 Nov 2026). Swapping provider is this function only.
export function createResend(apiKey: string, from: string): Send {
  return async (mail) => {
    const r = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: { authorization: `Bearer ${apiKey}`, 'content-type': 'application/json', 'idempotency-key': mail.idempotencyKey },
      body: JSON.stringify({ from, to: [mail.to], subject: mail.subject, text: mail.text, reply_to: mail.replyTo }),
      signal: AbortSignal.timeout(15_000),
    });
    const body = await r.text();
    if (!r.ok) throw new (r.status === 429 ? LimitReached : r.status === 400 || r.status === 422 ? Refused : Error)(`resend ${r.status} ${body.slice(0, 200)}`);
    return String((JSON.parse(body) as { id?: unknown }).id ?? '');
  };
}

// Cloud Scheduler's Google OIDC token (N10 a): signed by Google, for this service's URL, from the scheduler's
// service account. No shared secret.
export type JobsVerify = (token: string) => Promise<boolean>;
const GOOGLE_JWKS = createRemoteJWKSet(new URL('https://www.googleapis.com/oauth2/v3/certs'));

export function createJobsVerifier(audience: string, invoker: string, jwks: JWTVerifyGetKey = GOOGLE_JWKS): JobsVerify {
  return async (token) => {
    try {
      const { payload } = await jwtVerify(token, jwks, { issuer: ['https://accounts.google.com', 'accounts.google.com'], audience });
      return payload.email === invoker && payload.email_verified === true;
    } catch (e) {
      if (e instanceof errors.JOSEError && e.code !== 'ERR_JWKS_TIMEOUT') return false;
      throw e;
    }
  };
}
