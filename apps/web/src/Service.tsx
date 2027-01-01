import { Fragment, useEffect, useState, type FormEvent } from 'react'
import { Link } from 'react-router'
import { AttachmentsTab, checkFile, TYPES, uploadAttachment } from './Attachments'
import { addDays, showDate, tenantToday, useTenant } from './Coverage'
import { showMoney } from './format'
import { useDialog } from './Dialog'
import { t } from './i18n'
import { supabase } from './supabase'
import { ticketNo } from './Tickets'
import type { Database, Tables } from './types/database'

// Story 5.2: Record completion and the Service history tab (data-model-goal5.md §12.7).
// Story 12.6: the same form finishes a ticket (data-model-goal12.md §5).
type Can = (domain: string, operation: string) => boolean
type DbError = { code?: string; message?: string }
// next_due_date: the due date on the screen, so a service somebody else completed meanwhile is not completed twice.
// Null where nothing is completed through the obligation: a correction, or a ticket.
type Obligation = Pick<Tables<'obligation'>, 'id' | 'tenant_id' | 'name' | 'obligation_type'> & { next_due_date: string | null }
export type HistoryRow = Database['public']['Functions']['service_history']['Returns'][number]
type Vendor = { id: string; name: string }

const s = t.service
export const outcomes = ['pass', 'fail'] as const

// What a 22023 of the three actions means, by a part of its message.
const refusals: [string, string][] = [
  ['paused', s.errors.paused],
  ['already completed', s.errors.already],
  ['while the ticket is', s.errors.ticketChanged],
  ['a later completion', s.errors.early],
  ['later completion of this service first', s.errors.undoLater],
  ['disposed', s.errors.disposed],
]
// What the form shows is no longer true: saving again cannot work, so only Close is left and the page behind reloads.
const isStale = (e: DbError) => e.code === 'P0002' || [s.errors.already, s.errors.ticketChanged].includes(serviceError(e)) || !!e.message?.includes('on this ticket')

export function serviceError(e: DbError): string {
  if (e.code === '42501') return s.errors.noPermission
  if (e.code === '22023') return refusals.find(([part]) => e.message?.includes(part))?.[1] ?? s.errors.date
  if (e.code === 'P0002') return s.errors.gone
  if (e.code === '23514') return e.message?.includes('vendor') ? s.errors.vendor : s.errors.invalid
  return s.errors.generic
}

// S3: not after today, at most 366 days back. The database checks the same.
export const dateOk = (d: string, today: string) => !!d && d <= today && d >= addDays(today, -366)

const loadVendors = async (): Promise<Vendor[]> =>
  ((await supabase.from('vendor_view').select('id, name').eq('is_active', true).order('name')).data ?? []).map((x) => ({ id: x.id ?? '', name: x.name ?? '' }))

