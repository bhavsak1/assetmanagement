// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { SettingsPage } from './Settings'
import { t } from './i18n'

const db = vi.hoisted(() => ({
  tables: {} as Record<string, unknown[]>,
  fail: '',
  rpc: [] as { fn: string; args: Record<string, unknown> }[],
  answers: {} as Record<string, unknown>,
  updates: [] as unknown[],
}))

vi.mock('./supabase', () => {
  const chain = (table: string) => {
    const q: Record<string, unknown> = {}
    let updated = false
    for (const m of ['select', 'eq', 'is', 'order', 'lte', 'or', 'limit']) q[m] = () => q
    q.update = (v: unknown) => {
      db.updates.push(v)
      updated = true
      return q
    }
    q.then = (resolve: (v: unknown) => void) =>
      resolve(updated ? db.answers.update : { data: db.tables[table] ?? [], error: db.fail === table ? { code: 'x' } : null })
    return q
  }
  const rpc = (fn: string, args: Record<string, unknown>) => {
    db.rpc.push({ fn, args })
    return Promise.resolve(db.answers[fn] ?? { data: null, error: null })
  }
  const auth = { getSession: () => Promise.resolve({ data: { session: { access_token: 'tok' } } }) }
  return { supabase: { from: chain, rpc, auth } }
})

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
const r = t.settings.rules
const rule = (id: string, over = {}) => ({
  id, is_active: true, ticket_type: null, category_id: null, location_id: null, criticality: null, obligation_type: null, assignment_group_id: 'g1', lead_days: null, ...over,
})
let root: Root
let container: HTMLDivElement

beforeEach(() => {
  vi.useFakeTimers()
  container = document.createElement('div')
  document.body.append(container)
  root = createRoot(container)
  db.fail = ''
  db.rpc = []
  db.updates = []
  db.tables = {
    ticket_rule: [
      rule('r1', { ticket_type: 'breakdown', location_id: 'pune' }),
      rule('r2', { ticket_type: 'planned', category_id: 'comp', obligation_type: 'calibration', lead_days: 14 }),
      rule('r3', { criticality: 'A', assignment_group_id: 'g3', is_active: false }),
    ],
    ticket_setting: [{ default_group_id: 'g2', default_lead_days: 10 }],
    assignment_group: [
      { id: 'g1', name: 'Pune mechanical', is_active: true },
      { id: 'g2', name: 'Stores', is_active: true },
      { id: 'g3', name: 'Old team', is_active: false },
    ],
    asset_category: [{ id: 'util', parent_id: null, name: 'Utilities', is_active: true }, { id: 'comp', parent_id: 'util', name: 'Compressors', is_active: true }],
    location: [{ id: 'pune', parent_id: null, name: 'Pune', active: true }],
  }
  db.answers = { save_ticket_rule: { data: 'r1', error: null }, count_rule_services: { data: 23, error: null }, update: { data: [{ id: 'r1' }], error: null } }
})
afterEach(() => {
  act(() => root.unmount())
  container.remove()
  vi.useRealTimers()
  vi.unstubAllGlobals()
})

// As a Planner or Plant Manager without tenant settings; the second tab is the rules.
const render = async (manage = true) => {
  await act(async () => root.render(<SettingsPage tenantId="ta" canView={false} canManage={false} canViewGroups canManageGroups={manage} />))
  await act(async () => button(t.settings.tabs.rules)!.click())
}
const button = (text: string) => [...document.querySelectorAll('button')].find((b) => b.textContent === text || b.getAttribute('aria-label') === text)
const press = (text: string) => act(async () => button(text)!.click())
const field = (name: string) => container.querySelector<HTMLInputElement | HTMLSelectElement>(`.rule-form [name="${name}"]`)
const set = (name: string, value: string) =>
  act(async () => {
    const el = field(name)!
    Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el) as object, 'value')!.set!.call(el, value)
    el.dispatchEvent(new Event(el.tagName === 'SELECT' ? 'change' : 'input', { bubbles: true }))
  })
const save = () => act(async () => container.querySelector<HTMLFormElement>('.rule-form')!.requestSubmit())
const count = () => act(async () => void (await vi.advanceTimersByTimeAsync(300)))
const calls = (fn: string) => db.rpc.filter((c) => c.fn === fn).map((c) => c.args)
const alertText = () => container.querySelector('[role=alert]')?.textContent
const rows = () => [...container.querySelectorAll('tbody tr')].map((tr) => [...tr.querySelectorAll('td')].slice(0, 4).map((td) => td.textContent))

