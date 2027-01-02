import { useEffect, useState, type FormEvent, type ReactNode } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import { More } from './AssetDetail'
import { bestLine } from './Coverage'
import { Overlay } from './Dialog'
import { showDate, showDateTime, useFmt } from './format'
import { t } from './i18n'
import { TicketPhotos } from './Photos'
import { CompletionForm } from './Service'
import { supabase } from './supabase'
import { personName, Priority, ticketNo, TicketStatus, timeSpan } from './Tickets'
import { placeName, placeTitle } from './tree'
import type { Database } from './types/database'

// Story 12.4: the ticket page (docs/assetly-screens.html, Ticket page). ticket_detail says which actions this person
// may do on this ticket now, from the same rules the actions check (12_4_ticket_screens.sql). This page only lays
// the buttons out; the database decides again on every click.
type Fn = Database['public']['Functions']
type Nullable<T, K extends keyof T> = Omit<T, K> & { [P in K]: T[P] | null }
export type Ticket = Nullable<
  Fn['ticket_detail']['Returns'][number],
  'details' | 'asset_name' | 'tag' | 'location_id' | 'assignment_group_id' | 'group_name' | 'lead_name' | 'backup_name' | 'assignee_user_id'
  | 'assignee_name' | 'assignee_role' | 'reported_by_user_id' | 'reported_by_name' | 'obligation_name' | 'obligation_due_date'
  | 'respond_by' | 'responded_at' | 'fix_by' | 'held_at' | 'finished_at'
>
export type Step = Nullable<Fn['ticket_timeline']['Returns'][number], 'actor_user_id' | 'actor_name' | 'note' | 'to_name'>
type Line = Fn['asset_coverage']['Returns'][number]
type Place = { id: string; parent_id: string | null; name: string }
export type Action = 'take' | 'assign' | 'move' | 'start' | 'hold' | 'resume' | 'finish' | 'refuse' | 'edit' | 'cancel' | 'reopen' | 'email_vendor'
type Values = { person: string; group: string; reason: string; title: string; priority: string }

const d = t.ticket
const MAX_TEXT = 2000 // ticket_event.note
const withDialog: readonly Action[] = ['assign', 'move', 'edit', 'hold', 'finish', 'refuse', 'cancel']
const needsReason: readonly Action[] = ['move', 'hold', 'refuse', 'cancel']

// Where each allowed action goes: the one main button, the plain buttons, or the More menu.
export function layout(x: Pick<Ticket, 'status' | 'assignment_group_id'> & { actions: string[] }) {
  const can = (a: Action) => x.actions.includes(a)
  const working = x.status === 'in_progress' || x.status === 'on_hold'
  // Refuse is open only to the person who has the ticket, so for them Start comes before Reassign.
  const first: Action[] = working ? ['finish', 'resume'] : can('refuse') ? ['start'] : ['assign', 'take', 'reopen']
  // A ticket without a group needs one before anybody can work on it.
  if (!x.assignment_group_id) first.push('move')
  const main = first.find(can)
  // Somebody who reported the ticket and does not work on tickets has Cancel only: no menu for one item.
  const more = can('move') ? (['assign', 'move', 'edit', 'email_vendor', 'cancel'] as const).filter((a) => can(a) && a !== main && (a !== 'assign' || working) && (a !== 'email_vendor' || can('assign'))) : []
  // Email vendor is a button for the person who has the ticket, and in the menu for a lead (12.11).
  const plain = (['email_vendor', 'assign', 'take', 'start', 'refuse', 'hold', 'cancel'] as const).filter((a) => can(a) && a !== main && !(more as Action[]).includes(a))
  return { main, plain, more }
}

