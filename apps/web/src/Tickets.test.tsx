// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { MemoryRouter, Route, Routes } from 'react-router'
import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { t } from './i18n'
import { layout, stepText, ticketError, TicketPage, type Step } from './Ticket'
import { filterArgs, nextCursor, TicketsPage } from './Tickets'

const db = vi.hoisted(() => ({
  results: {} as Record<string, unknown>,
  rpc: [] as { fn: string; args: Record<string, unknown> }[],
}))

// Same chain mock as Maintenance.test; rpc records name and arguments.
vi.mock('./supabase', () => {
  const chain = (table: string) => {
    const q: Record<string, unknown> = {}
    for (const m of ['select', 'eq', 'is', 'order']) q[m] = () => q
    q.then = (resolve: (v: unknown) => void) => Promise.resolve(db.results[table] ?? { data: [], error: null }).then(resolve)
    return q
  }
  const rpc = (fn: string, args: Record<string, unknown>) => {
    db.rpc.push({ fn, args })
    return Promise.resolve(db.results[fn] ?? { data: [], error: null })
  }
  return { supabase: { from: chain, rpc } }
})

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
const a = t.ticket.actions
const row = (n: number, over = {}) => ({
  id: `t${n}`, ticket_no: n, ticket_type: 'breakdown', title: `Oil leak ${n}`, priority: 'high', status: 'new', asset_id: 'a1',
  asset_name: 'Compressor 02', tag: 'PNE-0188', group_name: null, assignee_user_id: null, assignee_name: null,
  respond_by: null, fix_by: null, held_at: null, ...over,
})
const ticket = {
  ...row(127), status: 'assigned', details: 'Oil on the floor', created_at: '2027-01-08T02:10:00Z', location_id: null, assignment_group_id: 'g1', group_name: 'Pune mechanical',
  lead_name: 'Asha', backup_name: 'Meera', assignee_user_id: 'ravi', assignee_name: 'Ravi', assignee_role: 'member', reported_by_user_id: 'divya', reported_by_name: 'Divya',
  obligation_name: null, obligation_due_date: null, actions: ['comment', 'move', 'refuse', 'start'],
  responded_at: null, finished_at: null,
}

let root: Root
let container: HTMLDivElement
beforeEach(() => {
  container = document.createElement('div')
  document.body.append(container)
  root = createRoot(container)
  db.rpc = []
  db.results = {
    tenant: { data: [{ time_zone: 'Asia/Kolkata', default_currency: 'INR' }], error: null },
    ticket_counts: { data: [{ mine: 1, my_groups: 6, unassigned: 2, all: 12000 }], error: null },
    list_tickets: { data: [row(131)], error: null },
    assignment_group: { data: [{ id: 'g1', name: 'Pune mechanical' }, { id: 'g2', name: 'Pune electrical' }], error: null },
    ticket_detail: { data: [ticket], error: null },
    ticket_assignees: { data: [{ user_id: 'meera', display_name: 'Meera', role: 'backup' }, { user_id: 'imran', display_name: 'Imran', role: 'member' }], error: null },
  }
})
afterEach(() => {
  act(() => root.unmount())
  container.remove()
})

const render = (url: string, can: (d: string, o: string) => boolean = () => false) =>
  act(async () =>
    root.render(
      <MemoryRouter initialEntries={[url]}>
        <Routes>
          <Route path="/tickets" element={<TicketsPage />} />
          <Route path="/tickets/:ticketId" element={<TicketPage tenantId="tn1" can={can} />} />
          <Route path="/tickets/:ticketId/vendor-email" element="the email page" />
        </Routes>
      </MemoryRouter>,
    ),
  )
const buttons = (within: ParentNode = container) => [...within.querySelectorAll('button')].map((b) => b.textContent?.trim())
const press = (text: string, within: ParentNode = container) =>
  act(async () => [...within.querySelectorAll('button')].find((b) => b.textContent?.trim() === text)!.click())
const fill = (name: string, value: string) =>
  act(async () => {
    const el = container.querySelector<HTMLInputElement>(`[name="${name}"]`)!
    const proto = Object.getPrototypeOf(el) as object
    Object.getOwnPropertyDescriptor(proto, 'value')!.set!.call(el, value)
    el.dispatchEvent(new Event(el.tagName === 'SELECT' ? 'change' : 'input', { bubbles: true }))
  })