test('view only: the list with the default last, and nothing to change', async () => {
  await render(false)
  const [give, days] = [`${r.col.give}: `, `${r.col.days}: `]
  expect(rows()).toEqual([
    ['1', 'Breakdown · Pune', `${give}Pune mechanical`, '—'],
    ['2', 'Planned · Compressors · Calibration', `${give}Pune mechanical`, `${days}14`],
    ['3', `Any type · Criticality A${r.off}`, `${give}Old team`, `${days}10 (default)`],
    ['', `${r.everythingElse}${r.default}`, `${give}Stores`, `${days}10`],
  ])
  expect(container.querySelectorAll('.card button, form, input, select')).toHaveLength(0)
  expect(button(r.add)).toBeUndefined()
  expect(container.textContent).toContain(r.plannedHint)
})

test('a failed load says so and shows no list', async () => {
  db.fail = 'location'
  await render()
  expect(alertText()).toBe(r.errors.load)
  expect(container.querySelector('table')).toBeNull()
})

test('a new rule: needs a group, hides what is for planned tickets, and never sends it', async () => {
  await render()
  await press(r.add)
  expect(document.activeElement?.textContent).toBe(r.add)
  expect([...(field('group') as HTMLSelectElement).options].map((o) => o.textContent)).toEqual([r.chooseGroup, 'Pune mechanical', 'Stores'])
  expect([...(field('category') as HTMLSelectElement).options].map((o) => o.textContent)).toEqual([r.anyCategory, 'Utilities, and all below', '— Compressors'])
  await save()
  expect(alertText()).toBe(r.errors.noGroup)
  await set('service', 'inspection')
  await set('days', '400')
  await set('group', 'g1')
  await save()
  expect(alertText()).toBe(r.errors.days)
  await set('type', 'breakdown')
  for (const f of ['service', 'days']) expect(field(f)).toBeNull()
  expect(container.querySelector('.count')).toBeNull()
  await set('category', 'comp')
  await set('location', 'pune')
  await save()
  expect(calls('save_ticket_rule')).toEqual([
    {
      p_id: undefined, p_assignment_group_id: 'g1', p_is_active: true, p_ticket_type: 'breakdown', p_category_id: 'comp', p_location_id: 'pune',
      p_criticality: undefined, p_obligation_type: undefined, p_lead_days: undefined,
    },
  ])
  // It is now the saved rule, with its place.
  expect(container.querySelector('#rule-title')!.textContent).toBe('Rule 1')
  expect(container.querySelector('.save-ok')!.textContent).toContain(r.saved)
})

test('an edit shows the live count of the conditions in the form, and keeps an inactive group', async () => {
  await render()
  await press('Edit rule 2')
  expect(container.querySelector('.count')!.textContent).toContain(r.counting)
  await count()
  expect(calls('count_rule_services').at(-1)).toEqual({ p_category_id: 'comp', p_location_id: undefined, p_criticality: undefined, p_obligation_type: 'calibration' })
  expect(container.querySelector('.count')!.textContent).toBe('23 services fit this rule now.' + r.countHint)
  db.answers.count_rule_services = { data: 1, error: null }
  await set('criticality', 'B')
  expect(container.querySelector('.count')!.textContent).not.toContain('23')
  await count()
  expect(container.querySelector('.count')!.textContent).toContain(r.countOne)
  // No right to see services: no number.
  db.answers.count_rule_services = { data: null, error: null }
  await set('criticality', 'C')
  await count()
  expect(container.querySelector('.count')).toBeNull()

  await press('Edit rule 3')
  expect((field('group') as HTMLSelectElement).selectedOptions[0]!.textContent).toBe('Old team (inactive)')
  db.answers.save_ticket_rule = { data: null, error: { code: '23514' } }
  await act(async () => field('on')!.click())
  await save()
  expect(calls('save_ticket_rule').at(-1)).toMatchObject({ p_id: 'r3', p_is_active: true, p_criticality: 'A' })
  expect(alertText()).toBe(r.errors.group)
})

test('a place this person cannot see stays a condition and is not shown as any', async () => {
  db.tables.location = []
  await render()
  expect(rows()[0]![1]).toBe(`Breakdown · ${r.unknown}`)
  await press('Edit rule 1')
  expect((field('location') as HTMLSelectElement).selectedOptions[0]!.textContent).toBe(r.unknown)
  await save()
  expect(calls('save_ticket_rule')[0]).toMatchObject({ p_location_id: 'pune' })
})

test('up and down name both rules, keep the focus, and a changed order is reloaded', async () => {
  await render()
  expect(button('Move rule 1 up')!.disabled).toBe(true)
  expect(button('Move rule 3 down')!.disabled).toBe(true)
  const [a, b, c] = db.tables.ticket_rule as [unknown, unknown, unknown]
  db.tables.ticket_rule = [b, a, c]
  await press('Move rule 2 up')
  expect(calls('swap_ticket_rules')).toEqual([{ p_upper_id: 'r1', p_lower_id: 'r2' }])
  expect(rows()[0]![1]).toContain('Planned')
  expect(container.querySelector('[role=status]')!.textContent).toBe('Moved to place 1.')
  // Up is off at the top, so the focus is on the same rule's other arrow.
  expect(document.activeElement).toBe(button('Move rule 1 down'))

  db.answers.swap_ticket_rules = { data: null, error: { code: '22023' } }
  db.tables.ticket_rule = [c, b, a]
  await press('Move rule 2 down')
  expect(calls('swap_ticket_rules')[1]).toEqual({ p_upper_id: 'r1', p_lower_id: 'r3' })
  expect(alertText()).toBe(r.errors.order)
  expect(rows()[0]![1]).toContain('Criticality A')
})

