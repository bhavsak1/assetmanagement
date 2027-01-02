import { useEffect, useRef, useState } from 'react'
import { Overlay, useDialog } from './Dialog'
import { showDateTime, useFmt } from './format'
import { t } from './i18n'
import { supabase } from './supabase'
import type { Database, TablesInsert } from './types/database'

// Story 12.12: photos on a ticket (docs/data-model-goal12.md §4.5). No drawing exists, so this follows the ticket page.
// A photo is shrunk here and only the small copy goes up. The database decides who adds, opens and removes.
type Row = Omit<Database['public']['Functions']['ticket_attachments']['Returns'][number], 'uploaded_by'> & { uploaded_by: string | null }
export type Picked = { id: string; name: string; blob: Blob; url: string; state?: 'sending' | 'sent' | 'failed' }

const x = t.photos
// private.ticket_photos_full has the real limit. This one only hides the buttons.
export const MAX_PHOTOS = 10
const TARGET = 400 * 1024
// Longest side and JPEG quality. The next step is taken only when the photo is still too heavy.
const STEPS = [[1600, 0.8], [1600, 0.65], [1600, 0.5], [1280, 0.5]] as const

// A smaller JPEG of the photo. Drawing it turns it the right way up and leaves the hidden data (place, camera) behind,
// so the original never goes up, however small it is. Rejects when this browser cannot read the file.
export async function shrink(file: Blob): Promise<Blob> {
  const url = URL.createObjectURL(file)
  const canvas = document.createElement('canvas')
  try {
    const img = new Image()
    img.src = url
    await img.decode()
    let out: Blob | null = null
    for (const [side, quality] of STEPS) {
      const scale = Math.min(1, side / Math.max(img.naturalWidth, img.naturalHeight))
      canvas.width = Math.max(1, Math.round(img.naturalWidth * scale))
      canvas.height = Math.max(1, Math.round(img.naturalHeight * scale))
      const g = canvas.getContext('2d')!
      g.imageSmoothingQuality = 'high'
      // JPEG has no see-through: without this a clear background turns black.
      g.fillStyle = '#fff'
      g.fillRect(0, 0, canvas.width, canvas.height)
      g.drawImage(img, 0, 0, canvas.width, canvas.height)
      out = await new Promise<Blob | null>((done) => canvas.toBlob(done, 'image/jpeg', quality))
      if (out && out.size <= Math.min(TARGET, file.size)) break
    }
    if (!out) throw new Error('no picture')
    return out
  } finally {
    URL.revokeObjectURL(url)
    // Phones keep the memory of a canvas for a while otherwise.
    canvas.width = canvas.height = 0
  }
}

// The file first, then its row, as in 3.6. The id stays the same on a second try, so an answer that got lost never
// makes a second photo: the file is then there already, and so may be the row (23505).
async function upload(p: Picked, tenantId: string, ticketId: string): Promise<boolean> {
  // cacheControl 0: the browser keeps its copy but asks each time, so a removed photo does not open from a cache and an
  // unchanged one is not downloaded again.
  await supabase.storage.from('attachments').upload(`${tenantId}/ticket/${ticketId}/${p.id}`, p.blob, { contentType: 'image/jpeg', cacheControl: '0' })
  // Without the file the row is refused, so its answer covers both.
  const row = { id: p.id, tenant_id: tenantId, ticket_id: ticketId, file_name: p.name.slice(-255) || 'photo.jpg' }
  const { error } = await supabase.from('ticket_attachment').insert(row as TablesInsert<'ticket_attachment'>)
  return !error || error.code === '23505'
}

// The photos a person picked, until they are on the ticket.
export function usePicked() {
  const [picked, setPicked] = useState<Picked[]>([])
  const [preparing, setPreparing] = useState(false)
  const [error, setError] = useState<string>()
  const urls = useRef<string[]>([])
  useEffect(() => () => urls.current.forEach((u) => URL.revokeObjectURL(u)), [])
  const mark = (id: string, state: Picked['state']) => setPicked((all) => all.map((p) => (p.id === id ? { ...p, state } : p)))

  async function add(files: File[], room: number): Promise<Picked[]> {
    setPreparing(true)
    let message = files.length > room ? x.tooMany.replace('{n}', String(MAX_PHOTOS)) : undefined
    const added: Picked[] = []
    // One at a time: a phone has no memory for ten large photos at once.
    for (const f of files.slice(0, room)) {
      try {
        const blob = await shrink(f)
        const url = URL.createObjectURL(blob)
        urls.current.push(url)
        added.push({ id: crypto.randomUUID(), name: f.name, blob, url })
      } catch {
        message = x.unreadable.replace('{name}', f.name)
      }
    }
    setPicked((all) => [...all, ...added])
    setError(message)
    setPreparing(false)
    return added
  }
  async function send(list: Picked[], tenantId: string, ticketId: string) {
    list.forEach((p) => mark(p.id, 'sending'))
    for (const p of list) mark(p.id, (await upload(p, tenantId, ticketId)) ? 'sent' : 'failed')
  }
  const drop = (id: string) => setPicked((all) => all.filter((p) => p.id !== id))
  return { picked, preparing, error, add, send, drop }
}