// One form for a new completion, for a correction (S4: the date and the obligation stay; undo to change them) and, with
// ticket, for finishing one. Then obligation carries the ticket's service, or type "service" for a repair.
export function CompletionForm({
  obligation,
  row,
  ticket,
  can,
  onDone,
  onCancel,
}: {
  obligation: Obligation
  row?: HistoryRow
  ticket?: { id: string; ticket_no: number }
  can: Can
  onDone: () => void
  onCancel: () => void
}) {
  const tenant = useTenant()
  const [vendors, setVendors] = useState<Vendor[]>([])
  const [error, setError] = useState<string>()
  const [busy, setBusy] = useState(false)
  // Only Close is left: the completion saved but a file did not (saving again would record it twice), or it was too late to save.
  const [closed, setClosed] = useState(false)
  const canCost = can('service_values', 'update') && can('service_values', 'view')
  const canAttach = !row && can('service_record', 'create')
  useEffect(() => {
    let live = true
    if (can('vendor_core', 'view')) void loadVendors().then((v) => live && setVendors(v))
    return () => {
      live = false
    }
  }, [can])
  if (!tenant) return null
  const today = tenantToday(tenant.time_zone)
  const type = obligation.obligation_type

  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    const f = new FormData(e.currentTarget)
    const text = (k: string) => (f.get(k) == null ? null : String(f.get(k)).trim() || null)
    // Only fields the form shows are sent, so a correction never clears a value the user could not see.
    const shown = (...keys: string[]) => Object.fromEntries(keys.filter((k) => f.has(k)).map((k) => [k, text(k)]))
    const done = text('done_on') ?? ''
    if (!row && !dateOk(done, today)) return setError(s.errors.date)
    const cost = text('cost')
    if (cost !== null && !(Number(cost) >= 0)) return setError(s.errors.cost)
    const v: { notes?: string | null; outcome?: string | null; vendor_id?: string | null; certificate_expiry?: string | null; cost_amount?: number | null; cost_currency?: string | null } = {
      ...shown('notes', 'outcome', 'vendor_id', 'certificate_expiry'),
      ...(canCost && { cost_amount: cost === null ? null : Number(cost), cost_currency: cost === null ? null : text('cost_currency') }),
    }
    const values = {
      p_done_on: done,
      p_notes: v.notes ?? undefined,
      p_outcome: v.outcome ?? undefined,
      p_vendor_id: v.vendor_id ?? undefined,
      p_certificate_expiry: v.certificate_expiry ?? undefined,
      p_cost: v.cost_amount ?? undefined,
      p_currency: v.cost_currency ?? undefined,
    }
    const files = [...((e.currentTarget.elements.namedItem('files') as HTMLInputElement | null)?.files ?? [])]
    const bad = files.map(checkFile).find(Boolean)
    if (bad) return setError(bad)
    setError(undefined)
    setBusy(true)
    const { data, error } = row
      ? // A correction keeps who did it unless a contractor is named or removed.
        await supabase.from('service_record').update(v).eq('id', row.id ?? '')
      : ticket
        ? await supabase.rpc('finish_ticket', { p_ticket_id: ticket.id, ...values })
        : await supabase.rpc('complete_obligation', { p_obligation_id: obligation.id, ...values, p_expected_due: obligation.next_due_date ?? undefined })
    if (error) {
      setBusy(false)
      if (isStale(error)) setClosed(true)
      return setError(serviceError(error))
    }
    // 5.2b: a file's path needs the new record's id, so the files upload straight after the save.
    for (const file of files) {
      if (!(await uploadAttachment(obligation.tenant_id, 'service_record', String(data), file, () => {}))) {
        setBusy(false)
        setClosed(true)
        return setError(s.errors.fileAfterSave)
      }
    }
    onDone()
  }

  return (
    <form
      className={ticket ? 'card dialog' : 'card'}
      {...(ticket && { role: 'dialog', 'aria-modal': true, 'aria-labelledby': 'completion-title' })}
      onSubmit={(e) => void submit(e)}
      noValidate
    >
      <h2 id="completion-title">{ticket ? s.finish.title.replace('{no}', ticketNo(ticket.ticket_no)) : (row ? s.editTitle : s.title).replace('{name}', obligation.name)}</h2>
      {ticket && <p className="muted">{s.finish.hint}</p>}
      {error && (
        <p className="login-error" role="alert">
          {error}
        </p>
      )}
      <label className="field">
        {s.doneOn}
        <input name="done_on" type="date" defaultValue={row?.done_on ?? today} max={today} min={addDays(today, -366)} disabled={!!row} required autoFocus={!!ticket} />
        {row && <span className="muted hint">{s.dateLocked}</span>}
      </label>
      {type !== 'service' && (
        <label className="field">
          {s.outcome}
          <select name="outcome" defaultValue={row?.outcome ?? ''}>
            <option value="">{s.noOutcome}</option>
            {outcomes.map((x) => (
              <option key={x} value={x}>
                {s.outcomes[x]}
              </option>
            ))}
          </select>
        </label>
      )}
      {vendors.length > 0 && (
        <label className="field">
          {s.contractor}
          <select name="vendor_id" defaultValue={row?.vendor_id ?? ''}>
            <option value="">{ticket ? s.finish.ourTeam : s.doneByMe}</option>
            {vendors.map((x) => (
              <option key={x.id} value={x.id}>
                {x.name}
              </option>
            ))}
          </select>
        </label>
      )}
      {type === 'certificate' && (
        <label className="field">
          {s.certificateExpiry}
          <input name="certificate_expiry" type="date" defaultValue={row?.certificate_expiry ?? ''} />
        </label>
      )}
      {canCost && (
        <div className="rule-row">
          <label className="field">
            {s.cost}
            <input name="cost" type="number" min={0} step="0.01" inputMode="decimal" defaultValue={row?.cost_amount ?? ''} />
          </label>
          <label className="field">
            {s.currency}
            <select name="cost_currency" defaultValue={row?.cost_currency ?? tenant.currency_code}>
              {[...new Set([row?.cost_currency ?? tenant.currency_code, ...Intl.supportedValuesOf('currency')])].map((x) => (
                <option key={x} value={x}>
                  {x}
                </option>
              ))}
            </select>
          </label>
        </div>
      )}
      <label className="field">
        {ticket ? s.finish.notes : s.notes}
        <textarea name="notes" rows={3} maxLength={2000} defaultValue={row?.notes ?? ''} />
      </label>
      {canAttach && (
        <label className="field">
          {s.files}
          <input name="files" type="file" multiple accept={TYPES.join(',')} />
          <span className="muted hint">{t.assetDetail.attachments.limits}</span>
        </label>
      )}
      <div className="page-head">
        <div className="spacer" />
        {closed ? (
          <button className="btn btn-main" type="button" autoFocus onClick={onDone}>
            {s.close}
          </button>
        ) : (
          <>
            <button className="btn" type="button" onClick={onCancel}>
              {ticket ? s.close : s.cancel}
            </button>
            <button className="btn btn-main" type="submit" disabled={busy}>
              {ticket ? s.finish.ok : s.save}
            </button>
          </>
        )}
      </div>
    </form>
  )
}

