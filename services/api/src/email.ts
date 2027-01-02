// Story 9.1: the daily email summary job (docs/data-model-goal9.md §3, §6, §10), and 12.9: ticket emails
// (docs/data-model-goal12.md §7). Runs as role assetly_jobs, which can only call the claim and finish functions of
// the two. Plain text only: tenant data (asset names, ticket titles) is untrusted, so nothing is rendered as HTML.
import { createRemoteJWKSet, errors, jwtVerify, type JWTVerifyGetKey } from 'jose';
import type { Query } from './db.ts';

export type Line = { event_type: string; asset_id: string; payload: Record<string, unknown> };
export type Claimed = { id: string; email: string; display_name: string; tenant_name: string; date_format: string; lines: Line[] };
export type Mail = { to: string; subject: string; text: string; idempotencyKey: string };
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
    default: return 'Ticket changed';
  }
}
type P = { name: string; asset: string; date: string };

// One line of untrusted text: no control characters, line separators or text-direction marks (no fake lines), bounded
// length. The zero-width joiners stay: Indian scripts need them.
// eslint-disable-next-line no-control-regex -- stripping control characters is the point
const clean = (v: unknown) => String(v ?? '').replace(/[\u0000-\u001F\u007F-\u009F\u2028\u2029\u200E\u200F\u202A-\u202E\u2066-\u2069]/g, ' ').trim().slice(0, 120);
const assetName = (p: Record<string, unknown>) => {
  const tag = clean(p.asset_tag);
  return clean(p.asset_name) + (tag ? ` (${tag})` : '');
};

// Tenant date format tokens used by Settings (dd, MM, yyyy) on an ISO date.
export function formatDate(iso: unknown, format: string) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(iso ?? ''));
  return m ? format.replace('yyyy', m[1]!).replace('MM', m[2]!).replace('dd', m[3]!) : '';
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

// The provider takes no more for now (its daily limit, mostly). It did not send this one.
export class LimitReached extends Error {}

// Of the 100 emails a day on the Resend free plan; the rest is for summaries and password resets. What does not fit
// waits and is grouped into fewer emails. Raise it with the plan.
const TICKET_EMAILS_PER_DAY = 60;

// Claim, send, finish: the daily summaries first, then ticket emails one at a time. A failure is recorded on the row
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
      body: JSON.stringify({ from, to: [mail.to], subject: mail.subject, text: mail.text }),
      signal: AbortSignal.timeout(15_000),
    });
    const body = await r.text();
    if (!r.ok) throw new (r.status === 429 ? LimitReached : Error)(`resend ${r.status} ${body.slice(0, 200)}`);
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