// Two buttons, because the gallery picker of newer Android phones has no camera. A computer shows only the second.
export function AddPhotos({ busy, onFiles }: { busy: boolean; onFiles: (files: File[]) => void }) {
  return (
    <div className="photo-add">
      <PickButton className="btn take-photo" text={x.take} busy={busy} camera onFiles={onFiles} />
      <PickButton className="btn" text={x.choose} busy={busy} onFiles={onFiles} />
    </div>
  )
}

function PickButton(props: { className: string; text: string; busy: boolean; camera?: boolean; onFiles: (files: File[]) => void }) {
  const input = useRef<HTMLInputElement>(null)
  return (
    <>
      <input
        ref={input}
        type="file"
        hidden
        accept="image/*"
        multiple={!props.camera}
        capture={props.camera && 'environment'}
        onChange={(ev) => {
          const files = [...(ev.target.files ?? [])]
          ev.target.value = ''
          if (files.length) props.onFiles(files)
        }}
      />
      <button className={props.className} type="button" disabled={props.busy} onClick={() => input.current?.click()}>
        {props.text}
      </button>
    </>
  )
}

// Small previews of picked photos, with what happened to each and what can be done about it.
export function PickedPhotos({ picked, onRemove, onRetry }: { picked: Picked[]; onRemove?: (p: Picked) => void; onRetry?: (p: Picked) => void }) {
  if (picked.length === 0) return null
  return (
    <ul className="photos">
      {picked.map((p, i) => {
        const name = x.photo.replace('{n}', String(i + 1)).replace('{count}', String(picked.length))
        return (
          <li key={p.id}>
            <img src={p.url} alt={name} />
            {p.state === 'failed' && <span className="late">{x.failed}</span>}
            {p.state === 'sending' && <span className="muted">{x.sending}</span>}
            {p.state === 'sent' && <span className="muted">{x.sent}</span>}
            {p.state === 'failed' && onRetry && (
              <button className="btn" type="button" aria-label={`${x.retry}: ${name}`} onClick={() => onRetry(p)}>
                {x.retry}
              </button>
            )}
            {(!p.state || p.state === 'failed') && onRemove && (
              <button className="btn" type="button" aria-label={`${x.remove}: ${name}`} onClick={() => onRemove(p)}>
                {x.remove}
              </button>
            )}
          </li>
        )
      })}
    </ul>
  )
}

