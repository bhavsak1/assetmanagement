// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { MemoryRouter, Route, Routes } from 'react-router'
import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { actionError, AssetDetailPage, changes, historyTitle, moreCursor, summary, visibleTabs, type History } from './AssetDetail'
import { t } from './i18n'

const db = vi.hoisted(() => ({
  results: {} as Record<string, unknown>,
  rpc: [] as { fn: string; args: Record<string, unknown> }[],
}))

// Chain mock: awaiting a table query gives its result; rpc calls are recorded.
vi.mock('./supabase', () => {
  const chain = (table: string) => {
    const q: Record<string, unknown> = {}
    for (const m of ['select', 'eq', 'is', 'order', 'in']) q[m] = () => q
    q.then = (resolve: (v: unknown) => void) => resolve(db.results[table] ?? { data: [], error: null })
    return q
  }
  const rpc = (fn: string, args: Record<string, unknown>) => {
    db.rpc.push({ fn, args })
    const r = db.results[fn]
    return Promise.resolve(typeof r === 'function' ? (r as (a: unknown) => unknown)(args) : (r ?? { data: [], error: null }))
  }
  return { supabase: { from: chain, rpc, auth: { getSession: async () => ({ data: { session: null } }) } } }
})

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })

const row = (n: number, over: Partial<History> = {}): History => ({
  id: `h${n}`,
  occurred_at: new Date(Date.UTC(2026, 9, 22, 10, 0, 100 - n)).toISOString(),
  action: 'update',
  actor_type: 'user',
  actor_name: 'Test User',
  old_data: { name: `Pump ${n}` },
  new_data: { name: `Pump ${n + 1}` },
  hidden_fields: [],
  ...over,
})

const label = (k: string) => k
const show = (_k: string, v: unknown) => (v === undefined || v === null ? '—' : String(v))

test('changes: changed fields old → new, custom keys, masked fields; bookkeeping columns skipped', () => {
  const r = row(1, {
    old_data: { name: 'A', updated_at: 'x', custom_values: { head_m: 30, rpm: 5 } },
    new_data: { name: 'B', updated_at: 'y', custom_values: { head_m: 31, rpm: 5 } },
    hidden_fields: ['purchase_value', 'custom.cost_rate'],
  })
  expect(changes(r, label, show)).toEqual([
    { field: 'name', from: 'A', to: 'B' },
    { field: 'custom.head_m', from: '30', to: '31' },
    { field: 'purchase_value', hidden: true },
    { field: 'custom.cost_rate', hidden: true },
  ])
  // 3.7: the tenant status line replaces the system status line of the same row.
  const st = row(2, { old_data: { status: 'active', status_id: 's1' }, new_data: { status: 'inactive', status_id: 's2' } })
  expect(changes(st, label, show).map((c) => c.field)).toEqual(['status_id'])
})

test('changes: a create lists only the values that were set', () => {
  const r = row(1, { action: 'insert', old_data: null, new_data: { id: 'a', name: 'A', model: null, custom_values: {} } })
  expect(changes(r, label, show)).toEqual([{ field: 'name', from: '—', to: 'A' }])
  expect(historyTitle(r)).toBe(t.assetDetail.history.created)
  expect(historyTitle(row(2, { new_data: { status: 'inactive', status_changed_at: 'x' } }))).toBe(t.assetDetail.history.statusChanged)
  expect(historyTitle(row(3))).toBe(t.assetDetail.history.updated)
  expect(historyTitle(row(4, { new_data: { location_id: 'l2', location_reason: 'Moved' } }))).toBe(t.assetDetail.history.transferred)
})

test('moreCursor: only after a full page, from the last row shown', () => {
  const page = Array.from({ length: 51 }, (_, i) => row(i))
  expect(moreCursor(page)).toEqual({ p_before: page[49]!.occurred_at, p_before_id: 'h49' })
  expect(moreCursor(page.slice(0, 50))).toBeUndefined()
})

let container: HTMLDivElement
let root: Root

