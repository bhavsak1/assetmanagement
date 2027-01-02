import { Fragment, useEffect, useRef, useState } from 'react'
import { Icon } from './icons'
import { Link, useSearchParams } from 'react-router'
import { coverageValues, CoverageTag, TreeSelect, type Cursor } from './Assets'
import { AttachmentsTab } from './Attachments'
import { daysBetween, showDate, tenantToday, useTenant } from './Coverage'
import { showMoney, showNumber } from './format'
import { t } from './i18n'
import { obligationTypes, ruleText, stateTone } from './Obligations'
import { CompletionForm, WorkName } from './Service'
import { supabase } from './supabase'
import { ticketNo, TicketStatus } from './Tickets'
import { placeName, placeTitle } from './tree'
import type { Database, Tables } from './types/database'

// Story 5.3: the Maintenance screen (data-model-goal5.md §13). Lists come from list_obligations and
// list_completions; tab and tile counts from maintenance_counts. The filter panel is the 4.4 Assets one.
type Can = (domain: string, operation: string) => boolean
type Fn = Database['public']['Functions']
type Open = Fn['list_obligations']['Returns'][number]
type Done = Fn['list_completions']['Returns'][number]
type Counts = Fn['maintenance_counts']['Returns'][number]
type Line = Fn['asset_coverage']['Returns'][number]
type OpenTicket = Pick<Tables<'ticket'>, 'id' | 'ticket_no' | 'status' | 'obligation_id'>
type Option = { id: string; parent_id: string | null; name: string }
export type Bucket = 'overdue' | 'due_soon' | 'scheduled' | 'completed'
export type Filters = { q: string; category_id: string; location_id: string; type: string; vendor_id: string; coverage: string }

const m = t.maintenance
const PAGE = 50
const buckets = ['overdue', 'due_soon', 'scheduled', 'completed'] as const
const emptyFilters: Filters = { q: '', category_id: '', location_id: '', type: '', vendor_id: '', coverage: '' }
const OPEN_KEY = 'assetly.maintenance.filtersOpen'
const readOpen = () => {
  try {
    return localStorage.getItem(OPEN_KEY) === '1'
  } catch {
    return false
  }
}
const isPhone = () => window.matchMedia?.('(max-width: 767px)').matches ?? false

// Filters to the RPC arguments shared by the lists and the counts. Empty filters are left out.
export function filterArgs(f: Filters): Fn['maintenance_counts']['Args'] {
  return {
    ...(f.q.trim() && { p_term: f.q.trim() }),
    ...(f.category_id && { p_category_id: f.category_id }),
    ...(f.location_id && { p_location_id: f.location_id }),
    ...(f.type && { p_type: f.type }),
    ...(f.vendor_id && { p_vendor_id: f.vendor_id }),
    ...(f.coverage && { p_coverage: f.coverage }),
  }
}

// One more row than a page, so the page knows whether Next exists.
export const pageArgs = (f: Filters, after?: Cursor) => ({ ...filterArgs(f), ...(after && { p_after_value: after.value, p_after_id: after.id }), p_limit: PAGE + 1 })

// Keyset cursor after the last row shown: next due on the open tabs, done date on Completed (§13.2).
export function nextCursor(rows: { id: string; next_due_date?: string; done_on?: string }[]): Cursor | undefined {
  const last = rows[PAGE - 1]
  if (rows.length <= PAGE || !last) return undefined
  return { value: last.next_due_date ?? last.done_on ?? '', id: last.id }
}

// "12 d overdue", "Due today", "In 5 d", counted from the tenant's today.
export function dueText(next: string, today: string): string {
  const d = daysBetween(today, next)
  return d < 0 ? m.overdue.replace('{n}', String(-d)) : d === 0 ? m.dueToday : m.dueIn.replace('{n}', String(d))
}

// Whole years and months since the in-service date, else the purchase date.
export function ageText(from: string | null | undefined, today: string): string {
  if (!from) return '—'
  const months = Math.max(0, (Number(today.slice(0, 4)) - Number(from.slice(0, 4))) * 12 + Number(today.slice(5, 7)) - Number(from.slice(5, 7)) - (today.slice(8) < from.slice(8) ? 1 : 0))
  const y = Math.floor(months / 12)
  return (y ? m.age.years.replace('{y}', String(y)) : m.age.months).replace('{m}', String(months % 12))
}