test('delete asks first; a rule someone else deleted is explained', async () => {
  await render()
  await press('Edit rule 1')
  await press(r.delete)
  expect(document.querySelector('[role=dialog]')!.textContent).toContain('Delete rule 1?')
  await press(t.dialog.cancel)
  expect(db.updates).toEqual([])
  await press(r.delete)
  await act(async () => document.querySelector<HTMLButtonElement>('[role=dialog] [type=submit]')!.click())
  expect(db.updates).toEqual([{ deleted_at: expect.any(String) as string }])
  expect(container.querySelector('.rule-form')).toBeNull()
  expect(alertText()).toBeUndefined()

  db.answers.update = { data: [], error: null }
  await press('Edit rule 1')
  await press(r.delete)
  await act(async () => document.querySelector<HTMLButtonElement>('[role=dialog] [type=submit]')!.click())
  expect(alertText()).toBe(r.errors.gone)
})

test('the default: no order, no delete, and it may have no group', async () => {
  await render()
  await press(r.editDefault)
  expect(button(r.delete)).toBeUndefined()
  expect(field('days')!.value).toBe('10')
  await set('days', '')
  await save()
  expect(alertText()).toBe(r.errors.days)
  await set('days', '5')
  await set('group', '')
  await save()
  expect(calls('save_ticket_default')).toEqual([{ p_default_lead_days: 5, p_default_group_id: undefined }])
})

test('the switch: off, on, a refusal, and off again', async () => {
  await render()
  const box = () => container.querySelector<HTMLInputElement>('[role=switch]')!
  const hint = () => container.querySelector('#auto-hint')!.textContent
  const click = () => act(async () => box().click())
  expect(box().checked).toBe(false)
  expect(hint()).toBe(r.auto.off)
  db.answers.set_auto_tickets = { data: '2027-01-02', error: null }
  await click()
  expect(calls('set_auto_tickets')).toEqual([{ p_on: true }])
  expect(box().checked).toBe(true)
  expect(hint()).toContain('Services due before 2027-01-02 are left out')
  db.answers.set_auto_tickets = { data: null, error: { code: '42501' } }
  await click()
  expect(alertText()).toBe(r.auto.noPermission)
  expect(box().checked).toBe(true)
  db.answers.set_auto_tickets = { data: null, error: null }
  await click()
  expect(calls('set_auto_tickets').at(-1)).toEqual({ p_on: false })
  expect(box().checked).toBe(false)
  expect(hint()).toBe(r.auto.off)
})

test('the switch is already on: who may only look reads it, without the switch', async () => {
  db.tables.ticket_setting = [{ default_group_id: null, default_lead_days: 7, auto_create_from: '2026-12-30' }]
  await render(false)
  expect(container.querySelector('[role=switch]')).toBeNull()
  expect(container.querySelector('#auto-hint')!.textContent).toContain('On since 2026-12-30')
  expect(container.textContent).toContain(r.plannedHint)
})

// ---- 12.13: a rule in plain English
const p = r.plain
const box = () => container.querySelector<HTMLTextAreaElement>('textarea[name=sentence]')
const addOn = () => (db.tables.tenant_entitlement = [{ id: 'e1' }])
const reply = (status: number, body: unknown) => {
  const fetch = vi.fn(() => Promise.resolve(new Response(JSON.stringify(body), { status })))
  vi.stubGlobal('fetch', fetch)
  return fetch
}
const fillIn = async (text: string) => {
  await act(async () => {
    Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value')!.set!.call(box(), text)
    box()!.dispatchEvent(new Event('input', { bubbles: true }))
  })
  await press(p.fill)
}
const marked = () => [...container.querySelectorAll('.rule-form label.field')].filter((l) => l.querySelector('.tag')?.textContent === t.aiDraft.tag).map((l) => l.querySelector<HTMLInputElement>('select, input')!.name)
const leftOut = () => [...container.querySelectorAll('.left-out li')].map((li) => li.textContent)
const SENTENCE = 'For compressors in Pune, open a ticket 10 days before and give it to Pune mechanical'

test('plain English: only with the add-on and the right to change rules', async () => {
  await render()
  expect(box()).toBeNull()
  addOn()
  act(() => root.unmount())
  root = createRoot(container)
  await render(false)
  expect(box()).toBeNull()
})

