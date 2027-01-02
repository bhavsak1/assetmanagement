import { useEffect, useRef, useState } from 'react'
import { Link, useParams } from 'react-router'
import { showDateTime, useFmt } from './format'
import { t } from './i18n'
import { supabase } from './supabase'
import { ticketNo } from './Tickets'

// Story 12.11: email the vendor from a ticket (docs/assetly-screens.html, Vendor email). The service writes the preview
// and the email with the same code; this page sends ids, the note and the fingerprint of the preview it showed.
type Contact = { id: string; name: string; email: string; is_primary: boolean }
type Vendor = { id: string; name: string; coverage_type: string; contacts: Contact[] }
type Mail = { to: string; reply_to: string; subject: string; text: string }
type Draft = {
  ticket_no: number; vendors: Vendor[]; vendor_id: string | null; contact_id: string | null; mail: Mail | null; seen: string | null
  blocked: keyof typeof v.blocked | null; next_at: string | null; last_at: string | null
}
type Reply = { error?: string; status?: 'sent' | 'waiting' | 'failed'; at?: string }

const v = t.vendorEmail
const NOTE_MAX = 1000
const TYPING = 400 // ms without a key before the preview is asked again

async function post<T>(path: string, body: object): Promise<{ status: number; json: T & Reply }> {
  const token = (await supabase.auth.getSession()).data.session?.access_token ?? ''
  const r = await fetch(`${import.meta.env.VITE_API_URL}${path}`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  }).catch(() => null)
  return { status: r?.status ?? 0, json: ((await r?.json().catch(() => null)) ?? {}) as T & Reply }
}

const errorText = (code?: string) => (v.errors as Record<string, string>)[code ?? ''] ?? v.errors.failed

