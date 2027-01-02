import { useEffect, useRef, useState } from 'react'
import { Link, useSearchParams } from 'react-router'
import { showNumber, useFmt } from './format'
import { t } from './i18n'
import { supabase } from './supabase'
import type { Database } from './types/database'

// Story 12.4: the Tickets list (docs/assetly-screens.html, Tickets). Rows come from list_tickets and the tab numbers
// from ticket_counts, both under the reader's own rights. The filter panel is the 5.3 Maintenance one.
type Fn = Database['public']['Functions']
// Null when there is no group or assignee, when the person has left, or without the right to see assets. A target is
// null on a ticket from before 12.10.
type Blank = 'asset_name' | 'tag' | 'group_name' | 'assignee_user_id' | 'assignee_name' | 'respond_by' | 'fix_by' | 'held_at'
type Row = Omit<Fn['list_tickets']['Returns'][number], Blank> &
  Record<Blank, string | null>
export type Cursor = { priority: string; no: number }
export type Filters = { q: string; type: string; priority: string; status: string; group_id: string }

const k = t.tickets
const PAGE = 50
export const views = ['mine', 'my_groups', 'unassigned', 'all'] as const
const emptyFilters: Filters = { q: '', type: '', priority: '', status: '', group_id: '' }
const isPhone = () => window.matchMedia?.('(max-width: 767px)').matches ?? false

export const ticketNo = (no: number) => k.number.replace('{n}', String(no))

// Empty filters are left out. Without a status the database returns open tickets only.
export function filterArgs(f: Filters): Fn['ticket_counts']['Args'] {
  return {
    ...(f.q.trim() && { p_term: f.q.trim() }),
    ...(f.type && { p_type: f.type }),
    ...(f.priority && { p_priority: f.priority }),
    ...(f.status && { p_status: f.status }),
    ...(f.group_id && { p_group_id: f.group_id }),
  }
}

// The cursor after the last row shown; list_tickets is asked for one row more than a page.
export function nextCursor(rows: Pick<Row, 'priority' | 'ticket_no'>[]): Cursor | undefined {
  const last = rows[PAGE - 1]
  return rows.length > PAGE && last ? { priority: last.priority, no: last.ticket_no } : undefined
}

const tones: Record<string, string> = { new: 'new', assigned: 'brand', in_progress: 'brand', on_hold: 'warn', done: 'ok' }
export function TicketStatus({ status }: { status: string }) {
  return <span className={`tag status ${tones[status] ?? ''}`}>{k.statuses[status as keyof typeof k.statuses] ?? status}</span>
}

export function Priority({ value }: { value: string }) {
  const text = k.priorities[value as keyof typeof k.priorities] ?? value
  return value === 'high' ? <b>{text}</b> : text
}

// How long, in the largest unit that fits; exact adds the minutes to a few hours.
export function timeSpan(ms: number, exact = false): string {
  const min = Math.floor(Math.abs(ms) / 60_000)
  const say = (text: string, n: number) => text.replace('{n}', String(n))
  if (min < 60) return say(k.due.minutes, min)
  const h = Math.floor(min / 60)
  if (h >= 48) return say(k.due.days, Math.floor(h / 24))
  return say(k.due.hours, h) + (exact && h < 10 && min % 60 ? ` ${say(k.due.minutes, min % 60)}` : '')
}

// 12.10: the target that counts now. Respond while the ticket is new, then fix; a missed fix always comes first.
// On hold the fix clock stands still, so it is late only if it was late when the hold began.
export function dueText(r: { status: string; respond_by: string | null; fix_by: string | null; held_at: string | null }, now: number): { text: string; tone?: 'late' | 'muted' } {
  const open = r.status !== 'done' && r.status !== 'cancelled'
  const left = (by: string | null) => (by && open ? Date.parse(by) - (r.held_at ? Date.parse(r.held_at) : now) : undefined)
  const fix = left(r.fix_by)
  const respond = r.status === 'new' ? left(r.respond_by) : undefined
  const say = (text: string, ms: number) => text.replace('{time}', timeSpan(ms))
  if (fix !== undefined && fix < 0) return { text: say(k.due.fixLate, fix), tone: 'late' }
  if (r.held_at) return { text: k.due.paused, tone: 'muted' }
  if (respond !== undefined) return respond < 0 ? { text: say(k.due.respondLate, respond), tone: 'late' } : { text: say(k.due.respondIn, respond) }
  return fix === undefined ? { text: '—', tone: 'muted' } : { text: say(k.due.fixIn, fix) }
}

