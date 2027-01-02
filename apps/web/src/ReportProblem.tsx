import { useEffect, useRef, useState, type FormEvent } from 'react'
import { Link, useParams } from 'react-router'
import { t } from './i18n'
import { AddPhotos, MAX_PHOTOS, PickedPhotos, usePicked, type Picked } from './Photos'
import { supabase } from './supabase'
import type { Ticket } from './Ticket'
import { personName, ticketNo } from './Tickets'
import { placeName } from './tree'
import type { Tables } from './types/database'

// Story 12.5: Report a problem (docs/assetly-screens.html, Report a problem). Opened from the asset page, which is
// also where a QR scan lands. raise_ticket checks the right, the scope and the asset again.
type Asset = Pick<Tables<'asset_view'>, 'tag' | 'name' | 'status' | 'location_id'>
type Place = { id: string; parent_id: string | null; name: string }
type Loaded = { asset?: Asset; places: Place[]; open: Ticket[]; count: number; error: boolean }

const r = t.report
const SHOWN = 3
const kinds = ['breakdown', 'request'] as const

// disposed, no right, or out of scope: sending again does not help.
const reportError = (e: { code?: string }) => (['22023', '42501', 'P0002'].includes(e.code ?? '') ? r.notAllowed : r.failed)

export function ReportProblemPage({ tenantId, canReport }: { tenantId: string; canReport: boolean }) {
  const { assetId = '' } = useParams()
  const [loaded, setLoaded] = useState<Loaded>()
  const [kind, setKind] = useState<(typeof kinds)[number]>('breakdown')
  const [title, setTitle] = useState('')
  const [details, setDetails] = useState('')
  const [error, setError] = useState<string>()
  const [busy, setBusy] = useState(false)
  const sending = useRef(false)
  const photos = usePicked()
  const [sent, setSent] = useState<{ id: string; no?: number; group?: string | null }>()

  useEffect(() => {
    let live = true
    void Promise.all([
      supabase.from('asset_view').select('tag, name, status, location_id').eq('id', assetId),
      supabase.from('location').select('id, parent_id, name').is('deleted_at', null),
      // Newest first: the one most likely to be the same problem.
      supabase
        .from('ticket')
        .select('id', { count: 'exact' })
        .eq('asset_id', assetId)
        .in('status', ['new', 'assigned', 'in_progress', 'on_hold'])
        .is('deleted_at', null)
        .order('ticket_no', { ascending: false })
        .limit(SHOWN),
    ]).then(async ([a, l, o]) => {
      const found = await Promise.all((o.data ?? []).map((x) => supabase.rpc('ticket_detail', { p_ticket_id: x.id })))
      if (!live) return
      setLoaded({
        asset: a.data?.[0],
        places: l.data ?? [],
        open: found.flatMap((f) => f.data ?? []),
        count: o.count ?? 0,
        error: !!o.error || found.some((f) => f.error),
      })
    })
    return () => {
      live = false
    }
  }, [assetId])

  async function send(ev: FormEvent) {
    ev.preventDefault()
    // A ref, because a second tap can come before the button is drawn as disabled.
    if (sending.current || photos.preparing || !title.trim()) return
    sending.current = true
    setBusy(true)
    setError(undefined)
    const { data: id, error } = await supabase.rpc('raise_ticket', { p_asset_id: assetId, p_ticket_type: kind, p_title: title, p_details: details })
    if (id && !error) {
      // The ticket is there now. If its number and group cannot be read, that is not a failed send.
      const { data } = await supabase.from('ticket').select('ticket_no, assignment_group(name)').eq('id', id)
      const row = data?.[0]
      // The rules picked the group (12.7). Null: none fitted.
      setSent({ id, no: row?.ticket_no, group: row && (row.assignment_group?.name ?? null) })
      // 12.12: after the ticket, so a photo that fails never costs the report. Not awaited: Sent shows at once.
      void photos.send(photos.picked, tenantId, id)
    } else setError(reportError(error ?? {}))
    setBusy(false)
    sending.current = false
  }

  if (!loaded) return <p className="muted" role="status">{t.assetDetail.loading}</p>
  const { asset, open, count } = loaded
  if (!asset) return <p className="muted">{t.assetDetail.notFound}</p>
  const back = `/assets/${assetId}`
  const heading = !sent ? r.title : sent.no === undefined ? r.sentPlain : r.sent.replace('{no}', ticketNo(sent.no))

  return (
    <div className="narrow">
      <title>{`${heading} · ${t.app.name}`}</title>
      <span className="muted">
        <Link className="row-link" to={back}>
          {asset.name}
        </Link>
        {` / ${asset.tag} · ${placeName(loaded.places, asset.location_id)}`}
      </span>
      {sent ? (
        <>
          {/* The Send button is gone, so focus goes to the answer and a screen reader says it. */}
          <h1 tabIndex={-1} ref={(el) => el?.focus()}>
            {heading}
          </h1>
          <p>{sent.group === undefined ? r.sentLine : sent.group === null ? r.sentNoGroup : r.sentGroup.replace('{group}', sent.group)}</p>
          <SentPhotos picked={photos.picked} onRetry={(p) => void photos.send([p], tenantId, sent.id)} />
          {/* replace: Back on the phone must not open an empty form. */}
          <div className="ticket-actions">
            <Link className="btn" to={back} replace>
              {r.back}
            </Link>
            <Link className="btn btn-main" to={`/tickets/${sent.id}`} replace>
              {r.openTicket}
            </Link>
          </div>
        </>
      ) : (
        <>
          <h1>{heading}</h1>
          {!canReport || asset.status === 'disposed' ? (
            <p className="muted">{r.notAllowed}</p>
          ) : loaded.error ? (
            <p className="login-error ticket-error" role="alert">
              {r.loadError}
            </p>
          ) : (
            <>
              {open.length > 0 && <OpenTickets tickets={open} count={count} />}
              <form onSubmit={(ev) => void send(ev)}>
                <div className="legend" id="report-kind">
                  {r.kind}
                </div>
                <div className="choices" role="radiogroup" aria-labelledby="report-kind">
                  {kinds.map((x) => (
                    <label key={x}>
                      <input type="radio" name="kind" value={x} checked={kind === x} onChange={() => setKind(x)} />
                      <span>
                        {t.tickets.types[x]}
                        <span className="muted sub">{r.kinds[x]}</span>
                      </span>
                    </label>
                  ))}
                </div>
                <label className="field legend">
                  {r.what}
                  <input name="title" value={title} maxLength={200} placeholder={r.whatHint} autoComplete="off" required onChange={(ev) => setTitle(ev.target.value)} />
                </label>
                <label className="field">
                  {r.details}
                  <textarea name="details" rows={3} value={details} maxLength={4000} onChange={(ev) => setDetails(ev.target.value)} />
                </label>
                <div className="legend" id="report-photos">
                  {r.photos}
                </div>
                <div role="group" aria-labelledby="report-photos">
                  {photos.error && (
                    <p className="login-error" role="alert">
                      {photos.error}
                    </p>
                  )}
                  <PickedPhotos picked={photos.picked} onRemove={(p) => photos.drop(p.id)} />
                  <p className="muted photo-note" role="status">
                    {photos.preparing ? t.photos.preparing : ''}
                  </p>
                  {photos.picked.length < MAX_PHOTOS ? (
                    <AddPhotos busy={busy || photos.preparing} onFiles={(files) => void photos.add(files, MAX_PHOTOS - photos.picked.length)} />
                  ) : (
                    <p className="muted">{t.photos.full.replace('{n}', String(MAX_PHOTOS))}</p>
                  )}
                </div>
                {error && (
                  <p className="login-error" role="alert">
                    {error}
                  </p>
                )}
                <div className="ticket-actions">
                  <button className="btn btn-main" type="submit" disabled={busy || photos.preparing || !title.trim()}>
                    {r.send}
                  </button>
                </div>
              </form>
            </>
          )}
        </>
      )}
    </div>
  )
}

