// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { MemoryRouter, Route, Routes } from 'react-router'
import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { t } from './i18n'
import { VendorEmailPage } from './VendorEmail'

vi.mock('./supabase', () => {
  const q: Record<string, unknown> = {}
  for (const m of ['select', 'eq', 'is', 'order']) q[m] = () => q
  q.then = (resolve: (x: unknown) => void) => Promise.resolve({ data: [{ time_zone: 'Asia/Kolkata', default_currency: 'INR' }], error: null }).then(resolve)
  return { supabase: { from: () => q, auth: { getSession: async () => ({ data: { session: { access_token: 'tok' } } }) } } }
})

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
const v = t.vendorEmail
type Body = Record<string, string | undefined>
const atlas = { id: 'v1', name: 'Atlas Service', coverage_type: 'warranty', contacts: [{ id: 'c1', name: 'Nisha', email: 'nisha@atlas.example', is_primary: true }, { id: 'c2', name: 'Om', email: 'om@atlas.example', is_primary: false }] }
const zen = { id: 'v2', name: 'Zen Care', coverage_type: 'amc', contacts: [] }
const draft = (b: Body, over = {}) => {
  const vendor = b.vendor_id === 'v2' ? zen : atlas
  const contact = vendor.contacts.find((c) => c.id === b.contact_id) ?? vendor.contacts[0]
  return {
    ticket_no: 127, vendors: [atlas, zen], vendor_id: vendor.id, contact_id: contact?.id ?? null, blocked: contact ? null : 'no_contact', next_at: null, last_at: null, seen: 'print-1',
    mail: contact ? { to: contact.email, reply_to: 'ravi@pune.example', subject: '[T-127] Oil leak', text: `Problem: oil leak\n${b.note ?? ''}` } : null, ...over,
  }
}

let calls: { path: string; body: Body; auth: string }[]
let onPreview: (b: Body) => { status: number; json: unknown }
let onSend: () => { status: number; json: unknown } | Promise<{ status: number; json: unknown }>
let root: Root
let container: HTMLDivElement
beforeEach(() => {
  vi.useFakeTimers()
  container = document.createElement('div')
  document.body.append(container)
  root = createRoot(container)
  calls = []
  onPreview = (b) => ({ status: 200, json: draft(b) })
  onSend = () => ({ status: 200, json: { status: 'sent', at: '2027-01-08T05:02:00Z' } })
  vi.stubGlobal('fetch', async (url: string, init: RequestInit) => {
    const body = JSON.parse(String(init.body)) as Body
    calls.push({ path: new URL(url, 'http://x').pathname.replace(/^\/undefined/, ''), body, auth: (init.headers as Record<string, string>).Authorization! })
    const r = url.endsWith('/preview') ? onPreview(body) : await onSend()
    return { status: r.status, json: async () => r.json }
  })
})
afterEach(() => {
  act(() => root.unmount())
  container.remove()
  vi.unstubAllGlobals()
  vi.useRealTimers()
})

const wait = (ms: number) => act(async () => void (await vi.advanceTimersByTimeAsync(ms)))
async function open() {
  await act(async () =>
    root.render(
      <MemoryRouter initialEntries={['/tickets/t127/vendor-email']}>
        <Routes>
          <Route path="/tickets/:ticketId/vendor-email" element={<VendorEmailPage />} />
        </Routes>
      </MemoryRouter>,
    ),
  )
  await wait(0)
}
const fill = (name: string, value: string) =>
  act(async () => {
    const el = container.querySelector<HTMLInputElement>(`[name="${name}"]`)!
    Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el) as object, 'value')!.set!.call(el, value)
    el.dispatchEvent(new Event(el.tagName === 'SELECT' ? 'change' : 'input', { bubbles: true }))
  })
const button = () => container.querySelector<HTMLButtonElement>('.send-bar button')
const sends = () => calls.filter((c) => !c.path.endsWith('/preview'))
const alert = () => container.querySelector('[role=alert]')?.textContent

test('shows the picked vendor, the primary contact and the email the server wrote', async () => {
  await open()
  expect(calls).toEqual([{ path: expect.stringContaining('/tickets/t127/vendor-email/preview') as string, body: { note: '' }, auth: 'Bearer tok' }])
  expect([...container.querySelectorAll('[name=vendor] option')].map((o) => o.textContent)).toEqual([`Atlas Service (${t.coverage.types.warranty})`, `Zen Care (${t.coverage.types.amc})`])
  expect([...container.querySelectorAll('[name=contact] option')].map((o) => o.textContent)).toEqual(['Nisha (primary)', 'Om'])
  for (const part of ['nisha@atlas.example', 'ravi@pune.example', '[T-127] Oil leak', 'Problem: oil leak']) expect(container.querySelector('.mail')!.textContent).toContain(part)
})