beforeEach(() => {
  db.rpc = []
  db.results = {
    asset_view: {
      data: [
        {
          id: 'a1', tenant_id: 'ta', tag: 'PNE-0412', name: 'CNC Lathe 04', category_id: 'c1', location_id: 'l2', status: 'active',
          status_reason: null, status_changed_at: null, quantity: 1, parent_asset_id: null, criticality: 'A', serial_number: 'SN1',
          manufacturer: 'Make', model: 'M1', purchase_date: '2026-01-05', purchase_value: null, purchase_currency: null,
          in_service_date: null, custom_values: { head_m: 30 }, created_at: '', updated_at: '', created_by: null, updated_by: null,
        },
      ],
      error: null,
    },
    asset_category: { data: [{ id: 'c1', parent_id: null, name: 'Machine tools', is_active: true }], error: null },
    location: { data: [{ id: 'l1', parent_id: null, name: 'Plant 1' }, { id: 'l2', parent_id: 'l1', name: 'Bay 3' }], error: null },
    field_definition: {
      data: [
        { id: 'f1', key: 'head_m', label: 'Head', unit: 'm', type: 'number', category_id: null, is_active: true, deleted_at: null, sort_order: 1, security_domain_id: 'd-core' },
        { id: 'f2', key: 'cost_rate', label: 'Cost rate', unit: null, type: 'number', category_id: null, is_active: true, deleted_at: null, sort_order: 2, security_domain_id: 'd-fin' },
      ],
      error: null,
    },
    field_domains: { data: [{ id: 'd-core', code: 'asset_core' }, { id: 'd-fin', code: 'asset_financials' }], error: null },
    tenant: { data: [{ time_zone: 'Asia/Kolkata' }], error: null },
  }
  container = document.createElement('div')
  document.body.append(container)
  root = createRoot(container)
})

afterEach(() => {
  act(() => root.unmount())
  container.remove()
})

async function render(grants: string[], url = '/assets/a1') {
  const can = (domain: string, op: string) => grants.includes(`${domain}.${op}`)
  await act(async () =>
    root.render(
      <MemoryRouter initialEntries={[url]}>
        <Routes>
          <Route path="/assets/:assetId" element={<AssetDetailPage can={can} />} />
        </Routes>
      </MemoryRouter>,
    ),
  )
}
const button = (text: string) => [...container.querySelectorAll('button')].find((b) => b.textContent === text)!

test('overview: paths, status tag, masked money and custom field show as Hidden, no Edit without update', async () => {
  await render(['asset_core.view'])
  expect(container.querySelector('h1')?.textContent).toContain('CNC Lathe 04')
  expect(container.querySelector('.tag.status.ok')?.textContent).toBe(t.assets.statuses.active)
  expect(container.textContent).toContain('Plant 1 › Bay 3')
  expect(container.textContent).toContain('30')
  expect([...container.querySelectorAll('.kv .tag')].map((x) => x.textContent)).toEqual([t.assetDetail.hidden, t.assetDetail.hidden])
  expect(container.textContent).not.toContain(t.assetDetail.edit)
  // 11.3: tabs the user cannot open are not drawn; BOM is gone until BL-2.
  expect(button(t.assetDetail.tabs.coverage)).toBeUndefined()
  expect(button(t.assetDetail.tabs.attachments)).toBeUndefined()
  expect([...container.querySelectorAll('[role="tab"]')].map((b) => b.textContent)).toEqual([t.assetDetail.tabs.overview, t.assetDetail.tabs.audit])
  expect(container.textContent).not.toContain('BOM')
})

// The grants are the starter groups' (12.2). A read-only company takes every right but view away (App.tsx).
test.each([
  ['Reporter', ['asset_core.view', 'ticket.view', 'ticket.create'], 'btn btn-main'],
  ['Technician', ['asset_core.view', 'ticket.view', 'ticket.create', 'ticket.work'], 'btn btn-main'],
  ['Planner', ['asset_core.view', 'asset_core.update', 'ticket.view', 'ticket.create', 'ticket.work', 'ticket.manage'], 'btn'],
  ['Auditor', ['asset_core.view', 'ticket.view'], undefined],
  ['no ticket right', ['asset_core.view', 'asset_core.update'], undefined],
])('12.5 Report a problem: %s', async (_who, grants, className) => {
  await render(grants)
  const link = container.querySelector('a[href="/assets/a1/report"]')
  expect(link?.className).toBe(className)
  if (link) expect(link.textContent).toBe(t.report.title)
  // One main button at most, and Edit keeps it.
  const main = [...container.querySelectorAll('.page-head .btn-main')].map((x) => x.textContent)
  expect(main).toEqual(grants.includes('asset_core.update') ? [t.assetDetail.edit] : link ? [t.report.title] : [])
})