function send(a: Exclude<Action, 'finish' | 'email_vendor'>, x: Ticket, v: Values) {
  const p_ticket_id = x.id
  switch (a) {
    case 'take':
      return supabase.rpc('take_ticket', { p_ticket_id })
    case 'assign':
      return supabase.rpc('assign_ticket', { p_ticket_id, p_user_id: v.person })
    case 'move':
      return supabase.rpc('move_ticket', { p_ticket_id, p_assignment_group_id: v.group, p_reason: v.reason })
    case 'start':
      return supabase.rpc('start_ticket', { p_ticket_id })
    case 'hold':
      return supabase.rpc('hold_ticket', { p_ticket_id, p_reason: v.reason })
    case 'resume':
      return supabase.rpc('resume_ticket', { p_ticket_id })
    case 'refuse':
      return supabase.rpc('refuse_ticket', { p_ticket_id, p_reason: v.reason })
    case 'edit':
      // Only what was changed here, so a colleague's change to the other field stays.
      return supabase.rpc('edit_ticket', { p_ticket_id, ...(v.title.trim() !== x.title && { p_title: v.title }), ...(v.priority !== x.priority && { p_priority: v.priority }) })
    case 'cancel':
      return supabase.rpc('cancel_ticket', { p_ticket_id, p_reason: v.reason })
    case 'reopen':
      return supabase.rpc('reopen_ticket', { p_ticket_id })
  }
}

// The codes of the 12.3 actions. stale: what the page shows is no longer true, so it reloads.
export function ticketError(e: { code?: string }): { text: string; stale: boolean } {
  if (e.code === '22023') return { text: d.errors.changed, stale: true }
  if (e.code === '42501') return { text: d.errors.noPermission, stale: true }
  if (e.code === 'P0002') return { text: d.errors.gone, stale: true }
  if (e.code === '23514') return { text: d.errors.target, stale: false }
  if (e.code === '23502') return { text: d.errors.reason, stale: false }
  return { text: d.errors.failed, stale: false }
}

export function stepText(s: Step, type: string, tenant?: Parameters<typeof showDate>[1]): { title: string; lines: string[] } {
  const l = d.timeline
  const data = (s.data ?? {}) as Record<string, string | null>
  const key =
    s.kind === 'opened' ? (type === 'planned' && s.actor_user_id ? 'plannedBy' : type)
    : s.kind === 'assigned' && data.to === s.actor_user_id ? 'took'
    // 12.8: what the job did, and why.
    : data.reason === 'paused' ? 'cancelledPaused'
    : data.reason === 'removed' ? 'cancelledRemoved'
    // 12.10: the timer, not a refusal.
    : data.reason === 'late' ? 'backupLate'
    : data.to_due ? 'dueMoved'
    // 12.11: no name for somebody who may not see vendors.
    : s.kind.startsWith('vendor_') && !s.to_name ? `${s.kind}_unnamed`
    : s.kind === 'reopened' && !s.actor_user_id ? 'reopenedAuto'
    : s.kind
  // The system cancels the next ticket of a service when an undo reopens the one before it.
  const title = (data.reopened_no ? l.cancelledForReopened.replace('{no}', ticketNo(Number(data.reopened_no))) : ((l as unknown as Record<string, string>)[key] ?? key))
    .replace('{who}', personName(s.actor_user_id, s.actor_name))
    .replace('{to}', s.to_name ?? t.settings.groups.left)
  const change = (field: string, from?: string | null, to?: string | null) =>
    from && to ? [l.change.replace('{field}', field).replace('{from}', from).replace('{to}', to)] : []
  const prio = (p?: string | null) => (p ? t.tickets.priorities[p as keyof typeof t.tickets.priorities] : p)
  // 12.7: what gave a new ticket its group. Nothing for a ticket with no group, or from before the rules.
  const route = s.kind === 'opened' && s.to_name ? [(data.rule_id ? l.byRule : l.byDefault).replace('{to}', s.to_name)] : []
  const why = s.kind === 'vendor_email_failed' ? [l.vendorEmailWhy[data.reason as keyof typeof l.vendorEmailWhy] ?? l.vendorEmailWhy.failed] : []
  return {
    title,
    lines: [...route, ...why, ...(s.note ? [s.note] : []), ...change(d.dialog.edit.name, data.from_title, data.to_title), ...change(t.tickets.priority, prio(data.from_priority), prio(data.to_priority)),
      ...(data.from_due && data.to_due ? change(l.dueDate, showDate(data.from_due, tenant), showDate(data.to_due, tenant)) : [])],
  }
}