// "Plant 1 · Pune": the location and its parent, from the loaded tree.
// 11.2: on a phone the button shrinks to a check icon so it stays in view; the name keeps the asset for screen readers.
export function CompleteButton({ asset, main, onClick }: { asset: string | null; main?: boolean; onClick: () => void }) {
  const label = t.obligations.recordCompletionFor.replace('{asset}', asset ?? '')
  return (
    <button className={main ? 'btn btn-main complete' : 'btn complete'} type="button" aria-label={label} title={label} onClick={onClick}>
      <Icon name="check" />
      <span className="btn-text">{t.obligations.recordCompletion}</span>
    </button>
  )
}

export function MaintenancePage({ tenantId, can }: { tenantId: string; can: Can }) {
  const tenant = useTenant()
  const tabs = buckets.filter((b) => (b === 'completed' ? can('service_record', 'view') : can('obligation', 'view')))
  // ?tab= from a Dashboard link (5.4); a tab the user cannot see is ignored below.
  const [params] = useSearchParams()
  const [picked, setPicked] = useState(() => (params.get('tab') ?? undefined) as Bucket | undefined)
  const tab = picked && tabs.includes(picked) ? picked : tabs[0]
  // ?location_id= from a Locations tile (5.5), checked by its shape as on Assets.
  const [filters, setFilters] = useState<Filters>(() => {
    const id = params.get('location_id') ?? ''
    return { ...emptyFilters, location_id: /^[0-9a-f-]{36}$/i.test(id) ? id : '' }
  })
  const [typed, setTyped] = useState('')
  const [open, setOpen] = useState(() => readOpen() && !isPhone())
  const toggleRef = useRef<HTMLButtonElement>(null)
  const [pages, setPages] = useState<Cursor[]>([])
  const [after, setAfter] = useState<Cursor>()
  const [reload, setReload] = useState(0)
  const [loaded, setLoaded] = useState<{ key: string; rows: (Open | Done)[]; lines: Line[]; tickets?: OpenTicket[]; error: boolean }>()
  const [counts, setCounts] = useState<{ key: string; c?: Counts; out?: number }>()
  const [categories, setCategories] = useState<Option[]>([])
  const [locations, setLocations] = useState<Option[]>([])
  const [vendors, setVendors] = useState<{ id: string; name: string }[]>([])
  const [completing, setCompleting] = useState<Open>()
  const [files, setFiles] = useState<string>()
  const canCoverage = can('coverage_contract', 'view')
  const canTickets = can('ticket', 'view')
  const canOpen = canTickets && can('ticket', 'create')
  const [opening, setOpening] = useState<string>() // the service whose ticket is being opened
  const [said, setSaid] = useState<{ text: string; bad?: boolean }>()
  const ticketCells = useRef<HTMLDivElement>(null)
  const focusTicket = useRef<string>(undefined)

  useEffect(() => {
    let live = true
    void Promise.all([
      supabase.from('asset_category').select('id, parent_id, name').is('deleted_at', null),
      supabase.from('location').select('id, parent_id, name').is('deleted_at', null),
      supabase.from('vendor_view').select('id, name').order('name'),
    ]).then(([c, l, vn]) => {
      if (!live) return
      setCategories(c.data ?? [])
      setLocations(l.data ?? [])
      setVendors((vn.data ?? []).map((x) => ({ id: x.id ?? '', name: x.name ?? '' })))
    })
    return () => {
      live = false
    }
  }, [])

  useEffect(() => {
    if (typed === filters.q) return
    const id = setTimeout(() => apply({ ...filters, q: typed }), 300)
    return () => clearTimeout(id)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [typed, filters.q])

  const args = pageArgs(filters, after)
  const key = JSON.stringify([tab, args, reload])
  useEffect(() => {
    if (!tab) return
    let live = true
    const q = tab === 'completed' ? supabase.rpc('list_completions', args) : supabase.rpc('list_obligations', { ...args, p_bucket: tab })
    void q.then(async ({ data, error }) => {
      const rows: (Open | Done)[] = data ?? []
      // Coverage column: one asset_coverage() call with the page's asset ids (data-model-goal4 §21).
      const ids = [...new Set(rows.slice(0, PAGE).map((r) => r.asset_id))]
      // 12.8: the open ticket of each service on the page, the same way. RLS gives only the tickets this person may see.
      const services = tab === 'completed' ? [] : rows.slice(0, PAGE).map((r) => r.id)
      const [lines, tickets] = await Promise.all([
        canCoverage && ids.length ? supabase.rpc('asset_coverage', { p_asset_ids: ids }).then((x) => x.data ?? []) : [],
        canTickets && services.length
          ? supabase
              .from('ticket')
              .select('id, ticket_no, status, obligation_id')
              .in('obligation_id', services)
              .in('status', ['new', 'assigned', 'in_progress', 'on_hold'])
              .is('deleted_at', null)
              .then((x) => x.data ?? undefined)
          : [],
      ])
      if (live) setLoaded({ key, rows, lines, tickets, error: !!error })
    })
    return () => {
      live = false
    }
    // key holds every argument.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, canCoverage, canTickets])

  // The button is gone once the ticket is open, so the focus goes to the ticket that took its place.
  useEffect(() => {
    if (!focusTicket.current) return
    ticketCells.current?.querySelector<HTMLAnchorElement>(`[data-ticket="${focusTicket.current}"]`)?.focus()
    focusTicket.current = undefined
  }, [loaded])

  const countKey = JSON.stringify([filterArgs(filters), reload, canCoverage])
  useEffect(() => {
    let live = true
    const f = filterArgs(filters)
    void Promise.all([
      supabase.rpc('maintenance_counts', f),
      // The Out of coverage tile counts assets: the 4.4 count with the same asset filters (M5 a).
      canCoverage ? supabase.rpc('count_assets', { p_term: f.p_term, p_category_id: f.p_category_id, p_location_id: f.p_location_id, p_vendor_id: f.p_vendor_id, p_coverage: 'out' }) : undefined,
    ]).then(([c, out]) => live && setCounts({ key: countKey, c: c.data?.[0], out: out?.data ?? undefined }))
    return () => {
      live = false
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [countKey])

  async function openTicket(row: Open) {
    setOpening(row.id)
    setSaid(undefined)
    const { data, error } = await supabase.rpc('open_planned_ticket', { p_obligation_id: row.id, p_expected_due: row.next_due_date })
    setOpening(undefined)
    const made = data?.[0]
    if (error || !made) {
      const code = error?.code ?? ''
      const text =
        code === '23505' ? m.ticket.closed.replace('{no}', ticketNo(Number(error?.details)))
        : code === '42501' ? m.ticket.noPermission
        : code === '22023' || code === 'P0002' ? m.ticket.changed
        : m.ticket.failed
      setSaid({ text, bad: true })
      if (code === '22023' || code === 'P0002') setReload((n) => n + 1)
      return
    }
    setSaid({ text: (made.already_open ? m.ticket.already : m.ticket.opened).replace('{no}', ticketNo(made.ticket_no)).replace('{service}', row.name) })
    focusTicket.current = made.ticket_id
    setLoaded((l) => l && { ...l, tickets: [...(l.tickets ?? []), { id: made.ticket_id, ticket_no: made.ticket_no, status: made.status, obligation_id: row.id }] })
  }

  function apply(f: Filters) {
    setFilters(f)
    setPages([])
    setAfter(undefined)
  }
  const pick = (k: keyof Filters, v: string) => apply({ ...filters, q: typed, [k]: v })
  function pickTab(b: Bucket) {
    setPicked(b)
    setPages([])
    setAfter(undefined)
    setFiles(undefined)
    setSaid(undefined)
  }
  function setPanel(o: boolean) {
    setOpen(o)
    try {
      localStorage.setItem(OPEN_KEY, o ? '1' : '0')
    } catch {
      // Storage blocked: the panel still works, it is just not remembered.
    }
    if (!o) toggleRef.current?.focus()
  }

  if (!tab) return <h1>{t.pages.maintenance}</h1>
  const rows = loaded?.key === key ? loaded.rows : undefined
  const lines = loaded?.key === key ? loaded.lines : []
  const tickets = loaded?.key === key ? loaded.tickets : undefined
  const shown = rows?.slice(0, PAGE) ?? []
  const next = rows && nextCursor(rows)
  const c = counts?.key === countKey ? counts : undefined
  const num = (n?: number) => (n === undefined ? '…' : n > 10000 ? t.assets.manyCount : showNumber(n, tenant))
  const today = tenant ? tenantToday(tenant.time_zone) : ''
  const nameOf = (list: Option[], id: string | null) => list.find((r) => r.id === id)
  const types = t.obligations.types as Record<string, string>
  const chips = (
    [
      ['location_id', t.assets.location, nameOf(locations, filters.location_id)?.name],
      ['category_id', t.assets.category, nameOf(categories, filters.category_id)?.name],
      ['type', m.type, types[filters.type]],
      ['vendor_id', t.assets.vendor, vendors.find((x) => x.id === filters.vendor_id)?.name],
      ['coverage', t.assets.coverage.label, (t.assets.coverage.values as Record<string, string>)[filters.coverage]],
    ] as const
  ).flatMap(([k, label, value]) => (filters[k] ? [{ key: k, text: `${label}: ${value ?? filters[k]}` }] : []))
  const clearAll = () => apply({ ...emptyFilters, q: typed })
  const sheet = open && isPhone()
  const seeValue = can('asset_financials', 'view')
  const seeCost = can('service_values', 'view')
  const canComplete = can('obligation', 'complete')
  const p = t.assets.panel
  const first = pages.length * PAGE + 1
  const assetCell = (r: Open | Done) => (
    <td>
      <Link className="row-link" to={`/assets/${r.asset_id}`}>
        {r.asset_name}
      </Link>{' '}
      <span className="muted">{r.tag}</span>
    </td>
  )
  const assetCells = (r: Open | Done) => (
    <>
      <td title={placeTitle(locations, r.location_id)}>{placeName(locations, r.location_id)}</td>
      {canCoverage && <td>{today && <CoverageTag lines={lines.filter((l) => l.asset_id === r.asset_id)} today={today} />}</td>}
      <td>{today && ageText(r.in_service_date ?? r.purchase_date, today)}</td>
      {seeValue && <td>{showMoney(r.purchase_value, r.purchase_currency, tenant)}</td>}
    </>
  )

  const ticketCell = (r: Open) => {
    const tk = tickets?.find((x) => x.obligation_id === r.id)
    if (tk)
      return (
        <Link className="row-link" to={`/tickets/${tk.id}`} data-ticket={tk.id}>
          {ticketNo(tk.ticket_no)} <TicketStatus status={tk.status} />
        </Link>
      )
    // tickets is undefined when they could not be read: then nobody knows that there is none.
    if (!canOpen || !tickets) return '—'
    return (
      <button className="btn" type="button" aria-label={m.ticket.openFor.replace('{asset}', r.asset_name ?? '').replace('{service}', r.name)} disabled={opening === r.id} onClick={() => void openTicket(r)}>
        {m.ticket.open}
      </button>
    )
  }

  return (
    <>
      <title>{`${t.pages.maintenance} · ${t.app.name}`}</title>
      <div className="page-head">
        <div>
          <h1>{t.pages.maintenance}</h1>
          <span className="muted">{m.subtitle}</span>
        </div>
      </div>
      {can('obligation', 'view') && (
        <div className="kpis">
          <div className="card kpi">
            <span>{m.tiles.overdue}</span>
            <b className="error">{num(c?.c?.overdue)}</b>
          </div>
          <div className="card kpi">
            <span>{m.tiles.next7}</span>
            <b>{num(c?.c?.next_7)}</b>
          </div>
          <div className="card kpi">
            <span>{m.tiles.next30}</span>
            <b>{num(c?.c?.next_30)}</b>
          </div>
          {canCoverage && (
            <div className="card kpi">
              <span>{m.tiles.out}</span>
              <b>{num(c?.out)}</b>
            </div>
          )}
        </div>
      )}
      <div className="tabs" role="tablist">
        {tabs.map((b) => (
          <button key={b} type="button" role="tab" aria-selected={tab === b} className={tab === b ? 'on' : ''} onClick={() => pickTab(b)}>
            {m.tabs[b]} · {num(c?.c?.[b])}
          </button>
        ))}
      </div>
      <div className="page-head filters">
        <input className="search" type="search" placeholder={m.filter} aria-label={m.filter} value={typed} onChange={(e) => setTyped(e.target.value)} />
        <button ref={toggleRef} className="btn" type="button" aria-expanded={open} aria-controls="maintenance-filters" onClick={() => setPanel(!open)}>
          {p.filters}
          {chips.length > 0 && ` · ${chips.length}`} <span aria-hidden="true">{open ? '▴' : '▾'}</span>
        </button>
      </div>
      {!open && chips.length > 0 && (
        <div className="chips filter-chips">
          {chips.map((ch) => (
            <span key={ch.key} className="chip">
              {ch.text}
              <button type="button" aria-label={p.remove.replace('{filter}', ch.text)} onClick={() => pick(ch.key, '')}>
                ×
              </button>
            </span>
          ))}
          <button className="btn-link" type="button" onClick={clearAll}>
            {p.clearAll}
          </button>
        </div>
      )}
      {sheet && <div className="sheet-backdrop" onClick={() => setPanel(false)} />}
      {open && (
        <div
          id="maintenance-filters"
          className={`filter-panel${sheet ? ' sheet' : ''}`}
          role={sheet ? 'dialog' : 'group'}
          aria-modal={sheet || undefined}
          aria-label={p.filters}
          onKeyDown={(e) => e.key === 'Escape' && setPanel(false)}
        >
          <TreeSelect label={t.assets.location} all={t.assets.allLocations} rows={locations} value={filters.location_id} onChange={(v) => pick('location_id', v)} />
          <TreeSelect label={t.assets.category} all={t.assets.allCategories} rows={categories} value={filters.category_id} onChange={(v) => pick('category_id', v)} />
          <select className="filter" aria-label={m.type} value={filters.type} onChange={(e) => pick('type', e.target.value)}>
            <option value="">{m.allTypes}</option>
            {obligationTypes.map((x) => (
              <option key={x} value={x}>
                {types[x]}
              </option>
            ))}
          </select>
          {canCoverage && (
            <select className="filter" aria-label={t.assets.coverage.label} value={filters.coverage} onChange={(e) => pick('coverage', e.target.value)}>
              <option value="">{t.assets.coverage.all}</option>
              {coverageValues.map((v) => (
                <option key={v} value={v}>
                  {t.assets.coverage.values[v]}
                </option>
              ))}
            </select>
          )}
          {vendors.length > 0 && (
            <select className="filter" aria-label={t.assets.vendor} value={filters.vendor_id} onChange={(e) => pick('vendor_id', e.target.value)}>
              <option value="">{t.assets.allVendors}</option>
              {vendors.map((x) => (
                <option key={x.id} value={x.id}>
                  {x.name}
                </option>
              ))}
            </select>
          )}
          <div className="panel-actions">
            <button className="btn" type="button" onClick={clearAll} disabled={chips.length === 0}>
              {p.clearAll}
            </button>
            {sheet && (
              <button className="btn btn-main" type="button" onClick={() => setPanel(false)}>
                {p.apply}
              </button>
            )}
          </div>
        </div>
      )}
      {loaded?.key === key && loaded.error && (
        <p className="login-error" role="alert">
          {m.errors.load}
        </p>
      )}
      {completing && (
        <CompletionForm
          obligation={{ id: completing.id, tenant_id: tenantId, name: completing.name, obligation_type: completing.obligation_type, next_due_date: completing.next_due_date }}
          can={can}
          onCancel={() => setCompleting(undefined)}
          onDone={() => {
            setCompleting(undefined)
            setReload((n) => n + 1)
          }}
        />
      )}
      {said && (
        <p className={said.bad ? 'login-error' : 'save-ok'} role={said.bad ? 'alert' : 'status'}>
          {said.text}
        </p>
      )}
      <div className="card table-wrap list obligations" ref={ticketCells}>
        {rows === undefined ? (
          <p className="muted" role="status">
            {m.loading}
          </p>
        ) : shown.length === 0 ? (
          <p className="muted">{JSON.stringify(filters) === JSON.stringify(emptyFilters) ? m.none : m.noMatch}</p>
        ) : tab === 'completed' ? (
          <table>
            <thead>
              <tr>
                <th>{m.col.asset}</th>
                <th>{m.col.obligation}</th>
                <th>{m.col.done}</th>
                <th>{m.col.outcome}</th>
                <th>{m.col.doneBy}</th>
                {seeCost && <th>{m.col.cost}</th>}
                <th>{m.col.location}</th>
                {canCoverage && <th>{m.col.coverage}</th>}
                <th>{m.col.age}</th>
                {seeValue && <th>{m.col.value}</th>}
                <th>{m.col.files}</th>
              </tr>
            </thead>
            <tbody>
              {(shown as Done[]).map((r) => (
                <Fragment key={r.id}>
                  <tr>
                    {assetCell(r)}
                    <td>
                      <WorkName row={r} />
                    </td>
                    <td>{showDate(r.done_on, tenant)}</td>
                    <td>{r.outcome ? t.service.outcomes[r.outcome as 'pass' | 'fail'] : '—'}</td>
                    <td>{r.vendor_name ?? r.done_by_name ?? '—'}</td>
                    {seeCost && <td>{showMoney(r.cost_amount, r.cost_currency, tenant)}</td>}
                    {assetCells(r)}
                    <td>
                      <button className="btn" type="button" aria-expanded={files === r.id} onClick={() => setFiles(files === r.id ? undefined : r.id)}>
                        {t.service.files} · {r.attachments}
                      </button>
                    </td>
                  </tr>
                  {files === r.id && tenant && (
                    <tr>
                      <td colSpan={11}>
                        <AttachmentsTab tenantId={tenantId} entity="service_record" entityId={r.id} can={can} tenant={tenant} />
                      </td>
                    </tr>
                  )}
                </Fragment>
              ))}
            </tbody>
          </table>
        ) : (
          <table>
            <thead>
              <tr>
                <th>{m.col.asset}</th>
                <th>{m.col.obligation}</th>
                <th>{m.col.due}</th>
                <th>{m.col.status}</th>
                {canTickets && <th>{m.col.ticket}</th>}
                <th>{m.col.location}</th>
                {canCoverage && <th>{m.col.coverage}</th>}
                <th>{m.col.age}</th>
                {seeValue && <th>{m.col.value}</th>}
                {canComplete && <th className="actions" aria-label={m.col.actions} />}
              </tr>
            </thead>
            <tbody>
              {(shown as Open[]).map((r) => (
                <tr key={r.id}>
                  {assetCell(r)}
                  <td>
                    {r.name} <span className="muted rule-line">{ruleText(r)}</span>
                  </td>
                  <td>{showDate(r.next_due_date, tenant)}</td>
                  <td>{today && <span className={`tag status ${stateTone(r.due_state)}`}>{dueText(r.next_due_date, today)}</span>}</td>
                  {canTickets && <td>{ticketCell(r)}</td>}
                  {assetCells(r)}
                  {canComplete && (
                    <td className="actions">
                      <CompleteButton asset={r.asset_name} main onClick={() => setCompleting(r)} />
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>
      <div className="page-head muted">
        {shown.length > 0 && <span>{m.showing.replace('{from}', showNumber(first, tenant)).replace('{to}', showNumber(first + shown.length - 1, tenant))}</span>}
        <div className="spacer" />
        <button
          className="btn"
          type="button"
          disabled={pages.length === 0}
          onClick={() => {
            setAfter(pages.length > 1 ? pages[pages.length - 2] : undefined)
            setPages((x) => x.slice(0, -1))
          }}
        >
          {t.assets.previous}
        </button>
        <button
          className="btn"
          type="button"
          disabled={!next}
          onClick={() => {
            if (!next) return
            setPages((x) => [...x, next])
            setAfter(next)
          }}
        >
          {t.assets.next}
        </button>
      </div>
    </>
  )
}