const calls = (fn: string) => db.rpc.filter((c) => c.fn === fn).map((c) => c.args)
const dialog = () => container.querySelector<HTMLElement>('[role=dialog]')
const ok = () => dialog()!.querySelector<HTMLButtonElement>('[type=submit]')!

// The action lists are the ones 12_4_ticket_screens.test.sql proves for each person.
test.each([
  ['lead, new', 'new', 'g1', 'assign cancel comment edit move take', 'assign', 'take', 'move edit cancel'],
  ['manager outside the group, new: no Take', 'new', 'g1', 'assign cancel comment edit move', 'assign', '', 'move edit cancel'],
  ['member, new', 'new', 'g1', 'comment move take', 'take', '', 'move'],
  ['another group, new', 'new', 'g1', 'comment move', undefined, '', 'move'],
  ['reporter, new', 'new', 'g1', 'cancel comment', undefined, 'cancel', ''],
  ['manager, no group yet', 'new', null, 'cancel comment edit move', 'move', '', 'edit cancel'],
  ['engineer who has it', 'assigned', 'g1', 'comment move refuse start', 'start', 'refuse', 'move'],
  ['lead, somebody else has it', 'assigned', 'g1', 'assign cancel comment edit move start', 'assign', 'start', 'move edit cancel'],
  ['lead who has it', 'assigned', 'g1', 'assign cancel comment edit move refuse start', 'start', 'assign refuse', 'move edit cancel'],
  ['engineer, in progress', 'in_progress', 'g1', 'comment finish hold move', 'finish', 'hold', 'move'],
  ['in progress, may not add a service record', 'in_progress', 'g1', 'comment hold move', undefined, 'hold', 'move'],
  ['lead, on hold', 'on_hold', 'g1', 'assign cancel comment edit move resume', 'resume', '', 'assign move edit cancel'],
  ['engineer, in progress, with cover', 'in_progress', 'g1', 'comment email_vendor finish hold move', 'finish', 'email_vendor hold', 'move'],
  ['lead, in progress, with cover', 'in_progress', 'g1', 'assign cancel comment edit email_vendor finish hold move', 'finish', 'hold', 'assign move edit email_vendor cancel'],
  ['lead, cancelled', 'cancelled', 'g1', 'comment reopen', 'reopen', '', ''],
  ['anyone, done', 'done', 'g1', 'comment', undefined, '', ''],
  ['auditor', 'new', 'g1', '', undefined, '', ''],
])('buttons: %s', (_who, status, group, actions, main, plain, more) => {
  const got = layout({ status, assignment_group_id: group, actions: actions.split(' ') })
  expect([got.main, got.plain.join(' '), got.more.join(' ')]).toEqual([main, plain, more])
})

test('the page shows only the buttons the database allows, and says who and what', async () => {
  await render('/tickets/t127')
  expect(buttons()).toEqual([t.assetDetail.more, a.refuse, a.start, t.photos.take, t.photos.choose, t.ticket.timeline.add])
  const text = container.textContent
  for (const part of ['T-127', 'Oil leak 127', 'Compressor 02', 'Pune mechanical', 'Ravi', 'Divya', 'Asha', 'Meera']) expect(text).toContain(part)
  expect(container.querySelector('a[href="/assets/a1"]')).not.toBeNull()
  // Finish comes after Start. Email vendor needs cover, and the database did not offer it.
  expect(text).not.toMatch(/Finish|Email vendor/)
  await press(t.assetDetail.more)
  expect(buttons(container.querySelector('.more-menu')!)).toEqual([a.move])
})

test('Email vendor opens its page, and the timeline keeps the vendor name from who may not see vendors', async () => {
  db.results.ticket_detail = { data: [{ ...ticket, status: 'on_hold', actions: ['comment', 'email_vendor', 'move', 'resume'] }], error: null }
  await render('/tickets/t127')
  await press(a.email_vendor)
  expect(container.textContent).toBe('the email page')
  const step = { kind: 'vendor_emailed', actor_user_id: 'ravi', actor_name: 'Ravi', to_name: 'Atlas Service', data: {}, note: null } as unknown as Step
  expect(stepText(step, 'breakdown').title).toBe('Ravi emailed the vendor, Atlas Service')
  expect(stepText({ ...step, to_name: null } as Step, 'breakdown').title).toBe('Ravi emailed the vendor')
  const failed = { ...step, kind: 'vendor_email_failed', actor_user_id: null, actor_name: null, to_name: null, data: { reason: 'closed' } } as unknown as Step
  expect(stepText(failed, 'breakdown')).toEqual({ title: t.ticket.timeline.vendor_email_failed_unnamed, lines: [t.ticket.timeline.vendorEmailWhy.closed] })
})