export function VendorEmailPage() {
  const { ticketId = '' } = useParams()
  const tenant = useFmt()
  const [pick, setPick] = useState<{ vendor_id?: string; contact_id?: string }>({})
  const [note, setNote] = useState('')
  const [version, setVersion] = useState(0)
  const [shown, setShown] = useState<{ key: string; draft?: Draft; error?: string }>()
  const [error, setError] = useState<string>()
  const [busy, setBusy] = useState(false)
  const sending = useRef(false)
  const [done, setDone] = useState<{ status: 'sent' | 'waiting'; to: string; at?: string }>()

  const base = `/tickets/${ticketId}/vendor-email`
  const key = JSON.stringify([ticketId, pick, note, version])
  const typed = useRef(note)
  useEffect(() => {
    let live = true
    const wait = typed.current === note ? 0 : TYPING
    typed.current = note
    const timer = setTimeout(() => {
      void post<Draft>(`${base}/preview`, { ...pick, note }).then(({ status, json }) => {
        if (!live) return
        // The vendor or contact picked here is not available any more: start again from the first.
        if (status === 409 && json.error === 'changed' && pick.vendor_id) {
          setError(v.errors.changed)
          setPick({})
        } else setShown(status === 200 ? { key, draft: json } : { key, error: errorText(json.error) })
      })
    }, wait)
    return () => {
      live = false
      clearTimeout(timer)
    }
  }, [base, key, note, pick])

  const draft = shown?.draft
  const fresh = shown?.key === key // what is on the screen is what would go out
  const no = draft ? ticketNo(draft.ticket_no) : ''
  const vendor = draft?.vendors.find((x) => x.id === draft.vendor_id)

  async function send() {
    // A ref, because a second tap can come before the button is drawn as disabled.
    if (sending.current || !fresh || !draft?.mail) return
    sending.current = true
    setBusy(true)
    setError(undefined)
    const { status, json } = await post(base, { vendor_id: draft.vendor_id, contact_id: draft.contact_id, seen: draft.seen, note })
    sending.current = false
    setBusy(false)
    if (status === 200 && (json.status === 'sent' || json.status === 'waiting')) return setDone({ status: json.status, to: draft.mail.to, at: json.at })
    // A limit or a closed ticket is said by the new draft. Without an answer, it says whether the email was saved.
    setError(json.status === 'failed' ? v.errors.refused.replace('{to}', draft.mail.to) : json.error && json.error in v.blocked ? undefined : status === 0 ? v.errors.noAnswer : errorText(json.error))
    setVersion((n) => n + 1)
  }

  const back = (
    <Link className="btn btn-main" to={`/tickets/${ticketId}`}>
      {no ? v.back.replace('{no}', no) : v.backPlain}
    </Link>
  )
  const when = (at: string | null | undefined) => (at ? showDateTime(at, tenant) : '')
  const blocked = draft?.blocked

  return (
    <>
      <title>{`${v.title} ${no} · ${t.app.name}`}</title>
      <div className="page-head">
        <div className="ticket-title">
          <span className="muted">
            <Link className="row-link" to="/tickets">
              {t.pages.tickets}
            </Link>
            {no && (
              <>
                {' / '}
                <Link className="row-link" to={`/tickets/${ticketId}`}>
                  {no}
                </Link>
              </>
            )}
          </span>
          <h1>{v.title}</h1>
        </div>
      </div>
      {done ? (
        <div className="narrow">
          <p className={done.status === 'sent' ? 'save-ok' : 'banner'} role="status">
            {v[done.status].replace('{to}', done.to).replace('{time}', when(done.at))}
          </p>
          <div className="ticket-actions">{back}</div>
        </div>
      ) : (
        <>
          {error && (
            <p className="login-error ticket-error" role="alert">
              {error}
            </p>
          )}
          {!shown && (
            <p className="muted" role="status">
              {v.loading}
            </p>
          )}
          {shown?.error && (
            <div className="narrow">
              <p className="login-error" role="alert">
                {shown.error}
              </p>
              <div className="ticket-actions">{back}</div>
            </div>
          )}
          {blocked && blocked !== 'no_contact' && (
            <div className="narrow">
              <p className="banner" role="status">
                {v.blocked[blocked].replace('{last}', when(draft.last_at)).replace('{next}', when(draft.next_at))}
              </p>
              <div className="ticket-actions">{back}</div>
            </div>
          )}
          {draft && (!blocked || blocked === 'no_contact') && (
            <>
              <div className="split">
                <section className="card mail-form">
                  <label className="field">
                    {v.vendor}
                    <select name="vendor" value={draft.vendor_id ?? ''} disabled={busy} onChange={(ev) => setPick({ vendor_id: ev.target.value })}>
                      {draft.vendors.map((x) => (
                        <option key={x.id} value={x.id}>
                          {`${x.name} (${(t.coverage.types as Record<string, string>)[x.coverage_type] ?? x.coverage_type})`}
                        </option>
                      ))}
                    </select>
                    <span className="muted hint">{v.vendorHint}</span>
                  </label>
                  {!!vendor?.contacts.length && (
                    <label className="field">
                      {v.contact}
                      <select name="contact" value={draft.contact_id ?? ''} disabled={busy} onChange={(ev) => setPick({ vendor_id: vendor.id, contact_id: ev.target.value })}>
                        {vendor.contacts.map((c) => (
                          <option key={c.id} value={c.id}>
                            {c.is_primary ? v.primary.replace('{name}', c.name) : c.name}
                          </option>
                        ))}
                      </select>
                    </label>
                  )}
                  <label className="field">
                    {v.note}
                    <textarea name="note" rows={3} maxLength={NOTE_MAX} value={note} disabled={busy} onChange={(ev) => setNote(ev.target.value)} />
                  </label>
                </section>
                <div className="stack">
                  {draft.mail ? (
                    <section className="card mail" aria-label={v.preview} aria-busy={!fresh}>
                      <dl className="kv">
                        <dt>{v.to}</dt>
                        <dd>{draft.mail.to}</dd>
                        <dt>{v.replyTo}</dt>
                        <dd>{draft.mail.reply_to}</dd>
                        <dt>{v.subject}</dt>
                        <dd>
                          <b>{draft.mail.subject}</b>
                        </dd>
                      </dl>
                      <pre>{draft.mail.text}</pre>
                    </section>
                  ) : (
                    <p className="banner mail-none" role="status">
                      {v.blocked.no_contact.replace('{vendor}', vendor?.name ?? '')}
                    </p>
                  )}
                </div>
              </div>
              {draft.mail && (
                <div className="page-head legend send-bar">
                  <div className="spacer" />
                  <button className="btn btn-main" type="button" disabled={busy || !fresh} onClick={() => void send()}>
                    {busy ? v.sending : v.send}
                  </button>
                </div>
              )}
            </>
          )}
        </>
      )}
    </>
  )
}