export function TicketPage({ tenantId, can }: { tenantId: string; can: (domain: string, operation: string) => boolean }) {
  const { ticketId = '' } = useParams()
  const navigate = useNavigate()
  const tenant = useFmt()
  const [loaded, setLoaded] = useState<{ id: string; ticket?: Ticket; steps: Step[]; error: boolean; at: number }>()
  const [version, setVersion] = useState(0)
  const [places, setPlaces] = useState<Place[]>([])
  const [cover, setCover] = useState<{ best?: Line; vendor?: string | null }>({})
  const [dialog, setDialog] = useState<Action>()
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string>()
  const [comment, setComment] = useState('')
  const canCoverage = can('coverage_contract', 'view')

  useEffect(() => {
    let live = true
    void Promise.all([supabase.rpc('ticket_detail', { p_ticket_id: ticketId }), supabase.rpc('ticket_timeline', { p_ticket_id: ticketId })]).then(
      ([tk, tl]) => live && setLoaded({ id: ticketId, ticket: tk.data?.[0], steps: tl.data ?? [], error: !!(tk.error ?? tl.error), at: Date.now() }),
    )
    return () => {
      live = false
    }
  }, [ticketId, version])

  const ticket = loaded?.id === ticketId ? loaded.ticket : undefined
  const assetId = ticket?.asset_id
  useEffect(() => {
    if (!assetId) return
    let live = true
    void Promise.all([
      supabase.from('location').select('id, parent_id, name').is('deleted_at', null),
      canCoverage ? supabase.rpc('asset_coverage', { p_asset_ids: [assetId] }) : undefined,
    ]).then(async ([l, c]) => {
      const best = bestLine(c?.data ?? [])
      const vendor = best && (await supabase.from('vendor_view').select('name').eq('id', best.vendor_id)).data?.[0]?.name
      if (!live) return
      setPlaces(l.data ?? [])
      setCover({ best, vendor })
    })
    return () => {
      live = false
    }
  }, [assetId, canCoverage])

  if (loaded?.id !== ticketId) return <p className="muted" role="status">{d.loading}</p>
  if (loaded.error)
    return (
      <p className="login-error" role="alert">
        {d.errors.load}
      </p>
    )
  if (!ticket) return <p className="muted">{d.notFound}</p>

  // Runs one action or comment. Returns the message to show where the person typed, or nothing when it is settled.
  async function run(call: PromiseLike<{ error: { code?: string } | null }>): Promise<string | undefined> {
    setBusy(true)
    setError(undefined)
    const { error } = await call
    setBusy(false)
    const e = error ? ticketError(error) : undefined
    if (e && !e.stale) return e.text
    setDialog(undefined)
    setError(e?.text)
    setVersion((n) => n + 1)
  }
  function press(a: Action) {
    if (withDialog.includes(a)) {
      setError(undefined)
      return setDialog(a)
    }
    if (a === 'email_vendor') return void navigate(`/tickets/${ticketId}/vendor-email`)
    if (a === 'finish') return
    void run(send(a, ticket!, { person: '', group: '', reason: '', title: '', priority: '' })).then((text) => text && setError(text))
  }
  async function addComment(ev: FormEvent) {
    ev.preventDefault()
    const text = await run(supabase.rpc('comment_ticket', { p_ticket_id: ticketId, p_comment: comment }))
    if (text) setError(text)
    else setComment('')
  }

  const no = ticketNo(ticket.ticket_no)
  const { main, plain, more } = layout(ticket)
  const label = (a: Action) =>
    a === 'assign' && ticket.status !== 'new' ? d.actions.reassign : a === 'move' && !ticket.assignment_group_id ? d.actions.moveFirst : d.actions[a]
  const button = (a: Action, className: string) => (
    <button key={a} className={className} type="button" disabled={busy} onClick={() => press(a)}>
      {label(a)}
    </button>
  )
  const assignee = personName(ticket.assignee_user_id, ticket.assignee_name)

  return (
    <>
      <title>{`${no} ${ticket.title} · ${t.app.name}`}</title>
      <div className="page-head">
        <div className="ticket-title">
          <span className="muted">
            <Link className="row-link" to="/tickets">
              {t.pages.tickets}
            </Link>
            {` / ${no}`}
          </span>
          <h1>
            {ticket.title} <TicketStatus status={ticket.status} />
          </h1>
        </div>
        <div className="spacer" />
        {(main || plain.length > 0 || more.length > 0) && (
          <div className="ticket-actions">
            {more.length > 0 && <More>{more.map((a) => button(a, a === 'cancel' ? 'menu-item danger' : 'menu-item'))}</More>}
            {plain.map((a) => button(a, 'btn'))}
            {main && button(main, 'btn btn-main')}
          </div>
        )}
      </div>
      {error && (
        <p className="login-error ticket-error" role="alert">
          {error}
        </p>
      )}
      <dl className="summary card ticket-summary">
        <Fact name={t.tickets.priority}>
          <Priority value={ticket.priority} />
        </Fact>
        <Fact name={t.tickets.group}>{ticket.group_name ?? <span className="muted">{t.tickets.noGroup}</span>}</Fact>
        <Fact name={t.tickets.col.assignee}>
          {ticket.assignee_user_id ? withRole(assignee, ticket.assignee_role) : <span className="muted">{assignee}</span>}
        </Fact>
        <Fact name={d.sla.respondBy}>
          <Target by={ticket.status === 'cancelled' ? null : ticket.respond_by} metAt={ticket.responded_at} now={loaded.at} />
        </Fact>
        <Fact name={d.sla.fixBy}>
          <Target by={ticket.status === 'cancelled' ? null : ticket.fix_by} metAt={ticket.finished_at} heldAt={ticket.held_at} now={loaded.at} />
        </Fact>
      </dl>
      <div className="split">
        <section className="card side">
          <h2>{d.problem}</h2>
          <p className={ticket.details ? 'details' : 'muted'}>{ticket.details ?? d.noDetails}</p>
          <dl className="kv">
            <dt>{t.tickets.col.asset}</dt>
            <dd>
              {ticket.asset_name ? (
                <>
                  <Link className="row-link" to={`/assets/${ticket.asset_id}`}>
                    {ticket.asset_name}
                  </Link>{' '}
                  <span className="muted">{ticket.tag}</span>
                </>
              ) : (
                '—'
              )}
            </dd>
            <dt>{d.location}</dt>
            <dd title={placeTitle(places, ticket.location_id)}>{placeName(places, ticket.location_id)}</dd>
            <dt>{t.tickets.type}</dt>
            <dd>{t.tickets.types[ticket.ticket_type as keyof typeof t.tickets.types] ?? ticket.ticket_type}</dd>
            {ticket.obligation_due_date && (
              <>
                {ticket.obligation_name && (
                  <>
                    <dt>{d.service}</dt>
                    <dd>{ticket.obligation_name}</dd>
                  </>
                )}
                <dt>{d.due}</dt>
                <dd>{showDate(ticket.obligation_due_date, tenant)}</dd>
              </>
            )}
            <dt>{d.reportedBy}</dt>
            <dd>
              {ticket.reported_by_user_id ? personName(ticket.reported_by_user_id, ticket.reported_by_name) : d.automatic}, <span className="nowrap">{showDateTime(ticket.created_at, tenant)}</span>
            </dd>
            {ticket.assignment_group_id && (
              <>
                <dt>{d.lead}</dt>
                <dd>{ticket.lead_name ?? '—'}</dd>
                <dt>{d.backup}</dt>
                <dd>{ticket.backup_name ?? '—'}</dd>
              </>
            )}
            {canCoverage && (
              <>
                <dt>{d.coverage}</dt>
                <dd>
                  {coverText(cover.best, cover.vendor)}
                </dd>
              </>
            )}
          </dl>
        </section>
        <div className="stack">
          {ticket.status === 'done' && <Finished ticket={ticket} on={(loaded.steps.find((s) => s.kind === 'done')?.data as { done_on?: string } | undefined)?.done_on} can={can} />}
          <TicketPhotos key={ticketId} tenantId={tenantId} ticketId={ticketId} canAdd={ticket.actions.includes('comment')} version={version} onChange={() => setVersion((n) => n + 1)} />
          <section className="card history">
            <h2>{d.timeline.title}</h2>
            {ticket.actions.includes('comment') && (
              <form className="comment" onSubmit={(ev) => void addComment(ev)}>
                <label className="field">
                  {d.timeline.comment}
                  <textarea name="comment" rows={2} maxLength={MAX_TEXT} value={comment} onChange={(ev) => setComment(ev.target.value)} />
                </label>
                <button className="btn" type="submit" disabled={busy || !comment.trim()}>
                  {d.timeline.add}
                </button>
              </form>
            )}
            <ol>
              {loaded.steps.map((s) => {
                const { title, lines: text } = stepText(s, ticket.ticket_type, tenant)
                return (
                  <li key={s.id}>
                    <b>{title}</b>{' '}
                    <span className="muted nowrap">
                      {showDateTime(s.created_at, tenant)}
                      {!s.actor_user_id && ` · ${d.automatic}`}
                    </span>
                    {text.map((line) => (
                      <p key={line}>{line}</p>
                    ))}
                  </li>
                )
              })}
            </ol>
          </section>
        </div>
      </div>
      {dialog === 'finish' && (
        <FinishDialog
          ticket={ticket}
          can={can}
          onClose={() => setDialog(undefined)}
          onDone={() => {
            setDialog(undefined)
            setVersion((n) => n + 1)
          }}
        />
      )}
      {dialog && dialog !== 'finish' && dialog !== 'email_vendor' && <TicketDialog action={dialog} ticket={ticket} busy={busy} onClose={() => setDialog(undefined)} onSend={(v) => run(send(dialog, ticket, v))} />}
    </>
  )
}