// No id: nobody yet. An id without a name: someone who has left the company.
export const personName = (id: string | null, name: string | null) => (id ? (name ?? t.settings.groups.left) : k.noOne)

export function TicketsPage() {
  const tenant = useFmt()
  // The view is in the address, so Back from a ticket returns to it.
  const [params, setParams] = useSearchParams()
  const view = views.find((v) => v === params.get('view')) ?? 'mine'
  const [filters, setFilters] = useState(emptyFilters)
  const [typed, setTyped] = useState('')
  const [open, setOpen] = useState(false)
  const toggleRef = useRef<HTMLButtonElement>(null)
  const [pages, setPages] = useState<Cursor[]>([])
  const [loaded, setLoaded] = useState<{ key: string; rows: Row[]; error: boolean; at: number }>()
  const [counts, setCounts] = useState<{ key: string; c?: Fn['ticket_counts']['Returns'][number] }>()
  const [groups, setGroups] = useState<{ id: string; name: string }[]>([])

  useEffect(() => {
    let live = true
    void supabase
      .from('assignment_group')
      .select('id, name')
      .is('deleted_at', null)
      .order('name')
      .then(({ data }) => live && setGroups(data ?? []))
    return () => {
      live = false
    }
  }, [])

  useEffect(() => {
    if (typed === filters.q) return
    const id = setTimeout(() => apply({ ...filters, q: typed }), 300)
    return () => clearTimeout(id)
  }, [typed, filters])

  const after = pages.at(-1)
  const args = { ...filterArgs(filters), p_view: view, ...(after && { p_after_priority: after.priority, p_after_no: after.no }), p_limit: PAGE + 1 }
  const key = JSON.stringify(args)
  useEffect(() => {
    let live = true
    void supabase.rpc('list_tickets', args).then(({ data, error }) => live && setLoaded({ key, rows: data ?? [], error: !!error, at: Date.now() }))
    return () => {
      live = false
    }
    // key holds every argument.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key])

  const countKey = JSON.stringify(filterArgs(filters))
  useEffect(() => {
    let live = true
    void supabase.rpc('ticket_counts', filterArgs(filters)).then(({ data }) => live && setCounts({ key: countKey, c: data?.[0] }))
    return () => {
      live = false
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [countKey])

  function apply(f: Filters) {
    setFilters(f)
    setPages([])
  }
  const pick = (name: keyof Filters, v: string) => apply({ ...filters, q: typed, [name]: v })
  function setPanel(o: boolean) {
    setOpen(o)
    if (!o) toggleRef.current?.focus()
  }

  const rows = loaded?.key === key ? loaded.rows : undefined
  const shown = rows?.slice(0, PAGE) ?? []
  const next = rows && nextCursor(rows)
  const due = (r: Row) => dueText(r, loaded?.at ?? 0)
  const count = (v: (typeof views)[number]) => {
    const n = counts?.key === countKey ? counts.c?.[v] : undefined
    return n === undefined ? '…' : n > 10000 ? t.assets.manyCount : showNumber(n, tenant)
  }
  const selects = [
    { name: 'type', label: k.type, all: k.allTypes, options: Object.entries(k.types) },
    { name: 'priority', label: k.priority, all: k.allPriorities, options: Object.entries(k.priorities) },
    { name: 'status', label: k.status, all: k.allOpen, options: Object.entries(k.statuses) },
    { name: 'group_id', label: k.group, all: k.allGroups, options: groups.map((g) => [g.id, g.name]) },
  ] as const
  const chips = selects.flatMap(({ name, label, options }) =>
    filters[name] ? [{ name, text: `${label}: ${options.find(([v]) => v === filters[name])?.[1] ?? filters[name]}` }] : [],
  )
  const clearAll = () => apply({ ...emptyFilters, q: typed })
  const sheet = open && isPhone()
  const p = t.assets.panel
  const first = pages.length * PAGE + 1

  return (
    <>
      <title>{`${t.pages.tickets} · ${t.app.name}`}</title>
      <div className="page-head">
        <div>
          <h1>{t.pages.tickets}</h1>
          <span className="muted">{k.subtitle}</span>
        </div>
      </div>
      <div className="tabs" role="tablist" aria-label={k.viewsLabel}>
        {views.map((v) => (
          <button
            key={v}
            type="button"
            role="tab"
            aria-selected={view === v}
            className={view === v ? 'on' : ''}
            onClick={() => {
              setPages([])
              setParams({ view: v }, { replace: true })
            }}
          >
            {k.views[v]} · {count(v)}
          </button>
        ))}
      </div>
      <div className="page-head filters">
        <input className="search" type="search" placeholder={k.filter} aria-label={k.filter} value={typed} onChange={(e) => setTyped(e.target.value)} />
        <button ref={toggleRef} className="btn" type="button" aria-expanded={open} aria-controls="ticket-filters" onClick={() => setPanel(!open)}>
          {p.filters}
          {chips.length > 0 && ` · ${chips.length}`} <span aria-hidden="true">{open ? '▴' : '▾'}</span>
        </button>
      </div>
      {!open && chips.length > 0 && (
        <div className="chips filter-chips">
          {chips.map((ch) => (
            <span key={ch.name} className="chip">
              {ch.text}
              <button type="button" aria-label={p.remove.replace('{filter}', ch.text)} onClick={() => pick(ch.name, '')}>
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
          id="ticket-filters"
          className={`filter-panel${sheet ? ' sheet' : ''}`}
          role={sheet ? 'dialog' : 'group'}
          aria-modal={sheet || undefined}
          aria-label={p.filters}
          onKeyDown={(e) => e.key === 'Escape' && setPanel(false)}
        >
          {selects.map(({ name, label, all, options }) => (
            <select key={name} className="filter" name={name} aria-label={label} value={filters[name]} onChange={(e) => pick(name, e.target.value)}>
              <option value="">{all}</option>
              {options.map(([v, text]) => (
                <option key={v} value={v}>
                  {text}
                </option>
              ))}
            </select>
          ))}
          <div className="panel-actions">
            <button className="btn" type="button" onClick={clearAll} disabled={chips.length === 0}>
              {p.clearAll}
            </button>
            {sheet && (
              <button className="btn btn-main" type="button" onClick={() => setPanel(false)}>
                {k.show}
              </button>
            )}
          </div>
        </div>
      )}
      {loaded?.key === key && loaded.error ? (
        <p className="login-error" role="alert">
          {k.errors.load}
        </p>
      ) : (
        <div className="card table-wrap list cards">
          {rows === undefined ? (
            <p className="muted" role="status">
              {k.loading}
            </p>
          ) : shown.length === 0 ? (
            <p className="muted">{countKey === '{}' ? k.none : k.noMatch}</p>
          ) : (
            <table>
              <thead>
                <tr>
                  {Object.values(k.col).map((c) => (
                    <th key={c}>{c}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {shown.map((r) => (
                  <tr key={r.id}>
                    <td className="c-title">
                      <Link className="row-link" to={`/tickets/${r.id}`}>
                        {r.title}
                      </Link>
                      <span className="muted sub">
                        {ticketNo(r.ticket_no)} · {k.types[r.ticket_type as keyof typeof k.types] ?? r.ticket_type}
                      </span>
                    </td>
                    <td className="c-asset">
                      {r.asset_name ?? '—'} <span className="muted sub">{r.tag}</span>
                    </td>
                    <td className="c-prio">
                      <Priority value={r.priority} />
                    </td>
                    <td className="c-status">
                      <TicketStatus status={r.status} />
                    </td>
                    <td className={r.group_name ? 'c-group' : 'c-group muted'}>{r.group_name ?? k.noGroup}</td>
                    <td className={r.assignee_user_id ? 'c-who' : 'c-who muted'}>{personName(r.assignee_user_id, r.assignee_name)}</td>
                    <td className="c-due nowrap">
                      <span className={due(r).tone}>{due(r).text}</span>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>
      )}
      <div className="page-head muted">
        {shown.length > 0 && (
          <span>{t.maintenance.showing.replace('{from}', showNumber(first, tenant)).replace('{to}', showNumber(first + shown.length - 1, tenant))}</span>
        )}
        <div className="spacer" />
        <button className="btn" type="button" disabled={pages.length === 0} onClick={() => setPages((x) => x.slice(0, -1))}>
          {t.assets.previous}
        </button>
        <button className="btn" type="button" disabled={!next} onClick={() => next && setPages((x) => [...x, next])}>
          {t.assets.next}
        </button>
      </div>
    </>
  )
}