test('a reader without rights gets no buttons and no comment box', async () => {
  db.results.ticket_detail = { data: [{ ...ticket, actions: [] }], error: null }
  await render('/tickets/t127')
  expect(buttons()).toEqual([])
  expect(container.querySelector('textarea')).toBeNull()
})

test('Start runs at once and the page reloads', async () => {
  await render('/tickets/t127')
  await press(a.start)
  expect(calls('start_ticket')).toEqual([{ p_ticket_id: 't127' }])
  expect(calls('ticket_detail')).toHaveLength(2)
  expect(container.querySelector('[role=alert]')).toBeNull()
})

test('Refuse asks for a reason, and a blank one cannot be sent', async () => {
  await render('/tickets/t127')
  await press(a.refuse)
  expect(ok().disabled).toBe(true)
  await fill('reason', '   ')
  expect(ok().disabled).toBe(true)
  await fill('reason', 'At Nashik until Monday')
  await act(async () => ok().click())
  expect(calls('refuse_ticket')).toEqual([{ p_ticket_id: 't127', p_reason: 'At Nashik until Monday' }])
  expect(dialog()).toBeNull()
})

test('Move needs a group and a reason, and does not offer the group it is in', async () => {
  await render('/tickets/t127')
  await press(t.assetDetail.more)
  await press(a.move)
  expect([...container.querySelectorAll('[name=group] option')].map((o) => o.textContent)).toEqual([t.ticket.dialog.move.choose, 'Pune electrical'])
  await fill('group', 'g2')
  expect(ok().disabled).toBe(true)
  await fill('reason', 'It is the motor')
  await act(async () => ok().click())
  expect(calls('move_ticket')).toEqual([{ p_ticket_id: 't127', p_assignment_group_id: 'g2', p_reason: 'It is the motor' }])
})

test('Assign offers the people the database names; one who cannot take it keeps the dialog open', async () => {
  db.results.ticket_detail = { data: [{ ...ticket, status: 'new', assignee_user_id: null, assignee_name: null, actions: ['assign', 'cancel', 'comment', 'edit', 'move', 'take'] }], error: null }
  db.results.assign_ticket = { data: null, error: { code: '23514' } }
  await render('/tickets/t127')
  await press(a.assign)
  expect([...container.querySelectorAll('[name=person] option')].map((o) => o.textContent)).toEqual([t.ticket.dialog.assign.choose, 'Meera (backup)', 'Imran'])
  await fill('person', 'imran')
  await act(async () => ok().click())
  expect(calls('assign_ticket')).toEqual([{ p_ticket_id: 't127', p_user_id: 'imran' }])
  expect(dialog()!.textContent).toContain(t.ticket.errors.target)
  expect(calls('ticket_detail')).toHaveLength(1)
})

test('somebody was faster: the dialog closes, the page says so and shows the ticket as it is now', async () => {
  db.results.refuse_ticket = { data: null, error: { code: '22023' } }
  await render('/tickets/t127')
  await press(a.refuse)
  await fill('reason', 'Away')
  db.results.ticket_detail = { data: [{ ...ticket, status: 'cancelled', actions: ['comment'] }], error: null }
  await act(async () => ok().click())
  expect(dialog()).toBeNull()
  expect(container.querySelector('[role=alert]')!.textContent).toBe(t.ticket.errors.changed)
  expect(container.querySelector('h1')!.textContent).toContain(t.tickets.statuses.cancelled)
  expect(buttons()).toEqual([t.photos.take, t.photos.choose, t.ticket.timeline.add])
})

test('a change of priority does not send the title', async () => {
  db.results.ticket_detail = { data: [{ ...ticket, actions: ['assign', 'edit', 'move', 'start'] }], error: null }
  await render('/tickets/t127')
  await press(t.assetDetail.more)
  await press(a.edit)
  await fill('priority', 'low')
  await act(async () => ok().click())
  expect(calls('edit_ticket')).toEqual([{ p_ticket_id: 't127', p_priority: 'low' }])
})

