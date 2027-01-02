// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { MemoryRouter, Route, Routes } from 'react-router'
import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { t } from './i18n'
import { ReportProblemPage } from './ReportProblem'

const db = vi.hoisted(() => ({
  results: {} as Record<string, unknown>,
  rpc: [] as { fn: string; args: Record<string, unknown> }[],
  // 12.12, in order: 'file <path>' and 'row <ticket>'.
  photos: [] as string[],
  rowErrors: [] as unknown[],
}))

// Chain mock: 'ticket' is asked twice, for the open tickets (with .in) and for the number of the new one.
vi.mock('./supabase', () => {
  const chain = (table: string) => {
    let key = table
    const q: Record<string, unknown> = {}
    for (const m of ['select', 'eq', 'is', 'order', 'limit']) q[m] = () => q
    q.in = () => {
      key = 'open'
      return q
    }
    q.insert = (row: { ticket_id: string }) => {
      db.photos.push(`row ${row.ticket_id}`)
      return Promise.resolve({ error: db.rowErrors.shift() ?? null })
    }
    q.then = (resolve: (v: unknown) => void) => Promise.resolve(db.results[key] ?? { data: [], count: 0, error: null }).then(resolve)
    return q
  }
  const rpc = (fn: string, args: Record<string, unknown>) => {
    db.rpc.push({ fn, args })
    const r = db.results[fn]
    return Promise.resolve(typeof r === 'function' ? (r as (a: unknown) => unknown)(args) : (r ?? { data: null, error: null }))
  }
  const upload = (path: string) => {
    db.photos.push(`file ${path.split('/').slice(0, 3).join('/')}`)
    return Promise.resolve({ error: null })
  }
  return { supabase: { from: chain, rpc, storage: { from: () => ({ upload }) } } }
})

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
const r = t.report
const asset = { tag: 'PNE-0188', name: 'Air Compressor 02', status: 'active', location_id: 'l2' }
const tickets = [
  { id: 't127', ticket_no: 127, title: 'Oil leak under the compressor.', status: 'in_progress', assignee_user_id: 'ravi', assignee_name: 'Ravi Patil' },
  { id: 't126', ticket_no: 126, title: 'Loud noise', status: 'new', assignee_user_id: null, assignee_name: null },
  { id: 't120', ticket_no: 120, title: 'Quarterly service', status: 'assigned', assignee_user_id: 'gone', assignee_name: null },
]
const openTickets = (n: number, count = n) => {
  db.results.open = { data: tickets.slice(0, n).map(({ id }) => ({ id })), count, error: null }
}

let root: Root
let container: HTMLDivElement
beforeEach(() => {
  container = document.createElement('div')
  document.body.append(container)
  root = createRoot(container)
  db.rpc = []
  db.photos = []
  db.rowErrors = []
  // jsdom decodes no image and has no canvas; Photos.test.tsx tests the shrinking.
  URL.createObjectURL = () => 'blob:x'
  URL.revokeObjectURL = () => {}
  HTMLImageElement.prototype.decode = () => Promise.resolve()
  HTMLCanvasElement.prototype.getContext = (() => ({ fillRect() {}, drawImage() {} })) as never
  HTMLCanvasElement.prototype.toBlob = (done) => done(new Blob(['x'], { type: 'image/jpeg' }))
  db.results = {
    asset_view: { data: [asset], error: null },
    location: { data: [{ id: 'l1', parent_id: null, name: 'Pune' }, { id: 'l2', parent_id: 'l1', name: 'Plant 1' }], error: null },
    ticket: { data: [{ ticket_no: 132, assignment_group: { name: 'Pune mechanical' } }], error: null },
    ticket_detail: ({ p_ticket_id }: { p_ticket_id: string }) => ({ data: tickets.filter((x) => x.id === p_ticket_id), error: null }),
    raise_ticket: { data: 't132', error: null },
  }
})
afterEach(() => {
  act(() => root.unmount())
  container.remove()
})

const render = (canReport = true) =>
  act(async () =>
    root.render(
      <MemoryRouter initialEntries={['/assets/a1/report']}>
        <Routes>
          <Route path="/assets/:assetId/report" element={<ReportProblemPage tenantId="tn1" canReport={canReport} />} />
        </Routes>
      </MemoryRouter>,
    ),
  )
const field = (name: string) => container.querySelector<HTMLInputElement | HTMLTextAreaElement>(`[name="${name}"]`)!
const fill = (name: string, value: string) =>
  act(async () => {
    const el = field(name)
    Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el) as object, 'value')!.set!.call(el, value)
    el.dispatchEvent(new Event('input', { bubbles: true }))
  })
const sendButton = () => container.querySelector<HTMLButtonElement>('[type=submit]')!
const send = () => act(async () => sendButton().click())
const raised = () => db.rpc.filter((c) => c.fn === 'raise_ticket').map((c) => c.args)
const alertText = () => container.querySelector('[role=alert]')?.textContent
const warning = () => container.querySelector('.open-tickets')

