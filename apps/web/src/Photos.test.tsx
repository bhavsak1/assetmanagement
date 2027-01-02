// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { t } from './i18n'
import { MAX_PHOTOS, shrink, TicketPhotos } from './Photos'

const db = vi.hoisted(() => ({
  rows: [] as Record<string, unknown>[],
  listError: null as unknown,
  insertErrors: [] as unknown[],
  uploads: [] as { path: string; blob: Blob; options: unknown }[],
  inserts: [] as Record<string, unknown>[],
  updates: [] as unknown[],
  downloads: [] as string[],
  downloadFails: false,
}))
vi.mock('./supabase', () => ({
  supabase: {
    rpc: () => Promise.resolve({ data: db.listError ? null : [...db.rows], error: db.listError }),
    from: () => ({
      insert: (row: Record<string, unknown>) => {
        db.inserts.push(row)
        const error = db.insertErrors.shift() ?? null
        if (!error) db.rows.push(stored(row.id as string, 'Me', true))
        return Promise.resolve({ error })
      },
      update: (v: unknown) => ({
        eq: (_c: string, id: string) => ({
          select: () => {
            db.updates.push([v, id])
            db.rows = db.rows.filter((r) => r.id !== id)
            return Promise.resolve({ data: [{ id }], error: null })
          },
        }),
      }),
    }),
    storage: {
      from: () => ({
        upload: (path: string, blob: Blob, options: unknown) => {
          db.uploads.push({ path, blob, options })
          return Promise.resolve({ data: {}, error: null })
        },
        download: (path: string) => {
          db.downloads.push(path)
          return Promise.resolve(db.downloadFails ? { data: null, error: {} } : { data: new Blob(['x']), error: null })
        },
      }),
    },
  },
}))
function stored(id: string, who: string, can_remove: boolean) {
  return { id, file_name: 'p.jpg', object_path: `tn1/ticket/t1/${id}`, created_at: '2027-01-02T10:00:00Z', uploaded_by: who, can_remove }
}

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
const x = t.photos

// jsdom has no canvas and decodes no image. The picture is `size`; the JPEG weighs width x height x quality / `packs`.
const picture = { width: 4000, height: 3000, packs: 5, readable: true }
const drawn: { width: number; height: number; quality: number }[] = []
let seen: (() => void)[] = []
beforeEach(() => {
  Object.assign(picture, { width: 4000, height: 3000, packs: 5, readable: true })
  Object.assign(db, { rows: [], listError: null, insertErrors: [], uploads: [], inserts: [], updates: [], downloads: [], downloadFails: false })
  drawn.length = 0
  seen = []
  let n = 0
  URL.createObjectURL = () => `blob:${++n}`
  URL.revokeObjectURL = () => {}
  vi.spyOn(HTMLImageElement.prototype, 'naturalWidth', 'get').mockImplementation(() => picture.width)
  vi.spyOn(HTMLImageElement.prototype, 'naturalHeight', 'get').mockImplementation(() => picture.height)
  HTMLImageElement.prototype.decode = () => (picture.readable ? Promise.resolve() : Promise.reject(new Error('EncodingError')))
  HTMLCanvasElement.prototype.getContext = (() => ({ fillRect() {}, drawImage() {} })) as never
  HTMLCanvasElement.prototype.toBlob = function (done, type, quality) {
    drawn.push({ width: this.width, height: this.height, quality: quality as number })
    done(new Blob([new Uint8Array(Math.round((this.width * this.height * (quality as number)) / picture.packs))], { type }))
  }
  globalThis.IntersectionObserver = class {
    constructor(cb: (e: { isIntersecting: boolean }[]) => void) {
      seen.push(() => cb([{ isIntersecting: true }]))
    }
    observe() {}
    disconnect() {}
  } as never
  container = document.createElement('div')
  document.body.append(container)
  root = createRoot(container)
})
afterEach(() => {
  act(() => root.unmount())
  container.remove()
  vi.restoreAllMocks()
})

const original = (bytes: number, name = 'IMG_1.heic') => new File([new Uint8Array(bytes)], name, { type: 'image/heic' })