test('12.5 a disposed asset takes no new ticket, so no button', async () => {
  const r = db.results.asset_view as { data: Record<string, unknown>[] }
  db.results.asset_view = { data: [{ ...r.data[0], status: 'disposed' }], error: null }
  await render(['asset_core.view', 'ticket.view', 'ticket.create'])
  expect(container.querySelector('h1')).not.toBeNull()
  expect(container.querySelector('a[href="/assets/a1/report"]')).toBeNull()
})

test('12.6 ?tab=service opens the service history, also when the rights load after the page', async () => {
  const on = () => container.querySelector('[role=tab][aria-selected=true]')!.textContent
  await render(['asset_core.view'], '/assets/a1?tab=service')
  expect(on()).toBe(t.assetDetail.tabs.overview)
  await render(['asset_core.view', 'service_record.view'], '/assets/a1?tab=service')
  expect(on()).toBe(t.assetDetail.tabs.service)
  await act(async () => button(t.assetDetail.tabs.audit).click())
  expect(on()).toBe(t.assetDetail.tabs.audit)
})

test('11.3 visibleTabs: each tab needs view on its domain; Overview and Audit always', () => {
  expect(visibleTabs(() => false)).toEqual(['overview', 'audit'])
  expect(visibleTabs((d) => d === 'coverage_contract')).toEqual(['overview', 'coverage', 'audit'])
  expect(visibleTabs((_d, op) => op === 'view')).toEqual(['overview', 'coverage', 'obligations', 'service', 'attachments', 'audit'])
  expect(visibleTabs((_d, op) => op === 'update')).toEqual(['overview', 'audit'])
})

test('11.3 summary: next due among active obligations, latest done of any, best coverage line', () => {
  const ob = (over: Record<string, unknown>) => ({ is_active: true, next_due_date: '2026-12-01', last_done_date: null, ...over }) as never
  const s = summary(
    [ob({ name: 'paused', is_active: false, next_due_date: '2026-11-01', last_done_date: '2026-10-30' }), ob({ name: 'b', next_due_date: '2026-12-05', last_done_date: '2026-09-01' }), ob({ name: 'a' })],
    [{ status: 'expired', end_date: '2026-01-01' }, { status: 'active', end_date: '2027-01-01' }] as never,
  )
  expect((s.next as { name: string } | undefined)?.name).toBe('a')
  expect(s.last).toBe('2026-10-30')
  expect(s.best?.status).toBe('active')
  expect(summary([], [])).toEqual({ next: undefined, last: undefined, best: undefined })
})

test('11.3 summary strip: shown with obligation or coverage view, not without', async () => {
  db.results.obligation = { data: [{ id: 'o1', name: 'Quarterly service', is_active: true, next_due_date: '2026-12-01', last_done_date: '2026-09-01', due_state: 'overdue' }], error: null }
  await render(['asset_core.view'])
  expect(container.querySelector('.summary')).toBeNull()
  act(() => root.unmount())
  root = createRoot(container)
  await render(['asset_core.view', 'obligation.view'])
  const strip = container.querySelector('.summary')!.textContent
  expect(strip).toContain(t.assetDetail.summary.nextService)
  expect(strip).toContain(t.obligations.states.overdue)
  expect(strip).toContain(t.assetDetail.summary.lastService)
  expect(strip).not.toContain(t.assetDetail.summary.coverage)
})

test('attachments: tab opens with asset_attachment.view', async () => {
  await render(['asset_core.view', 'asset_attachment.view'])
  await act(async () => button(t.assetDetail.tabs.attachments).click())
  expect(container.textContent).toContain(t.assetDetail.attachments.none)
})

test('overview: Edit links to the form with update', async () => {
  await render(['asset_core.view', 'asset_core.update', 'asset_financials.view'])
  expect(container.querySelector('a.btn-main')?.getAttribute('href')).toBe('/assets/a1/edit')
  expect(container.querySelectorAll('.kv .tag')).toHaveLength(0)
})