// The Photos part of the ticket page. canAdd: the person may comment. version: the page read the ticket again.
export function TicketPhotos({ tenantId, ticketId, canAdd, version, onChange }: { tenantId: string; ticketId: string; canAdd: boolean; version: number; onChange: () => void }) {
  const tenant = useFmt()
  const [rows, setRows] = useState<Row[]>()
  const [error, setError] = useState<string>()
  const [urls, setUrls] = useState<Record<string, string | null>>({}) // null: it could not be loaded
  const [open, setOpen] = useState<string>()
  const { picked, preparing, error: pickError, add, send, drop } = usePicked()
  const { dialog, confirm } = useDialog()
  const heading = useRef<HTMLHeadingElement>(null)
  const asked = useRef(new Set<string>())
  const made = useRef<string[] | undefined>(undefined)

  useEffect(() => {
    made.current = []
    return () => {
      made.current?.forEach((u) => URL.revokeObjectURL(u))
      made.current = undefined
    }
  }, [])
  useEffect(() => {
    let live = true
    void supabase.rpc('ticket_attachments', { p_ticket_id: ticketId }).then(({ data, error }) => {
      if (!live) return
      if (error) setError(x.loadError)
      else setRows(data ?? [])
    })
    return () => {
      live = false
    }
  }, [ticketId, version])

  // With the login, not a link: nothing to pass on, and the right is checked on every look.
  async function load(r: Row) {
    if (asked.current.has(r.id)) return
    asked.current.add(r.id)
    const { data } = await supabase.storage.from('attachments').download(r.object_path)
    if (!made.current) return
    const url = data ? URL.createObjectURL(data) : null
    if (url) made.current.push(url)
    setUrls((all) => ({ ...all, [r.id]: url }))
  }
  function show(r: Row) {
    if (urls[r.id] === null) asked.current.delete(r.id)
    if (!local(r.id)) void load(r)
    setOpen(r.id)
  }
  async function sendNow(list: Picked[]) {
    await send(list, tenantId, ticketId)
    onChange()
  }
  async function remove(r: Row) {
    if (!(await confirm({ title: x.removeConfirm, body: x.removeBody, ok: x.remove, danger: true }))) return
    setOpen(undefined)
    const { data, error } = await supabase.from('ticket_attachment').update({ deleted_at: new Date().toISOString() }).eq('id', r.id).select('id')
    // No row: somebody was faster, or the right is gone. The list shows which.
    setError(error || !data?.length ? x.removeError : undefined)
    onChange()
    // The button that opened the photo is gone.
    heading.current?.focus()
  }

  // A photo that was sent from here is shown from this phone, not downloaded again.
  const local = (id: string) => picked.find((p) => p.id === id)?.url
  const waiting = picked.filter((p) => p.state !== 'sent')
  const sending = picked.some((p) => p.state === 'sending')
  const room = MAX_PHOTOS - (rows?.length ?? 0) - waiting.length
  const name = (r: Row) =>
    x.photoBy.replace('{n}', String(rows!.indexOf(r) + 1)).replace('{count}', String(rows!.length)).replace('{who}', r.uploaded_by ?? t.settings.groups.left)
  const big = rows?.find((r) => r.id === open)
  const message = error ?? pickError

  if (!canAdd && !error && !rows?.length) return null
  return (
    <section className="card">
      <h2 ref={heading} tabIndex={-1}>
        {x.title}
      </h2>
      {message && (
        <p className="login-error" role="alert">
          {message}
        </p>
      )}
      {rows?.length === 0 && waiting.length === 0 && <p className="muted">{x.none}</p>}
      {!!rows?.length && (
        <ul className="photos">
          {rows.map((r) => {
            const src = local(r.id) ?? urls[r.id]
            return (
              <li key={r.id}>
                <button
                  className="photo"
                  type="button"
                  aria-label={name(r)}
                  onClick={() => show(r)}
                  // Downloads a photo only when it comes into view.
                  ref={(el) => {
                    if (!el || local(r.id) || asked.current.has(r.id)) return
                    const io = new IntersectionObserver((seen) => {
                      if (!seen.some((s) => s.isIntersecting)) return
                      io.disconnect()
                      void load(r)
                    })
                    io.observe(el)
                    return () => io.disconnect()
                  }}
                >
                  {src ? <img src={src} alt="" /> : <span className="muted">{src === null ? x.notLoaded : x.loading}</span>}
                </button>
              </li>
            )
          })}
        </ul>
      )}
      <PickedPhotos picked={waiting} onRemove={(p) => drop(p.id)} onRetry={(p) => void sendNow([p])} />
      <p className="muted photo-note" role="status">
        {preparing ? x.preparing : sending ? x.sending : waiting.length ? x.someFailed : ''}
      </p>
      {canAdd && rows && (room > 0 ? <AddPhotos busy={preparing || sending} onFiles={(files) => void add(files, room).then((list) => (list.length ? sendNow(list) : undefined))} /> : <p className="muted">{x.full.replace('{n}', String(MAX_PHOTOS))}</p>)}
      {big && (
        <Overlay onCancel={() => setOpen(undefined)}>
          <div className="card dialog photo-view" role="dialog" aria-modal="true" aria-label={name(big)}>
            {(local(big.id) ?? urls[big.id]) ? (
              <img src={local(big.id) ?? urls[big.id]!} alt={name(big)} />
            ) : (
              <p role="status">{urls[big.id] === null ? x.notLoaded : x.loading}</p>
            )}
            <div className="page-head">
              <span className="muted">
                {big.uploaded_by ?? t.settings.groups.left}, {showDateTime(big.created_at, tenant)}
              </span>
              <div className="spacer" />
              {big.can_remove && (
                <button className="btn btn-danger" type="button" onClick={() => void remove(big)}>
                  {x.remove}
                </button>
              )}
              <button className="btn btn-main" type="button" autoFocus onClick={() => setOpen(undefined)}>
                {t.ticket.dialog.close}
              </button>
            </div>
          </div>
        </Overlay>
      )}
      {dialog}
    </section>
  )
}