test('a comment that fails stays in the box; one that works clears it', async () => {
  db.results.comment_ticket = { data: null, error: { message: 'Failed to fetch' } }
  await render('/tickets/t127')
  await fill('comment', 'Seal is worn')
  await press(t.ticket.timeline.add)
  expect(container.querySelector('textarea')!.value).toBe('Seal is worn')
  expect(container.querySelector('[role=alert]')!.textContent).toBe(t.ticket.errors.failed)
  db.results.comment_ticket = { data: null, error: null }
  await press(t.ticket.timeline.add)
  expect(container.querySelector('textarea')!.value).toBe('')
  expect(calls('comment_ticket').at(-1)).toEqual({ p_ticket_id: 't127', p_comment: 'Seal is worn' })
})

test('a ticket that is not there, or not for this person', async () => {
  db.results.ticket_detail = { data: [], error: null }
  await render('/tickets/t127')
  expect(container.textContent).toBe(t.ticket.notFound)
})

const working = { ...ticket, status: 'in_progress', actions: ['comment', 'finish', 'hold', 'move'] }
const money = (dom: string) => dom === 'service_values'

test('Finish opens the completion form in a dialog and sends the ticket; no cost without the right', async () => {
  db.results.ticket_detail = { data: [working], error: null }
  db.results.ticket = { data: [{ tenant_id: 'ta', obligation: null }], error: null }
  db.results.finish_ticket = { data: 'r9', error: null }
  await render('/tickets/t127')
  await press(a.finish)
  expect(dialog()!.querySelector('h2')!.textContent).toBe('Finish T-127')
  expect(document.activeElement).toBe(container.querySelector('[name=done_on]'))
  for (const name of ['cost', 'outcome', 'certificate_expiry']) expect(container.querySelector(`[name=${name}]`)).toBeNull()
  for (const el of dialog()!.querySelectorAll('input, select, textarea')) expect(el.closest('label')).not.toBeNull()
  container.querySelector<HTMLTextAreaElement>('[name=notes]')!.value = 'Seal replaced'
  await act(async () => ok().click())
  const sent = calls('finish_ticket')
  expect(sent).toEqual([expect.objectContaining({ p_ticket_id: 't127', p_notes: 'Seal replaced' })])
  expect(sent[0]!.p_cost).toBeUndefined()
  expect(calls('complete_obligation')).toEqual([])
  expect(dialog()).toBeNull()
  expect(calls('ticket_detail')).toHaveLength(2)
})

test('Finish on a planned inspection asks for the outcome, and for the cost with the right', async () => {
  db.results.ticket_detail = { data: [{ ...working, ticket_type: 'planned' }], error: null }
  db.results.ticket = { data: [{ tenant_id: 'ta', obligation: { obligation_type: 'inspection' } }], error: null }
  await render('/tickets/t127', money)
  await press(a.finish)
  expect(container.querySelector('[name=outcome]')).not.toBeNull()
  expect(container.querySelector('[name=cost]')).not.toBeNull()
})

test('Finish after somebody else finished: says so, only Close is left, and the page reloads', async () => {
  db.results.ticket_detail = { data: [working], error: null }
  db.results.ticket = { data: [{ tenant_id: 'ta', obligation: null }], error: null }
  db.results.finish_ticket = { data: null, error: { code: '22023', message: 'not possible while the ticket is done' } }
  await render('/tickets/t127')
  await press(a.finish)
  await act(async () => ok().click())
  expect(dialog()!.querySelector('[role=alert]')!.textContent).toBe(t.service.errors.ticketChanged)
  expect(buttons(dialog()!)).toEqual([t.service.close])
  await press(t.service.close)
  expect(dialog()).toBeNull()
  expect(calls('ticket_detail')).toHaveLength(2)
})

test('a finished ticket says when, and links to the history only for people who can open it', async () => {
  db.results.ticket_detail = { data: [{ ...ticket, status: 'done', actions: ['comment'] }], error: null }
  db.results.ticket_timeline = { data: [{ id: 'e1', kind: 'done', actor_user_id: 'ravi', actor_name: 'Ravi', note: 'Seal replaced', data: { done_on: '2027-01-08' }, to_name: null, created_at: '2027-01-08T05:00:00Z' }], error: null }
  const line = () => container.querySelector('.ticket-done')!.textContent
  await render('/tickets/t127')
  expect(line()).toMatch(/^Finished on .*2027.*\.$/)
  expect(container.querySelector('a[href="/assets/a1?tab=service"]')).toBeNull()
  act(() => root.unmount())
  root = createRoot(container)
  await render('/tickets/t127', (dom, op) => dom === 'service_record' && op === 'view')
  expect(line()).toContain('The work is in the service history of Compressor 02.')
  act(() => root.unmount())
  root = createRoot(container)
  await render('/tickets/t127', (dom) => dom === 'service_record')
  expect(line()).toContain('service history of Compressor 02, and can be undone there.')
  expect(container.querySelector('a[href="/assets/a1?tab=service"]')).not.toBeNull()
})