test('audit: rows with actor and hidden values; Load more asks after the last row and appends', async () => {
  const first = Array.from({ length: 51 }, (_, i) => row(i))
  first[0] = row(0, { actor_type: 'system', actor_name: null as unknown as string, hidden_fields: ['purchase_value'] })
  db.results.asset_history = (args: { p_before?: string }) => ({ data: args.p_before ? [row(60, { actor_name: null as unknown as string })] : first, error: null })
  await render(['asset_core.view'])
  await act(async () => button(t.assetDetail.tabs.audit).click())
  expect(container.querySelectorAll('.history ol > li')).toHaveLength(50)
  expect(container.textContent).toContain(t.assetDetail.history.system)
  expect(container.textContent).toContain(`${t.settings.assetFields.purchase_value}: ${t.assetDetail.hidden}`)
  expect(container.textContent).toContain(`${t.assetForm.name}: Pump 1 → Pump 2`)
  await act(async () => button(t.assetDetail.history.more).click())
  expect(db.rpc.at(-1)?.args).toEqual({ p_asset_id: 'a1', p_limit: 51, p_before: first[49]!.occurred_at, p_before_id: 'h49' })
  expect(container.querySelectorAll('.history ol > li')).toHaveLength(51)
  expect(container.textContent).toContain(t.assetDetail.history.formerMember)
  expect(container.textContent).not.toContain(t.assetDetail.history.more)
})

const a = t.assetDetail.actions
const more = () => [...container.querySelectorAll<HTMLButtonElement>('.more > button')][0]
// 11.3: the secondary actions sit in the More menu; this opens it and lists them.
async function menu() {
  const m = more()
  if (!m) return []
  if (m.getAttribute('aria-expanded') !== 'true') await act(async () => m.click())
  return [...container.querySelectorAll('.more-menu .menu-item')].map((b) => b.textContent)
}
const buttons = menu
async function pick(text: string) {
  await menu()
  const item = [...container.querySelectorAll<HTMLElement>('.more-menu .menu-item')].find((b) => b.textContent === text)!
  await act(async () => item.click())
}
async function set(name: string, value: string) {
  const el = container.querySelector<HTMLSelectElement | HTMLTextAreaElement>(`[name="${name}"]`)!
  Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el), 'value')!.set!.call(el, value)
  await act(async () => {
    el.dispatchEvent(new Event('input', { bubbles: true }))
    el.dispatchEvent(new Event('change', { bubbles: true }))
  })
}
const submit = () => act(async () => container.querySelector<HTMLFormElement>('.dialog')!.requestSubmit())
const disposed = () => {
  const r = db.results.asset_view as { data: Record<string, unknown>[] }
  r.data[0]!.status = 'disposed'
}

test('QR label: shown with asset_core.view, links to the print view', async () => {
  const qr = () => [...container.querySelectorAll('a')].find((l) => l.textContent === t.assetDetail.label.button)
  await render([])
  expect(more()).toBeUndefined()
  act(() => root.unmount())
  root = createRoot(container)
  await render(['asset_core.view'])
  await menu()
  expect(qr()?.getAttribute('href')).toBe('/assets/a1/label')
})

test('actions: Transfer and Retire need asset_lifecycle; Change status shows when the database offers a move', async () => {
  const qrLabel = t.assetDetail.label.button
  await render(['asset_core.view', 'asset_core.update'])
  expect(await buttons()).toEqual([qrLabel])
  // Edit stays the one main button, outside the menu.
  expect(container.querySelector('.page-head a.btn-main')?.textContent).toBe(t.assetDetail.edit)
  act(() => root.unmount())
  root = createRoot(container)
  db.results.allowed_asset_statuses = { data: ['s2'], error: null }
  await render(['asset_core.view', 'asset_lifecycle.execute'])
  expect(await buttons()).toEqual([qrLabel, a.transfer, a.changeStatus, a.retire])
  expect(container.querySelector('.menu-item.danger')?.textContent).toBe(a.retire)
  act(() => root.unmount())
  root = createRoot(container)
  disposed()
  db.results.allowed_asset_statuses = { data: [], error: null }
  await render(['asset_core.view', 'asset_lifecycle.execute'])
  expect(await buttons()).toEqual([qrLabel])
  act(() => root.unmount())
  root = createRoot(container)
  db.results.allowed_asset_statuses = { data: ['s2'], error: null }
  await render(['asset_core.view', 'asset_lifecycle.reopen'])
  expect(await buttons()).toEqual([qrLabel, a.changeStatus])
})

test('11.3 More menu: Esc closes it and keeps focus on the button; a pick closes it', async () => {
  await render(['asset_core.view', 'asset_lifecycle.execute'])
  await menu()
  await act(async () => document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' })))
  expect(container.querySelector('.more-menu')).toBeNull()
  expect(document.activeElement).toBe(more())
  await pick(a.retire)
  expect(container.querySelector('.more-menu')).toBeNull()
  expect(container.querySelector('.dialog .btn-danger')?.textContent).toBe(a.retire)
  // Esc in the dialog closes it and focus goes back to More.
  await act(async () => container.querySelector('.dialog textarea')!.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })))
  expect(container.querySelector('.dialog')).toBeNull()
  expect(document.activeElement).toBe(more())
})