// How the photos are doing after the ticket was sent. A failed one can be tried again; the ticket stays as it is.
function SentPhotos({ picked, onRetry }: { picked: Picked[]; onRetry: (p: Picked) => void }) {
  if (picked.length === 0) return null
  const failed = picked.filter((p) => p.state === 'failed').length
  const going = picked.some((p) => p.state === 'sending')
  return (
    <>
      <p role="status">{going ? r.photosGoing : failed ? '' : r.photosSent}</p>
      {!going && failed > 0 && (
        <p className="login-error" role="alert">
          {r.photosFailed}
        </p>
      )}
      <PickedPhotos picked={picked} onRetry={going ? undefined : onRetry} />
    </>
  )
}

// What is already open on this asset. It only informs: a new ticket can still be sent.
function OpenTickets({ tickets, count }: { tickets: Ticket[]; count: number }) {
  const one = tickets.length === 1 && count === 1
  const name = (x: Ticket) => `${ticketNo(x.ticket_no)} ${x.title.replace(/\.$/, '')}`
  const state = (x: Ticket) => {
    const status = t.tickets.statuses[x.status as keyof typeof t.tickets.statuses] ?? x.status
    return `. ${status}, ${x.assignee_user_id ? personName(x.assignee_user_id, x.assignee_name) : r.open.noOne}.`
  }
  return (
    <div className="banner open-tickets">
      <b>{one ? r.open.one : r.open.many.replace('{n}', String(count))}</b>
      {tickets.map((x) =>
        one ? (
          <div key={x.id}>
            {name(x)}
            {state(x)}
            <br />
            <Link className="row-link" to={`/tickets/${x.id}`}>
              {r.open.link.replace('{no}', ticketNo(x.ticket_no))}
            </Link>{' '}
            {r.open.same}
          </div>
        ) : (
          // The whole line opens the ticket: easier to hit with a thumb.
          <Link key={x.id} className="open-ticket" to={`/tickets/${x.id}`}>
            <span className="row-link">{name(x)}</span>
            {state(x)}
          </Link>
        ),
      )}
      {count > tickets.length && <div>{r.open.more.replace('{n}', String(count - tickets.length))}</div>}
      {!one && <div>{r.open.sameMany}</div>}
    </div>
  )
}