test('timeline sentences', () => {
  const step = (over: Partial<Step>): Step => ({ id: 'e', kind: 'started', actor_user_id: 'ravi', actor_name: 'Ravi', note: null, data: {}, to_name: null, created_at: '', ...over })
  const say = (over: Partial<Step>, type = 'breakdown') => Object.values(stepText(step(over), type)).flat().join(' | ')
  expect(say({ kind: 'opened' })).toBe('Ravi reported a breakdown')
  expect(say({ kind: 'opened', data: { to: 'g1', rule_id: 'r1' }, to_name: 'Mechanical' })).toBe('Ravi reported a breakdown | A ticket rule gave it to Mechanical')
  expect(say({ kind: 'opened', data: { to: 'g1', rule_id: null }, to_name: 'Mechanical' })).toBe('Ravi reported a breakdown | No ticket rule fitted, so it went to Mechanical, the default group')
  expect(say({ kind: 'opened', data: { to: null, rule_id: null } })).toBe('Ravi reported a breakdown')
  expect(say({ kind: 'opened', actor_user_id: null, actor_name: null }, 'planned')).toBe('Opened for a planned service')
  expect(say({ kind: 'assigned', data: { from: null, to: 'ravi' }, to_name: 'Ravi' })).toBe('Ravi took the ticket')
  expect(say({ kind: 'assigned', data: { from: null, to: 'imran' }, to_name: 'Imran' })).toBe('Ravi assigned it to Imran')
  expect(say({ kind: 'backup', actor_user_id: null, actor_name: null, to_name: 'Meera' })).toBe('Given to the backup, Meera')
  expect(say({ kind: 'backup', actor_user_id: null, to_name: 'Meera', data: { to: 'm', reason: 'late' } })).toBe('Nobody had it in time, so it went to the backup, Meera')
  expect(say({ kind: 'fix_missed', actor_user_id: null })).toBe(t.ticket.timeline.fix_missed)
  expect(say({ kind: 'held', note: 'Waiting for a seal', actor_name: null })).toBe('Former member put it on hold | Waiting for a seal')
  expect(say({ kind: 'done', note: 'Seal replaced' })).toBe('Ravi finished the ticket | Seal replaced')
  expect(say({ kind: 'undone' })).toBe('Ravi undid the work, and the ticket is open again')
  expect(say({ kind: 'cancelled', actor_user_id: null, actor_name: null, data: { reopened_no: 126 as unknown as string } })).toBe('Cancelled, because T-126 for the same service is open again')
  // 12.8: opened by hand, and what the job does.
  const job = { actor_user_id: null, actor_name: null }
  expect(say({ kind: 'opened' }, 'planned')).toBe('Ravi opened it for a planned service')
  expect(say({ kind: 'cancelled', ...job, data: { reason: 'paused' } })).toBe('Cancelled, because the service is paused or the asset is not in use')
  expect(say({ kind: 'cancelled', ...job, data: { reason: 'removed' } })).toBe('Cancelled, because the service was removed')
  expect(say({ kind: 'reopened', ...job })).toBe('Opened again for a planned service')
  expect(say({ kind: 'edited', ...job, data: { from_due: '2027-01-07', to_due: '2027-02-11' } })).toBe('The due date of the service changed | Due date: 2027-01-07 → 2027-02-11')
  expect(say({ kind: 'edited', data: { from_priority: 'high', to_priority: 'low' } })).toBe('Ravi changed the ticket | Priority: High → Low')
})

test('an error the page does not know is not called a change by somebody else', () => {
  expect(ticketError({})).toEqual({ text: t.ticket.errors.failed, stale: false })
  expect(ticketError({ code: '42501' }).stale).toBe(true)
})

test('the list: Mine first, tab numbers, no create button', async () => {
  await render('/tickets')
  expect(calls('list_tickets')).toEqual([{ p_view: 'mine', p_limit: 51 }])
  expect([...container.querySelectorAll('[role=tab]')].map((b) => b.textContent)).toEqual(['Mine · 1', 'My groups · 6', 'Unassigned · 2', `All · ${t.assets.manyCount}`])
  expect(container.querySelector('a[href="/tickets/t131"]')!.textContent).toBe('Oil leak 131')
  for (const part of ['T-131 · Breakdown', 'Compressor 02', 'High', 'New', t.tickets.noGroup, t.tickets.noOne]) expect(container.querySelector('tbody')!.textContent).toContain(part)
  expect(container.querySelector('.btn-main')).toBeNull()
  await press('Unassigned · 2')
  expect(calls('list_tickets').at(-1)).toEqual({ p_view: 'unassigned', p_limit: 51 })
})