test('transfer: picker excludes the current and inactive locations; a database error shows as a message', async () => {
  db.results.location = {
    data: [
      { id: 'l1', parent_id: null, name: 'Plant 1', active: true },
      { id: 'l2', parent_id: 'l1', name: 'Bay 3', active: true },
      { id: 'l3', parent_id: 'l1', name: 'Old shed', active: false },
      { id: 'l4', parent_id: null, name: 'Plant 2', active: true },
    ],
    error: null,
  }
  db.results.transfer_asset = { data: null, error: { code: '23514', message: 'location is inactive or deleted' } }
  await render(['asset_core.view', 'asset_lifecycle.execute'])
  await pick(a.transfer)
  const open = [...container.querySelectorAll<HTMLOptionElement>('[name="choice"] option')].filter((o) => o.value && !o.disabled).map((o) => o.value)
  expect(open).toEqual(['l1', 'l4'])
  await set('choice', 'l4')
  await set('reason', 'Line move')
  await submit()
  expect(db.rpc.at(-1)).toEqual({ fn: 'transfer_asset', args: { p_asset_id: 'a1', p_to_location_id: 'l4', p_reason: 'Line move' } })
  expect(container.querySelector('.dialog [role="alert"]')?.textContent).toBe(a.errors.locationInactive)
})

test('retire: sends disposed with the reason, closes and reloads on success; a missing reason maps', async () => {
  db.results.change_asset_status = (args: { p_reason: string }) => ({ data: null, error: args.p_reason ? null : { code: '23502', message: 'a reason is required for this status change' } })
  await render(['asset_core.view', 'asset_lifecycle.execute'])
  await pick(a.retire)
  await submit()
  expect(container.querySelector('.dialog [role="alert"]')?.textContent).toBe(a.errors.reasonRequired)
  await set('reason', 'Scrapped')
  await submit()
  expect(db.rpc.filter((c) => c.fn === 'change_asset_status').at(-1)?.args).toEqual({ p_asset_id: 'a1', p_status: 'disposed', p_reason: 'Scrapped' })
  expect(container.querySelector('.dialog')).toBeNull()
  // Reloaded: the page fetched its data again after the action.
  expect(db.rpc.at(-1)?.fn).toBe('allowed_asset_statuses')
})

test('change status: offers the tenant statuses the database allows, in its order, and sends the id', async () => {
  db.results.asset_status = {
    data: [
      { id: 's1', code: 'running', label: 'Running', system_status: 'active', tone: 'ok', is_active: true, deleted_at: null },
      { id: 's2', code: 'standby', label: 'Standby', system_status: 'active', tone: 'neutral', is_active: true, deleted_at: null },
      { id: 's3', code: 'breakdown', label: 'Breakdown', system_status: 'under_maintenance', tone: 'warn', is_active: true, deleted_at: null },
    ],
    error: null,
  }
  const r = db.results.asset_view as { data: Record<string, unknown>[] }
  r.data[0]!.status_id = 's1'
  db.results.allowed_asset_statuses = { data: ['s3', 's2'], error: null }
  await render(['asset_core.view', 'asset_lifecycle.execute'])
  expect(container.querySelector('h1 .tag.status.ok')?.textContent).toBe('Running')
  await pick(a.changeStatus)
  const options = [...container.querySelectorAll<HTMLOptionElement>('[name="choice"] option')].filter((o) => o.value)
  expect(options.map((o) => [o.value, o.textContent])).toEqual([['s3', 'Breakdown'], ['s2', 'Standby']])
  await set('choice', 's2')
  await submit()
  expect(db.rpc.filter((c) => c.fn === 'change_asset_status').at(-1)?.args).toEqual({ p_asset_id: 'a1', p_status_id: 's2', p_reason: '' })
})

test('actionError: codes from the action functions to messages', () => {
  expect(actionError({ code: '42501' })).toBe(a.errors.noPermission)
  expect(actionError({ code: 'P0002' })).toBe(a.errors.notFound)
  expect(actionError({ code: '22023', message: 'asset is already at this location' })).toBe(a.errors.sameLocation)
  expect(actionError({ code: '22023', message: 'a disposed asset cannot be transferred' })).toBe(a.errors.disposed)
  expect(actionError({ code: '22023', message: 'status cannot change from active to in_stock' })).toBe(a.errors.statusNotAllowed)
  expect(actionError({ code: 'XX000' })).toBe(a.errors.failed)
})