test('plain English, review point: the form is filled in and marked, and only Save rule saves', async () => {
  addOn()
  const fetch = reply(200, {
    ai_call_id: 'c1', values: { ticket_type: 'planned', category_id: 'comp', location_id: 'pune', assignment_group_id: 'g1', lead_days: '10' },
    names: { category_id: 'compressors', location_id: 'Pune', assignment_group_id: 'Pune mechanical' }, left_out: [],
  })
  await render()
  await fillIn(SENTENCE)
  expect(fetch).toHaveBeenCalledExactlyOnceWith(expect.stringContaining('/ai/ticket-rule'), expect.objectContaining({ body: JSON.stringify({ sentence: SENTENCE }) }))
  expect(container.querySelector('#rule-title')!.textContent).toBe(r.add)
  expect(['type', 'category', 'location', 'criticality', 'service', 'group', 'days'].map((k) => field(k)!.value)).toEqual(['planned', 'comp', 'pune', '', '', 'g1', '10'])
  expect(marked()).toEqual(['type', 'category', 'location', 'group', 'days'])
  expect(container.querySelector('.rule-form')!.textContent).toContain('From “compressors”')
  expect(container.querySelector('.rule-form')!.textContent).toContain(SENTENCE)
  expect(leftOut()).toEqual([])
  expect(calls('save_ticket_rule')).toEqual([])
  // Every field stays editable, and an edited one is no longer AI's.
  await set('days', '5')
  expect(marked()).not.toContain('days')
  await save()
  expect(document.querySelector('[role=dialog]')).toBeNull()
  expect(calls('save_ticket_rule')).toEqual([
    { p_id: undefined, p_assignment_group_id: 'g1', p_is_active: true, p_ticket_type: 'planned', p_category_id: 'comp', p_location_id: 'pune', p_criticality: undefined, p_obligation_type: undefined, p_lead_days: 5 },
  ])
  expect(container.querySelector('.save-ok')).not.toBeNull()
  expect(marked()).toEqual([])
})

test('plain English: what was left out is listed, and saving without it is asked', async () => {
  addOn()
  reply(200, {
    ai_call_id: 'c2', values: { category_id: 'comp' }, names: { category_id: 'compressors' },
    left_out: [
      { field: 'location_id', text: 'Plant 3', reason: 'close', options: ['Plant 1'] },
      { text: 'give it to the night shift', reason: 'unsupported' },
    ],
  })
  await render()
  await fillIn('For compressors in Plant 3, give it to the night shift')
  expect(leftOut()).toEqual(['Location: nothing is called “Plant 3”. Closest: Plant 1.', 'Not supported: “give it to the night shift”.'])
  await save()
  expect([...container.querySelectorAll('.rule-form .login-error')].map((x) => x.textContent)).toEqual([r.errors.noGroup])
  await set('group', 'g1')
  await save()
  expect(document.querySelector('[role=dialog]')!.textContent).toContain('Plant 3')
  await press(t.dialog.cancel)
  expect(calls('save_ticket_rule')).toEqual([])
  // Picking a place settles that part; the unsupported one stays.
  await set('location', 'pune')
  expect(leftOut()).toEqual(['Not supported: “give it to the night shift”.'])
  await save()
  await act(async () => document.querySelector<HTMLButtonElement>('[role=dialog] [type=submit]')!.click())
  expect(calls('save_ticket_rule')).toHaveLength(1)
  // A new rule by hand starts empty.
  await press(r.add)
  expect([marked(), leftOut(), field('category')!.value]).toEqual([[], [], ''])
})

test('plain English: a failure keeps the sentence, and the form by hand still works', async () => {
  addOn()
  await render()
  const error = () => container.querySelector('form[aria-labelledby=plain-title] [role=alert]')?.textContent
  await press(p.fill)
  expect(error()).toBe(p.errors.bad_question)
  for (const [status, code, text] of [
    [503, 'ai_off', p.errors.ai_off], [403, 'ai_not_licensed', p.errors.ai_not_licensed], [429, 'ai_cap_reached', p.errors.ai_cap_reached],
    [502, 'ai_failed', p.errors.ai_failed], [404, 'Not Found', p.errors.failed],
  ] as const) {
    reply(status, { error: code })
    await fillIn(SENTENCE)
    expect(error()).toBe(text)
  }
  vi.stubGlobal('fetch', vi.fn(() => Promise.reject(new TypeError('offline'))))
  await fillIn(SENTENCE)
  expect(error()).toBe(p.errors.failed)
  expect(box()!.value).toBe(SENTENCE)
  expect(container.querySelector('.rule-form')).toBeNull()
  await press(r.add)
  await set('group', 'g1')
  await save()
  expect(calls('save_ticket_rule')).toHaveLength(1)
})