test('the list: a filter goes to the list and the counts and shows as a chip', async () => {
  await render('/tickets?view=all')
  await act(async () => container.querySelector<HTMLButtonElement>('[aria-controls=ticket-filters]')!.click())
  await fill('status', 'done')
  await fill('group_id', 'g2')
  expect(calls('list_tickets').at(-1)).toEqual({ p_view: 'all', p_status: 'done', p_group_id: 'g2', p_limit: 51 })
  expect(calls('ticket_counts').at(-1)).toEqual({ p_status: 'done', p_group_id: 'g2' })
  await act(async () => container.querySelector<HTMLButtonElement>('[aria-controls=ticket-filters]')!.click())
  expect([...container.querySelectorAll('.chip')].map((c) => c.textContent)).toEqual(['Status: Done×', 'Group: Pune electrical×'])
})

test('the list: Next sends the last row shown, Previous goes back', async () => {
  db.results.list_tickets = { data: Array.from({ length: 51 }, (_, i) => row(i + 1, { priority: 'medium' })), error: null }
  await render('/tickets')
  expect(container.querySelectorAll('tbody tr')).toHaveLength(50)
  await press(t.assets.next)
  expect(calls('list_tickets').at(-1)).toEqual({ p_view: 'mine', p_after_priority: 'medium', p_after_no: 50, p_limit: 51 })
  expect(container.textContent).toContain('Showing 51–100')
  await press(t.assets.previous)
  expect(calls('list_tickets').at(-1)).toEqual({ p_view: 'mine', p_limit: 51 })
})

test('filters and cursor', () => {
  expect(filterArgs({ q: '  ', type: '', priority: '', status: '', group_id: '' })).toEqual({})
  expect(nextCursor([row(1)])).toBeUndefined()
})

// Story 12.10. Times are moved around the real clock, because the page reads it when the ticket loads.
const hours = (h: number) => new Date(Date.now() + h * 3_600_000).toISOString()
const fact = (name: string) => [...container.querySelectorAll('.ticket-summary dt')].find((x) => x.textContent === name)?.nextElementSibling?.textContent
test.each([
  ['in time', { status: 'assigned', respond_by: hours(-1), responded_at: hours(-2), fix_by: hours(21.5) }, /Met$/, /in 21 h$/],
  ['late', { status: 'in_progress', respond_by: hours(-5), responded_at: hours(-2), fix_by: hours(-3.1) }, /Late$/, /late by 3 h 6 min$/],
  ['new', { status: 'new', respond_by: hours(1.2), fix_by: hours(100) }, /in 1 h 1[12] min$/, /in 4 d$/],
  ['on hold, past the target by now', { status: 'on_hold', respond_by: hours(-60), responded_at: hours(-61), fix_by: hours(-1), held_at: hours(-50) }, /Met$/, /^Paused while on hold $/],
  ['on hold, late before it', { status: 'on_hold', fix_by: hours(-60), held_at: hours(-50) }, /^—$/, /^Paused while on hold Late$/],
  ['done late', { status: 'done', fix_by: hours(-60), finished_at: hours(-50) }, /^—$/, /Late$/],
  ['cancelled', { status: 'cancelled', respond_by: hours(-60), fix_by: hours(-60) }, /^—$/, /^—$/],
])('the targets on the ticket page: %s', async (_name, over, respond, fix) => {
  db.results.ticket_detail = { data: [{ ...ticket, ...over }], error: null }
  await render('/tickets/t127')
  expect(fact(t.ticket.sla.respondBy)).toMatch(respond)
  expect(fact(t.ticket.sla.fixBy)).toMatch(fix)
})

test('the list marks a late ticket', async () => {
  db.results.list_tickets = { data: [row(1, { respond_by: hours(-1.5) }), row(2, { respond_by: hours(3.5) })], error: null }
  await render('/tickets')
  expect([...container.querySelectorAll('.c-due')].map((c) => c.textContent)).toEqual(['Respond late 1 h', 'Respond in 3 h'])
  expect(container.querySelectorAll('.c-due .late')).toHaveLength(1)
})