test('a breakdown: the asset on top, limits on the boxes, then Sent as T-132 with both ways on', async () => {
  await render()
  expect(container.querySelector('.muted')!.textContent).toBe('Air Compressor 02 / PNE-0188 · Pune · Plant 1')
  expect(field('title').maxLength).toBe(200)
  expect(field('details').maxLength).toBe(4000)
  await fill('title', 'Makes a loud noise')
  await send()
  expect(raised()).toEqual([{ p_asset_id: 'a1', p_ticket_type: 'breakdown', p_title: 'Makes a loud noise', p_details: '' }])
  const h1 = container.querySelector('h1')!
  expect(h1.textContent).toBe('Sent as T-132')
  expect(document.activeElement).toBe(h1)
  expect([...container.querySelectorAll('.ticket-actions a')].map((x) => [x.textContent, x.getAttribute('href')])).toEqual([
    [r.back, '/assets/a1'],
    [r.openTicket, '/tickets/t132'],
  ])
  expect(container.querySelector('form')).toBeNull()
  expect(container.textContent).toContain('Pune mechanical has it now. You get an alert when it is done.')
})

test('no rule fitted: it says that no group has it yet', async () => {
  db.results.ticket = { data: [{ ticket_no: 132, assignment_group: null }], error: null }
  await render()
  await fill('title', 'Makes a loud noise')
  await send()
  expect(container.querySelector('h1')!.textContent).toBe('Sent as T-132')
  expect(container.textContent).toContain(r.sentNoGroup)
  expect(container.textContent).not.toMatch(/has it now/i)
  expect(container.textContent).toMatch(/people who manage tickets are told.*You get an alert when it is done/i)
})

test('a request with details', async () => {
  await render()
  await act(async () => container.querySelector<HTMLInputElement>('[value=request]')!.click())
  await fill('title', 'Fit a light')
  await fill('details', 'Above the panel')
  await send()
  expect(raised()).toEqual([{ p_asset_id: 'a1', p_ticket_type: 'request', p_title: 'Fit a light', p_details: 'Above the panel' }])
})

test('nothing is sent without words, or with spaces only', async () => {
  await render()
  expect(sendButton().disabled).toBe(true)
  await fill('title', '   ')
  expect(sendButton().disabled).toBe(true)
  await act(async () => container.querySelector('form')!.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true })))
  expect(raised()).toEqual([])
})

test('a double tap raises one ticket', async () => {
  let answer: (v: unknown) => void = () => {}
  db.results.raise_ticket = () => new Promise((resolve) => (answer = resolve))
  await render()
  await fill('title', 'Loud noise')
  const submit = () => container.querySelector('form')!.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }))
  // Both in one act: the second comes before the page is drawn again.
  await act(async () => {
    submit()
    submit()
  })
  expect(sendButton().disabled).toBe(true)
  await act(async () => submit())
  await act(async () => answer({ data: 't132', error: null }))
  expect(raised()).toHaveLength(1)
  expect(container.querySelector('h1')!.textContent).toBe('Sent as T-132')
})

test('a failed send keeps the text, and the next one works', async () => {
  db.results.raise_ticket = { data: null, error: { message: 'Failed to fetch' } }
  await render()
  await act(async () => container.querySelector<HTMLInputElement>('[value=request]')!.click())
  await fill('title', 'Loud noise')
  await fill('details', 'Since Monday')
  await send()
  expect(alertText()).toBe(r.failed)
  expect([field('title').value, field('details').value]).toEqual(['Loud noise', 'Since Monday'])
  expect(container.querySelector<HTMLInputElement>('[value=request]')!.checked).toBe(true)
  db.results.raise_ticket = { data: 't132', error: null }
  await send()
  expect(raised()).toHaveLength(2)
  expect(container.querySelector('h1')!.textContent).toBe('Sent as T-132')
})

test.each(['42501', 'P0002', '22023'])('refused by the database (%s): says so and keeps the text', async (code) => {
  db.results.raise_ticket = { data: null, error: { code } }
  await render()
  await fill('title', 'Loud noise')
  await send()
  expect(alertText()).toBe(r.notAllowed)
  expect(field('title').value).toBe('Loud noise')
})

test('sent, but the number cannot be read: still sent, not a failure to try again', async () => {
  db.results.ticket = { data: null, error: { message: 'Failed to fetch' } }
  await render()
  await fill('title', 'Loud noise')
  await send()
  expect(container.querySelector('h1')!.textContent).toBe(r.sentPlain)
  expect(alertText()).toBeUndefined()
})

test('no open ticket: no warning', async () => {
  await render()
  expect(warning()).toBeNull()
  expect(container.querySelector('form')).not.toBeNull()
})