test('shrink: longest side 1600 px, as JPEG', async () => {
  const out = await shrink(original(4_000_000))
  expect(drawn).toEqual([{ width: 1600, height: 1200, quality: 0.8 }])
  expect(out.type).toBe('image/jpeg')
  expect(out.size).toBeLessThanOrEqual(400 * 1024)
  Object.assign(picture, { width: 3000, height: 4000 })
  await shrink(original(4_000_000))
  expect(drawn.at(-1)).toMatchObject({ width: 1200, height: 1600 })
})

test('shrink: a small photo keeps its size in pixels, and is still written new', async () => {
  Object.assign(picture, { width: 800, height: 600 })
  const file = original(300_000)
  const out = await shrink(file)
  expect(drawn).toEqual([{ width: 800, height: 600, quality: 0.8 }])
  expect(out).not.toBe(file)
  expect(out.size).toBeLessThan(file.size)
})

test('shrink: a busy photo, or one that would grow, goes down step by step', async () => {
  picture.packs = 1
  await shrink(original(4_000_000))
  expect(drawn.map((d) => [d.width, d.quality])).toEqual([[1600, 0.8], [1600, 0.65], [1600, 0.5], [1280, 0.5]])
  drawn.length = 0
  Object.assign(picture, { width: 1000, height: 1000, packs: 5 })
  const out = await shrink(original(140_000))
  expect(drawn.map((d) => d.quality)).toEqual([0.8, 0.65])
  expect(out.size).toBeLessThanOrEqual(140_000)
})

let root: Root
let container: HTMLDivElement
const change = vi.fn()
let version = 0
const render = (canAdd = true) => act(async () => root.render(<TicketPhotos tenantId="tn1" ticketId="t1" canAdd={canAdd} version={version} onChange={change} />))
const button = (text: string) => [...container.querySelectorAll('button')].find((b) => b.textContent === text)
// As a real click: the button gets the focus first.
const tap = (b: HTMLButtonElement) =>
  act(async () => {
    b.focus()
    b.click()
  })
const press = (text: string) => tap(button(text)!)
const openFirst = () => tap(container.querySelector<HTMLButtonElement>('.photo')!)
const pick = (...files: File[]) =>
  act(async () => {
    const input = container.querySelector<HTMLInputElement>('input[multiple]')!
    Object.defineProperty(input, 'files', { value: files, configurable: true })
    Object.defineProperty(input, 'value', { value: '', writable: true, configurable: true })
    input.dispatchEvent(new Event('change', { bubbles: true }))
    await new Promise((r) => setTimeout(r, 20))
  })
const reload = async () => {
  version++
  await render()
}
const alertText = () => container.querySelector('[role=alert]')?.textContent

test('the camera and the gallery have their own button', async () => {
  await render()
  const inputs = [...container.querySelectorAll('input')]
  expect(inputs.map((i) => [i.accept, i.multiple, i.getAttribute('capture')])).toEqual([['image/*', false, 'environment'], ['image/*', true, null]])
  expect(container.textContent).toContain(x.none)
})

test('a photo goes up small, never as the original, and then its row', async () => {
  await render()
  const file = original(4_000_000)
  await pick(file)
  expect(db.uploads).toHaveLength(1)
  const { path, blob, options } = db.uploads[0]!
  expect(path).toBe(`tn1/ticket/t1/${db.inserts[0]!.id as string}`)
  expect(blob).not.toBe(file)
  expect([blob.type, blob.size]).toEqual(['image/jpeg', (1600 * 1200 * 0.8) / 5])
  expect(options).toEqual({ contentType: 'image/jpeg', cacheControl: '0' })
  expect(db.inserts[0]).toEqual({ id: db.inserts[0]!.id, tenant_id: 'tn1', ticket_id: 't1', file_name: 'IMG_1.heic' })
  expect(change).toHaveBeenCalled()
  // Shown from this phone: no download of what was just sent.
  await reload()
  expect(container.querySelector('.photo img')!.getAttribute('src')).toMatch(/^blob:/)
  expect(seen).toHaveLength(0)
  expect(db.downloads).toEqual([])
})