// "AMC · Atlas Services", with the state when it is not simply active.
const coverText = (best?: Line, vendor?: string | null) =>
  best
    ? [(t.coverage.groups as Record<string, string>)[best.coverage_group], vendor, best.status !== 'active' && (t.coverage.status as Record<string, string>)[best.status]].filter(Boolean).join(' · ')
    : t.coverage.status.none

const withRole = (name: string, role: string | null) => (d.roles[role as keyof typeof d.roles] ?? '{name}').replace('{name}', name)

function Fact({ name, children }: { name: string; children: ReactNode }) {
  return (
    <div>
      <dt>{name}</dt>
      <dd>{children}</dd>
    </div>
  )
}

// 12.10. One target: met or late once it is settled, else the time left or over. On hold stops the fix time.
// Null: a cancelled ticket, or one from before the targets.
function Target({ by, metAt, heldAt, now }: { by: string | null; metAt: string | null; heldAt?: string | null; now: number }) {
  const tenant = useFmt()
  const s = d.sla
  if (!by) return <>—</>
  const due = Date.parse(by)
  const at = metAt ?? heldAt
  const late = (at ? Date.parse(at) : now) > due
  const lateTag = <span className="tag status error">{s.late}</span>
  if (!metAt && heldAt)
    return (
      <>
        {s.paused} {late && lateTag}
      </>
    )
  const when = <span className="nowrap">{showDateTime(by, tenant)}</span>
  if (metAt)
    return (
      <>
        {when} {late ? lateTag : <span className="tag status ok">{s.met}</span>}
      </>
    )
  const left = (late ? s.lateBy : s.in).replace('{time}', timeSpan(due - now, true))
  return (
    <>
      {when} · <span className={late ? 'late nowrap' : 'nowrap'}>{left}</span>
    </>
  )
}