test('4.1b overview: vendor names link to the Vendors screen, inactive marked; Hidden without vendor_core.view', async () => {
  Object.assign((db.results.asset_view as { data: Record<string, unknown>[] }).data[0]!, { oem_vendor_id: 'v1', om_vendor_id: 'v2' })
  db.results.vendor_view = { data: [{ id: 'v1', name: 'Siemens', is_active: true }, { id: 'v2', name: 'Atlas', is_active: false }], error: null }
  await render(['asset_core.view', 'vendor_core.view'])
  const links = [...container.querySelectorAll<HTMLAnchorElement>('.kv a')].filter((a) => a.href.includes('/vendors'))
  expect(links.map((a) => [a.textContent, a.getAttribute('href')])).toEqual([
    ['Siemens', '/vendors?id=v1'],
    ['Atlas', '/vendors?id=v2'],
  ])
  expect(container.textContent).toContain(t.vendors.inactive)
  act(() => root.unmount())
  root = createRoot(container)
  await render(['asset_core.view'])
  expect(container.querySelector('a[href^="/vendors"]')).toBeNull()
})

// 10.9: a chat draft opens the Transfer dialog prefilled; Transfer shows the confirm step; only Confirm runs it.
test('10.9 AI transfer: prefilled, tagged, nothing runs until Confirm; Cancel goes back with nothing run', async () => {
  vi.stubGlobal('fetch', vi.fn(async () => ({ status: 204, json: async () => ({}) })))
  db.results.location = { data: [{ id: 'l1', parent_id: null, name: 'Plant 1', active: true }, { id: 'l2', parent_id: 'l1', name: 'Bay 3', active: true },
    { id: 'l4', parent_id: null, name: 'Plant 2 · Nashik', active: true }], error: null }
  const draft = { ai_call_id: 'call-9', intent: 'transfer_asset', asset: { id: 'a1', label: 'PNE-0412 · CNC Lathe 04' },
    values: { location_id: 'l4', reason: 'overhaul' }, notes: { location_id: { text: 'Plant 2 Nashik' } } }
  const can = (domain: string, op: string) => ['asset_core.view', 'asset_lifecycle.execute'].includes(`${domain}.${op}`)
  await act(async () =>
    root.render(
      <MemoryRouter initialEntries={[{ pathname: '/assets/a1', state: { draft } }]}>
        <Routes>
          <Route path="/assets/:assetId" element={<AssetDetailPage can={can} />} />
        </Routes>
      </MemoryRouter>,
    ),
  )
  const dialog = () => container.querySelector('[role="dialog"]')!
  expect(container.querySelector<HTMLSelectElement>('[name="choice"]')!.value).toBe('l4')
  expect(container.querySelector<HTMLTextAreaElement>('[name="reason"]')!.value).toBe('overhaul')
  expect(dialog().textContent).toContain(t.aiDraft.tag)
  expect(dialog().textContent).toContain('From “Plant 2 Nashik”')
  await submit()
  expect(db.rpc.some((r) => r.fn === 'transfer_asset')).toBe(false)
  expect(dialog().textContent).toContain(t.aiDraft.transferTitle.replace('{tag}', 'PNE-0412'))
  expect(dialog().textContent).toContain('Bay 3 → Plant 2 · Nashik')
  const inDialog = (text: string) => [...dialog().querySelectorAll('button')].find((b) => b.textContent === text)!
  await act(async () => inDialog(t.aiDraft.cancel).click())
  expect(db.rpc.some((r) => r.fn === 'transfer_asset')).toBe(false)
  expect(container.querySelector<HTMLSelectElement>('[name="choice"]')!.value).toBe('l4')
  await submit()
  await act(async () => inDialog(t.aiDraft.confirm).click())
  expect(db.rpc.filter((r) => r.fn === 'transfer_asset')).toEqual([{ fn: 'transfer_asset', args: { p_asset_id: 'a1', p_to_location_id: 'l4', p_reason: 'overhaul' } }])
  const sent = vi.mocked(fetch).mock.calls.map(([, init]) => JSON.parse(String((init as RequestInit).body)) as { outcome: string })
  expect(sent).toEqual([{ ai_call_id: 'call-9', outcome: 'discarded' }, { ai_call_id: 'call-9', outcome: 'saved' }])
  vi.unstubAllGlobals()
})