// What was done: the service, or the ticket's title for work with no scheduled service.
const nameOf = (r: Pick<HistoryRow, 'obligation_name' | 'ticket_title'>) => r.obligation_name ?? r.ticket_title ?? '—'

// The same with the ticket it came from. The number is missing for someone who may not see tickets.
export function WorkName({ row }: { row: Pick<HistoryRow, 'obligation_name' | 'ticket_title' | 'ticket_id' | 'ticket_no'> }) {
  return (
    <>
      {nameOf(row)}
      {row.ticket_no && (
        <>
          {' '}
          <Link className="row-link nowrap" to={`/tickets/${row.ticket_id}`}>
            {ticketNo(row.ticket_no)}
          </Link>
        </>
      )}
    </>
  )
}

export function ServiceHistoryTab({ tenantId, assetId, can }: { tenantId: string; assetId: string; can: Can }) {
  const tenant = useTenant()
  const [rows, setRows] = useState<HistoryRow[]>()
  const { dialog, confirm } = useDialog()
  // The record whose files are open (5.2b).
  const [files, setFiles] = useState<string>()
  const [types, setTypes] = useState<Record<string, string>>({})
  const [editing, setEditing] = useState<HistoryRow>()
  const [error, setError] = useState<string>()
  const [reload, setReload] = useState(0)

  useEffect(() => {
    let live = true
    void Promise.all([
      supabase.rpc('service_history', { p_asset_id: assetId }),
      supabase.from('obligation').select('id, obligation_type').eq('asset_id', assetId),
    ]).then(([h, ob]) => {
      if (!live) return
      setRows(h.data ?? [])
      setTypes(Object.fromEntries((ob.data ?? []).map((x) => [x.id, x.obligation_type])))
      if (h.error) setError(s.errors.load)
    })
    return () => {
      live = false
    }
  }, [assetId, reload])

  if (!rows || !tenant) return <p className="muted" role="status">{s.loading}</p>
  const canUpdate = can('service_record', 'update')
  const seeCost = can('service_values', 'view')
  const done = () => {
    setEditing(undefined)
    setReload((n) => n + 1)
  }
  async function undo(r: HistoryRow) {
    const title = (r.obligation_id ? s.undoConfirm : s.undoRepair).replace('{name}', nameOf(r)).replace('{date}', showDate(r.done_on, tenant))
    const body = r.ticket_id ? s.undoTicket.replace('{no}', r.ticket_no ? ticketNo(r.ticket_no) : s.itsTicket) : undefined
    if (!(await confirm({ title, body, ok: s.undo, danger: true }))) return
    const { error } = await supabase.rpc('undo_completion', { p_service_record_id: r.id ?? '' })
    if (error) return setError(serviceError(error))
    done()
  }

  return (
    <div className="stack detail">
      {dialog}
      {error && (
        <p className="login-error" role="alert">
          {error}
        </p>
      )}
      {editing && (
        <CompletionForm
          obligation={{ id: editing.obligation_id ?? '', tenant_id: tenantId, name: nameOf(editing), obligation_type: types[editing.obligation_id ?? ''] ?? 'service', next_due_date: null }}
          row={editing}
          can={can}
          onDone={done}
          onCancel={() => setEditing(undefined)}
        />
      )}
      <div className="card table-wrap list service">
        {rows.length === 0 ? (
          <p className="muted">{s.none}</p>
        ) : (
          <table>
            <thead>
              <tr>
                <th>{s.col.date}</th>
                <th>{s.col.obligation}</th>
                <th>{s.col.outcome}</th>
                <th>{s.col.doneBy}</th>
                <th>{s.col.cost}</th>
                <th>{s.col.notes}</th>
                <th aria-label={s.col.actions} />
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <Fragment key={r.id}>
                <tr>
                  <td>{showDate(r.done_on, tenant)}</td>
                  <td>
                    <WorkName row={r} />
                    {r.certificate_expiry && <span className="muted"> {s.expires.replace('{date}', showDate(r.certificate_expiry, tenant))}</span>}
                  </td>
                  <td>{r.outcome ? <span className={`tag status ${r.outcome === 'pass' ? 'ok' : 'error'}`}>{s.outcomes[r.outcome as (typeof outcomes)[number]]}</span> : '—'}</td>
                  <td>{r.vendor_name ?? r.done_by_name ?? (r.vendor_id ? s.contractorHidden : '—')}</td>
                  <td>{!seeCost ? <span className="tag">{t.coverage.hidden}</span> : showMoney(r.cost_amount, r.cost_currency, tenant)}</td>
                  <td>{r.notes ?? ''}</td>
                  <td className="actions">
                    <button className="btn" type="button" aria-expanded={files === r.id} onClick={() => setFiles(files === r.id ? undefined : (r.id ?? undefined))}>
                      {s.files}
                    </button>
                    {canUpdate && (
                      <>
                        <button className="btn" type="button" onClick={() => setEditing(r)}>
                          {s.edit}
                        </button>
                        <button className="btn" type="button" onClick={() => void undo(r)}>
                          {s.undo}
                        </button>
                      </>
                    )}
                  </td>
                </tr>
                {files === r.id && (
                  <tr>
                    <td colSpan={7}>
                      <AttachmentsTab tenantId={tenantId} entity="service_record" entityId={r.id ?? ''} can={can} tenant={tenant} />
                    </td>
                  </tr>
                )}
                </Fragment>
              ))}
            </tbody>
          </table>
        )}
      </div>
    </div>
  )
}