// The line on a finished ticket. The link and the word about undo are for people who can use them.
function Finished({ ticket, on, can }: { ticket: Ticket; on?: string; can: (domain: string, operation: string) => boolean }) {
  const tenant = useFmt()
  const f = d.finished
  const [before, after] = (can('service_record', 'update') ? f.whereUndo : f.where).replace('{asset}', ticket.asset_name ?? '').split('{link}')
  return (
    <p className="save-ok ticket-done">
      {f.on.replace('{date}', showDate(on, tenant))}
      {can('service_record', 'view') && (
        <>
          {' '}
          {before}
          <Link className="row-link" to={`/assets/${ticket.asset_id}?tab=service`}>
            {f.link}
          </Link>
          {after}
        </>
      )}
    </p>
  )
}

// Finish is the 5.2 completion form. It needs the company and, for a planned ticket, the kind of service.
function FinishDialog({ ticket, can, onClose, onDone }: { ticket: Ticket; can: (domain: string, operation: string) => boolean; onClose: () => void; onDone: () => void }) {
  const [row, setRow] = useState<{ tenant_id: string; obligation: { obligation_type: string } | null }>()
  const [failed, setFailed] = useState(false)
  useEffect(() => {
    let live = true
    void supabase
      .from('ticket')
      .select('tenant_id, obligation(obligation_type)')
      .eq('id', ticket.id)
      .then(({ data }) => {
        if (!live) return
        if (data?.[0]) setRow(data[0])
        else setFailed(true)
      })
    return () => {
      live = false
    }
  }, [ticket.id])
  return (
    <Overlay onCancel={onClose}>
      {row ? (
        <CompletionForm
          obligation={{ id: '', tenant_id: row.tenant_id, name: ticket.title, obligation_type: row.obligation?.obligation_type ?? 'service', next_due_date: null }}
          ticket={ticket}
          can={can}
          onDone={onDone}
          onCancel={onClose}
        />
      ) : (
        <div className="card dialog" role="dialog" aria-modal="true" aria-label={d.actions.finish}>
          <p role={failed ? 'alert' : 'status'}>{failed ? d.errors.failed : d.loading}</p>
          <button className="btn" type="button" onClick={onClose}>
            {d.dialog.close}
          </button>
        </div>
      )}
    </Overlay>
  )
}

