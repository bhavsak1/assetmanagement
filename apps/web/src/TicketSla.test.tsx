// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { t } from './i18n'
import { TicketSlaTab } from './TicketSla'
import { dueText, timeSpan } from './Tickets'

const db = vi.hoisted(() => ({ rows: [] as unknown[], loadError: null as unknown, saveError: null as unknown, rpc: [] as { fn: string; args: Record<string, unknown> }[] }))
vi.mock('./supabase', () => ({
  supabase: {
    from: () => ({ select: () => Promise.resolve({ data: db.rows, error: db.loadError }) }),
    rpc: (fn: string, args: Record<string, unknown>) => {
      db.rpc.push({ fn, args })
      return Promise.resolve({ data: null, error: db.saveError })
    },
  },
}))

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
const s = t.settings.sla
let root: Root
let container: HTMLDivElement
beforeEach(() => {
  container = document.createElement('div')
  document.body.append(container)
  root = createRoot(container)
  Object.assign(db, { rows: [], loadError: null, saveError: null, rpc: [] })
})
afterEach(() => {
  act(() => root.unmount())
  container.remove()
})
const render = (canManage = true) => act(async () => root.render(<TicketSlaTab canManage={canManage} />))
const input = (name: string) => container.querySelector<HTMLInputElement>(`[name="${name}"]`)!
const fill = (name: string, value: string) =>
  act(async () => {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(input(name), value)
    input(name).dispatchEvent(new Event('input', { bubbles: true }))
  })
const save = () => act(async () => container.querySelector<HTMLButtonElement>('[type=submit]')!.click())
const alert = () => container.querySelector('[role=alert]')?.textContent

test('no row yet: the defaults, and Save sends all six', async () => {
  await render()
  expect([...container.querySelectorAll('input')].map((i) => i.value)).toEqual(['4', '24', '24', '24', '72', '168'])
  await fill('fix_high_hours', '12')
  await save()
  expect(db.rpc).toEqual([{ fn: 'save_ticket_sla', args: { p_respond_breakdown: 4, p_respond_planned: 24, p_respond_request: 24, p_fix_high: 12, p_fix_medium: 72, p_fix_low: 168 } }])
  expect(container.querySelector('[role=status]')?.textContent).toContain(s.saved)
  await fill('fix_high_hours', '13')
  expect(container.querySelector('[role=status]')).toBeNull()
})

test.each(['', '0', '2161', '1.5', '-4'])('hours "%s" are refused and not sent', async (v) => {
  await render()
  await fill('fix_low_hours', v)
  await save()
  expect(alert()).toBe(s.errors.hours)
  expect(input('fix_low_hours').getAttribute('aria-invalid')).toBe('true')
  expect(db.rpc).toEqual([])
})

test('who may only look sees the saved hours, no Save and no switch', async () => {
  db.rows = [{ respond_breakdown_hours: 2, respond_planned_hours: 30, respond_request_hours: 40, fix_high_hours: 50, fix_medium_hours: 60, fix_low_hours: 70 }]
  await render(false)
  expect([...container.querySelectorAll('input')].map((i) => i.value)).toEqual(['2', '30', '40', '50', '60', '70'])
  expect([...container.querySelectorAll('fieldset')].every((f) => f.disabled)).toBe(true)
  expect(container.querySelector('button, [role=switch]')).toBeNull()
})

test('load and save errors show', async () => {
  db.saveError = { code: '42501' }
  await render()
  await save()
  expect(alert()).toBe(s.errors.noPermission)
  db.loadError = { code: 'x' }
  act(() => root.unmount())
  root = createRoot(container)
  await render()
  expect(alert()).toBe(s.errors.load)
  expect(container.querySelector('input')).toBeNull()
})

const H = 3_600_000
test('a length of time: the largest unit, and minutes for a few hours when asked', () => {
  expect([timeSpan(0), timeSpan(59 * 60_000), timeSpan(H), timeSpan(-47.9 * H), timeSpan(48 * H), timeSpan(100 * H)]).toEqual(['0 min', '59 min', '1 h', '47 h', '2 d', '4 d'])
  expect([timeSpan(H * (1 + 1 / 6), true), timeSpan(3 * H, true), timeSpan(21.5 * H, true)]).toEqual(['1 h 10 min', '3 h', '21 h'])
})

test('the Due column: respond while new, then fix; a missed fix first; on hold stands still', () => {
  const now = Date.parse('2027-01-08T10:00:00Z')
  const at = (h: number) => new Date(now + h * H).toISOString()
  const due = (status: string, respond: number | null, fix: number | null, held?: number) =>
    dueText({ status, respond_by: respond === null ? null : at(respond), fix_by: fix === null ? null : at(fix), held_at: held === undefined ? null : at(held) }, now)
  expect(due('new', 3, 24)).toEqual({ text: 'Respond in 3 h' })
  expect(due('new', -1, 24)).toEqual({ text: 'Respond late 1 h', tone: 'late' })
  expect(due('new', 3, -50)).toEqual({ text: 'Fix late 2 d', tone: 'late' })
  expect(due('assigned', -1, 21)).toEqual({ text: 'Fix in 21 h' })
  expect(due('in_progress', null, -3)).toEqual({ text: 'Fix late 3 h', tone: 'late' })
  expect(due('on_hold', -30, -3, -5)).toEqual({ text: 'Paused', tone: 'muted' })
  expect(due('on_hold', -30, -9, -5)).toEqual({ text: 'Fix late 4 h', tone: 'late' })
  for (const s of ['done', 'cancelled']) expect(due(s, -3, -3)).toEqual({ text: '—', tone: 'muted' })
  expect(due('new', null, null)).toEqual({ text: '—', tone: 'muted' })
})