test('a failed photo stays and is tried again with the same id; a lost answer counts as sent', async () => {
  await render()
  db.insertErrors = [{ message: 'Failed to fetch' }, { code: '23505' }]
  await pick(original(4_000_000))
  expect(container.textContent).toContain(x.failed)
  expect(container.querySelector('[role=status]')!.textContent).toBe(x.someFailed)
  await press(x.retry)
  expect(db.inserts).toHaveLength(2)
  expect(db.inserts[1]!.id).toBe(db.inserts[0]!.id)
  expect(container.textContent).not.toContain(x.failed)
})

test('a file the browser cannot read: says which one, and nothing goes up', async () => {
  await render()
  picture.readable = false
  await pick(original(10, 'IMG_7.heic'))
  expect(alertText()).toBe(x.unreadable.replace('{name}', 'IMG_7.heic'))
  expect(db.uploads).toHaveLength(0)
})

test('the limit: the rest is left out, and a full ticket has no button', async () => {
  db.rows = Array.from({ length: MAX_PHOTOS - 1 }, (_, i) => stored(`p${i}`, 'Ravi', false))
  await render()
  await pick(original(4_000_000), original(4_000_000))
  expect(db.uploads).toHaveLength(1)
  expect(alertText()).toBe(x.tooMany.replace('{n}', '10'))
  await reload()
  expect(button(x.choose)).toBeUndefined()
  expect(container.textContent).toContain(x.full.replace('{n}', '10'))
})

test('photos download only when they come into view, and once', async () => {
  db.rows = [stored('p1', 'Ravi', false), stored('p2', 'Divya', true)]
  await render()
  expect(db.downloads).toEqual([])
  await act(async () => seen[0]!())
  expect(db.downloads).toEqual(['tn1/ticket/t1/p1'])
  await reload()
  await openFirst()
  expect(db.downloads).toEqual(['tn1/ticket/t1/p1'])
  const dialog = container.querySelector('[role=dialog]')!
  expect(dialog.querySelector('img')!.alt).toBe('Photo 1 of 2, added by Ravi')
  // Somebody else's photo: no Remove, and Close gives the focus back.
  expect(button(x.remove)).toBeUndefined()
  await press(t.ticket.dialog.close)
  expect(document.activeElement).toBe(container.querySelector('.photo'))
})

test('a photo that did not load can be tapped again', async () => {
  db.rows = [stored('p1', 'Ravi', false)]
  db.downloadFails = true
  await render()
  await act(async () => seen[0]!())
  expect(container.querySelector('.photo')!.textContent).toBe(x.notLoaded)
  expect(db.downloads).toHaveLength(1)
  db.downloadFails = false
  await openFirst()
  expect(container.querySelector('[role=dialog] img')).not.toBeNull()
})

test('Remove asks first; Cancel goes back to the photo', async () => {
  db.rows = [stored('p1', 'Me', true)]
  await render()
  await openFirst()
  await press(x.remove)
  expect(container.textContent).toContain(x.removeConfirm)
  await press(t.dialog.cancel)
  expect(db.updates).toEqual([])
  expect(document.activeElement).toBe(button(x.remove))
  await press(x.remove)
  await act(async () => container.querySelector<HTMLButtonElement>('form [type=submit]')!.click())
  expect(db.updates).toEqual([[{ deleted_at: expect.any(String) as string }, 'p1']])
  expect(container.querySelector('[role=dialog]')).toBeNull()
  expect(document.activeElement).toBe(container.querySelector('h2'))
})

test('a reader without the right sees photos but no buttons, and no empty part', async () => {
  await render(false)
  expect(container.querySelector('section')).toBeNull()
  db.rows = [stored('p1', 'Ravi', false)]
  version++
  await render(false)
  expect(container.querySelectorAll('.photo')).toHaveLength(1)
  expect(button(x.choose)).toBeUndefined()
})

test('the list cannot be read: says so, and offers no upload', async () => {
  db.listError = { code: 'PGRST202' }
  await render()
  expect(alertText()).toBe(x.loadError)
  expect(button(x.choose)).toBeUndefined()
})