test('typing asks once for a new preview, and Send waits for it', async () => {
  await open()
  await fill('note', 'Come to gate')
  await fill('note', 'Come to gate 2')
  expect(button()!.disabled).toBe(true)
  await wait(500)
  expect(calls.map((c) => c.body.note)).toEqual(['', 'Come to gate 2'])
  expect(button()!.disabled).toBe(false)
  expect(container.querySelector('.mail pre')!.textContent).toContain('Come to gate 2')
})

test('Send sends ids, the note and the fingerprint, never an address or text; two taps send once', async () => {
  let answer: (r: { status: number; json: unknown }) => void = () => {}
  onSend = () => new Promise((resolve) => (answer = resolve))
  await open()
  await fill('contact', 'c2')
  await wait(0)
  await act(async () => {
    button()!.click()
    button()!.click()
  })
  expect(sends().map((c) => c.body)).toEqual([{ vendor_id: 'v1', contact_id: 'c2', seen: 'print-1', note: '' }])
  await act(async () => answer({ status: 200, json: { status: 'sent', at: '2027-01-08T05:02:00Z' } }))
  expect(container.querySelector('.save-ok')!.textContent).toMatch(/^Sent to om@atlas\.example at .*10:32/)
  expect(container.querySelector('a.btn')!.getAttribute('href')).toBe('/tickets/t127')
  expect(button()).toBeNull()
})

test('a vendor with no contact email can be switched, and cannot be sent to', async () => {
  await open()
  await fill('vendor', 'v2')
  await wait(0)
  expect(container.textContent).toContain(v.blocked.no_contact.replace('{vendor}', 'Zen Care'))
  expect(button()).toBeNull()
  await fill('vendor', 'v1')
  await wait(0)
  expect(button()!.disabled).toBe(false)
})

test.each(['no_cover', 'no_sender_email', 'waiting', 'ticket_limit', 'tenant_limit', 'all_limit'] as const)('%s: says why, with no Send', async (blocked) => {
  onPreview = (b) => ({ status: 200, json: draft(b, { blocked, mail: null, last_at: '2027-01-08T05:02:00Z', next_at: '2027-01-08T06:02:00Z' }) })
  await open()
  const text = container.querySelector('.banner')!.textContent!
  expect(text.startsWith(v.blocked[blocked].split('{')[0]!)).toBe(true)
  expect(text).not.toContain('{')
  expect(button()).toBeNull()
})

test.each([
  [409, 'closed', v.errors.closed],
  [403, 'forbidden', v.errors.forbidden],
  [404, 'not_found', v.errors.not_found],
  [503, 'email_off', v.errors.email_off],
  [500, undefined, v.errors.failed],
])('a preview that answers %s %s says so', async (status, error, text) => {
  onPreview = () => ({ status, json: { error } })
  await open()
  expect(alert()).toBe(text)
  expect(button()).toBeNull()
})

test('something changed since the preview: nothing is sent, and the new email is shown', async () => {
  onSend = () => ({ status: 409, json: { error: 'changed' } })
  await open()
  await act(async () => button()!.click())
  await wait(0)
  expect(alert()).toBe(v.errors.changed)
  expect(calls.filter((c) => c.path.endsWith('/preview'))).toHaveLength(2)
  expect(button()!.disabled).toBe(false)
})

test('a picked contact that is gone: starts again from the first one', async () => {
  onPreview = (b) => (b.contact_id === 'c2' ? { status: 409, json: { error: 'changed' } } : { status: 200, json: draft(b) })
  await open()
  await fill('contact', 'c2')
  await wait(0)
  await wait(0)
  expect(alert()).toBe(v.errors.changed)
  expect(container.querySelector('.mail')!.textContent).toContain('nisha@atlas.example')
})

test('saved but not sent, and refused, are told as they are', async () => {
  onSend = () => ({ status: 200, json: { status: 'failed' } })
  await open()
  await act(async () => button()!.click())
  await wait(0)
  expect(alert()).toBe(v.errors.refused.replace('{to}', 'nisha@atlas.example'))
  onSend = () => ({ status: 200, json: { status: 'waiting', at: '2027-01-08T05:02:00Z' } })
  await act(async () => button()!.click())
  expect(container.querySelector('[role=status]')!.textContent).toContain('Not sent yet')
  expect(container.querySelector('.save-ok')).toBeNull()
})