// One dialog for the six actions that ask something first. A refusal that can be put right shows here and keeps the text.
function TicketDialog(props: { action: Exclude<Action, 'finish' | 'email_vendor'>; ticket: Ticket; busy: boolean; onClose: () => void; onSend: (v: Values) => Promise<string | undefined> }) {
  const { action, ticket, busy } = props
  const [v, setV] = useState<Values>({ person: '', group: '', reason: '', title: ticket.title, priority: ticket.priority })
  // Who or which group can take the ticket; undefined while it loads.
  const [choices, setChoices] = useState<{ id: string; text: string }[]>()
  const [error, setError] = useState<string>()
  const words: { title: string; ok: string; hint?: string } = d.dialog[action as keyof typeof d.dialog & ('assign' | 'move' | 'edit' | 'hold' | 'refuse' | 'cancel')]
  const title = (action === 'move' && !ticket.assignment_group_id ? d.dialog.move.titleFirst : words.title).replace('{no}', ticketNo(ticket.ticket_no))
  const group = ticket.group_name ?? ''
  const field = action === 'assign' ? 'person' : 'group'
  const choosing = action === 'assign' || action === 'move'
  const reason = needsReason.includes(action)

  useEffect(() => {
    if (!choosing) return
    let live = true
    const load =
      action === 'assign'
        ? supabase.rpc('ticket_assignees', { p_ticket_id: ticket.id }).then(({ data, error }) => ({ error, list: (data ?? []).map((p) => ({ id: p.user_id, text: withRole(p.display_name, p.role) })) }))
        : supabase
            .from('assignment_group')
            .select('id, name')
            .eq('is_active', true)
            .is('deleted_at', null)
            .order('name')
            .then(({ data, error }) => ({ error, list: (data ?? []).filter((g) => g.id !== ticket.assignment_group_id).map((g) => ({ id: g.id, text: g.name })) }))
    void load.then(({ error, list }) => {
      if (!live) return
      if (error) setError(d.errors.failed)
      else setChoices(list)
    })
    return () => {
      live = false
    }
  }, [action, choosing, ticket.id, ticket.assignment_group_id])

  const missing = (choosing && !v[field]) || (reason && !v.reason.trim()) || (action === 'edit' && !v.title.trim())
  async function submit(ev: FormEvent) {
    ev.preventDefault()
    if (missing || busy) return
    setError(await props.onSend(v))
  }

  return (
    <Overlay onCancel={props.onClose}>
      <form className="card dialog" role="dialog" aria-modal="true" aria-labelledby="ticket-dialog-title" onSubmit={(ev) => void submit(ev)} noValidate>
        <h2 id="ticket-dialog-title">{title}</h2>
        {action !== 'assign' && words.hint && <p className="muted">{words.hint}</p>}
        {error && (
          <p className="login-error" role="alert">
            {error}
          </p>
        )}
        {choosing &&
          (choices?.length === 0 ? (
            <p>{d.dialog[action].none.replace('{group}', group)}</p>
          ) : (
            <label className="field">
              {action === 'assign' ? d.dialog.assign.who : t.tickets.group}
              <select name={field} value={v[field]} autoFocus onChange={(ev) => setV({ ...v, [field]: ev.target.value })}>
                <option value="">{d.dialog[action].choose}</option>
                {choices?.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.text}
                  </option>
                ))}
              </select>
              {action === 'assign' && <span className="muted hint">{d.dialog.assign.hint.replace('{group}', group)}</span>}
            </label>
          ))}
        {action === 'edit' && (
          <>
            <label className="field">
              {d.dialog.edit.name}
              <input name="title" value={v.title} maxLength={200} autoFocus onChange={(ev) => setV({ ...v, title: ev.target.value })} />
            </label>
            <label className="field">
              {t.tickets.priority}
              <select name="priority" value={v.priority} onChange={(ev) => setV({ ...v, priority: ev.target.value })}>
                {Object.entries(t.tickets.priorities).map(([value, text]) => (
                  <option key={value} value={value}>
                    {text}
                  </option>
                ))}
              </select>
              {ticket.ticket_type !== 'planned' && <span className="muted hint">{d.dialog.edit.priorityHint}</span>}
            </label>
          </>
        )}
        {reason && (
          <label className="field">
            {d.dialog.reason}
            <textarea name="reason" rows={3} maxLength={MAX_TEXT} value={v.reason} required autoFocus={!choosing} onChange={(ev) => setV({ ...v, reason: ev.target.value })} />
          </label>
        )}
        <div className="page-head">
          <div className="spacer" />
          <button className="btn" type="button" onClick={props.onClose}>
            {action === 'cancel' ? d.dialog.keep : d.dialog.close}
          </button>
          <button className={action === 'cancel' ? 'btn btn-danger' : 'btn btn-main'} type="submit" disabled={busy || missing}>
            {words.ok}
          </button>
        </div>
      </form>
    </Overlay>
  )
}