test('one open ticket: number, title, status, who and a link; a new one can still be sent', async () => {
  openTickets(1)
  await render()
  expect(warning()!.textContent).toBe(`${r.open.one}T-127 Oil leak under the compressor. In progress, Ravi Patil.Open T-127 if it is the same problem.`)
  expect(warning()!.querySelector('a')!.getAttribute('href')).toBe('/tickets/t127')
  await fill('title', 'Belt is loose')
  await send()
  expect(raised()).toHaveLength(1)
})

test('several open tickets: the newest three, each with a link, and how many more', async () => {
  openTickets(3, 5)
  await render()
  const text = warning()!.textContent
  for (const part of [
    'This asset already has 5 open tickets',
    'T-127 Oil leak under the compressor. In progress, Ravi Patil.',
    'T-126 Loud noise. New, no one yet.',
    `T-120 Quarterly service. Assigned, ${t.settings.groups.left}.`,
    'And 2 more.',
    r.open.sameMany,
  ])
    expect(text).toContain(part)
  expect([...warning()!.querySelectorAll('a')].map((x) => x.getAttribute('href'))).toEqual(['/tickets/t127', '/tickets/t126', '/tickets/t120'])
})

test('two open tickets: nothing about more', async () => {
  openTickets(2)
  await render()
  expect(warning()!.textContent).not.toMatch(/And \d+ more/)
})

test('open tickets that cannot be read are not passed off as none', async () => {
  db.results.open = { data: null, count: null, error: { message: 'Failed to fetch' } }
  await render()
  expect(alertText()).toBe(r.loadError)
  expect(container.querySelector('form')).toBeNull()
})

test('the address typed by hand: no right, a disposed asset, or no such asset gives no form', async () => {
  await render(false)
  expect(container.textContent).toContain(r.notAllowed)
  expect(container.querySelector('form')).toBeNull()
  for (const [data, text] of [[[{ ...asset, status: 'disposed' }], r.notAllowed], [[], t.assetDetail.notFound]] as const) {
    act(() => root.unmount())
    root = createRoot(container)
    db.results.asset_view = { data, error: null }
    await render()
    expect(container.textContent).toContain(text)
    expect(container.querySelector('form')).toBeNull()
  }
})

const pickPhotos = (...names: string[]) =>
  act(async () => {
    const input = container.querySelector<HTMLInputElement>('input[multiple]')!
    Object.defineProperty(input, 'files', { value: names.map((n) => new File(['photo'], n, { type: 'image/jpeg' })), configurable: true })
    Object.defineProperty(input, 'value', { value: '', writable: true, configurable: true })
    input.dispatchEvent(new Event('change', { bubbles: true }))
    await new Promise((done) => setTimeout(done, 20))
  })
const pressText = (text: string) => act(async () => [...container.querySelectorAll('button')].find((b) => b.textContent === text)!.click())

test('photos: previews and remove before sending; the ticket first, then each photo', async () => {
  await render()
  await fill('title', 'Loud noise')
  await pickPhotos('a.jpg', 'b.jpg', 'c.jpg')
  expect([...container.querySelectorAll<HTMLImageElement>('.photos img')].map((i) => i.alt)).toEqual(['Photo 1 of 3', 'Photo 2 of 3', 'Photo 3 of 3'])
  await pressText(t.photos.remove)
  expect(container.querySelectorAll('.photos img')).toHaveLength(2)
  expect(db.photos).toEqual([])
  await send()
  expect(raised()).toHaveLength(1)
  expect(db.photos).toEqual(['file tn1/ticket/t132', 'row t132', 'file tn1/ticket/t132', 'row t132'])
  expect(container.querySelector('h1')!.textContent).toBe('Sent as T-132')
  expect(container.textContent).toContain(r.photosSent)
})

test('a photo that fails: the ticket stays, and only that photo is tried again', async () => {
  db.rowErrors = [null, { message: 'Failed to fetch' }]
  await render()
  await fill('title', 'Loud noise')
  await pickPhotos('a.jpg', 'b.jpg')
  await send()
  expect(container.querySelector('h1')!.textContent).toBe('Sent as T-132')
  expect(alertText()).toBe(r.photosFailed)
  await pressText(t.photos.retry)
  expect(raised()).toHaveLength(1)
  expect(db.photos.filter((p) => p.startsWith('row'))).toHaveLength(3)
  expect(alertText()).toBeUndefined()
  expect(container.textContent).toContain(r.photosSent)
})

test('a report that fails keeps its photos, and sends none', async () => {
  db.results.raise_ticket = { data: null, error: { message: 'Failed to fetch' } }
  await render()
  await fill('title', 'Loud noise')
  await pickPhotos('a.jpg')
  await send()
  expect(alertText()).toBe(r.failed)
  expect(db.photos).toEqual([])
  expect(container.querySelectorAll('.photos img')).toHaveLength(1)
})
