// Story 12.7: the Ticket rules tab under Settings (docs/data-model-goal12.md §4.4). The database picks the group
// when a ticket is raised; this screen only edits what it reads.
import { useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { AiMark, AiMarks, fill, hasAiAddon } from './AiDraft'
import { useDialog } from './Dialog'
import { showDate, useFmt } from './format'
import { t } from './i18n'
import { supabase } from './supabase'
import { buildTree } from './tree'
import type { Tables } from './types/database'

type Rule = Pick<Tables<'ticket_rule'>, 'id' | 'is_active' | 'ticket_type' | 'category_id' | 'location_id' | 'criticality' | 'obligation_type' | 'assignment_group_id' | 'lead_days'>
type Node = { id: string; parent_id: string | null; name: string; on: boolean }
type Group = Pick<Tables<'assignment_group'>, 'id' | 'name' | 'is_active'>
type Data = { rules: Rule[]; groupId: string | null; days: number; autoFrom: string | null; groups: Group[]; categories: Node[]; locations: Node[]; failed: boolean }

// 12.13: the answer of POST /ai/ticket-rule, a new rule to check. left_out: each part of the sentence that is not in it.
type LeftOut = {
  text: string
  field?: keyof typeof formKey
  options?: string[]
  reason: 'none' | 'close' | 'several' | 'inactive' | 'bad_value' | 'planned_only' | 'unsupported' | 'other_rule'
}
type Draft = { ai_call_id: string; values: Partial<Record<keyof typeof formKey, string>>; names: Partial<Record<keyof typeof formKey, string>>; left_out: LeftOut[]; sentence: string }

const r = t.settings.rules
const formKey = {
  ticket_type: 'type', category_id: 'category', location_id: 'location', criticality: 'criticality', obligation_type: 'service', assignment_group_id: 'group', lead_days: 'days',
} as const
const byFormKey = (x: Draft['values']) => Object.fromEntries(Object.entries(x).map(([k, v]) => [formKey[k as keyof typeof formKey], v]))
const types = ['breakdown', 'planned', 'request'] as const
const services = ['service', 'calibration', 'inspection', 'certificate'] as const
const DEFAULT_DAYS = 7 // ticket_setting.default_lead_days, when the company has no row yet

async function load(): Promise<Data> {
  const [rules, setting, groups, categories, locations] = await Promise.all([
    supabase
      .from('ticket_rule')
      .select('id, is_active, ticket_type, category_id, location_id, criticality, obligation_type, assignment_group_id, lead_days')
      .is('deleted_at', null)
      .order('sort_order'),
    supabase.from('ticket_setting').select('default_group_id, default_lead_days, auto_create_from'),
    supabase.from('assignment_group').select('id, name, is_active').is('deleted_at', null).order('name'),
    supabase.from('asset_category').select('id, parent_id, name, is_active').is('deleted_at', null),
    supabase.from('location').select('id, parent_id, name, active').is('deleted_at', null),
  ])
  return {
    rules: rules.data ?? [],
    groupId: setting.data?.[0]?.default_group_id ?? null,
    days: setting.data?.[0]?.default_lead_days ?? DEFAULT_DAYS,
    autoFrom: setting.data?.[0]?.auto_create_from ?? null,
    groups: groups.data ?? [],
    categories: (categories.data ?? []).map((c) => ({ ...c, on: c.is_active })),
    locations: (locations.data ?? []).map((l) => ({ ...l, on: l.active })),
    failed: [rules, setting, groups, categories, locations].some((x) => x.error),
  }
}

function ruleError(error: { code?: string }): { text: string; stale: boolean } {
  if (error.code === '42501') return { text: r.errors.noPermission, stale: false }
  if (error.code === '23514') return { text: r.errors.group, stale: false }
  if (error.code === 'P0002') return { text: r.errors.gone, stale: true }
  if (error.code === '22023') return { text: r.errors.order, stale: true }
  return { text: r.errors.generic, stale: false }
}

// Days and service type are about planned tickets: a rule for breakdowns or requests has none.
const planned = (type: string | null) => !type || type === 'planned'
const nameIn = (rows: { id: string; name: string }[], id: string) => rows.find((x) => x.id === id)?.name ?? r.unknown

function summary(x: Rule, d: Data): string {
  return [
    x.ticket_type ? t.tickets.types[x.ticket_type as (typeof types)[number]] : r.anyType,
    x.category_id && nameIn(d.categories, x.category_id),
    x.location_id && nameIn(d.locations, x.location_id),
    x.criticality && r.criticalityIs.replace('{x}', x.criticality),
    x.obligation_type && t.obligations.types[x.obligation_type as (typeof services)[number]],
  ]
    .filter(Boolean)
    .join(' · ')
}

export function TicketRulesTab({ canManage }: { canManage: boolean }) {
  const [data, setData] = useState<Data>()
  const [selected, setSelected] = useState<string>() // a rule id, 'new' or 'default'
  const [draft, setDraft] = useState<Draft>() // 12.13: what the open new rule was filled in from
  const [saved, setSaved] = useState(false)
  const [error, setError] = useState<string>() // of the list: a move or a delete
  const [moved, setMoved] = useState('')
  const [busy, setBusy] = useState(false)
  const focus = useRef<{ id: string; way: 'up' | 'down' }>(undefined)
  const table = useRef<HTMLTableElement>(null)
  const { dialog, confirm } = useDialog()

  useEffect(() => {
    let live = true
    void load().then((d) => live && setData(d))
    return () => {
      live = false
    }
  }, [])

  // The buttons were off while the move ran, which drops the focus. Put it back, or on the other arrow at an end.
  useEffect(() => {
    if (busy || !focus.current) return
    const { id, way } = focus.current
    focus.current = undefined
    const arrow = (w: string) => table.current?.querySelector<HTMLButtonElement>(`[data-move="${w}:${id}"]:not(:disabled)`)
    ;(arrow(way) ?? arrow(way === 'up' ? 'down' : 'up'))?.focus()
  }, [busy])

  if (!data) return null
  if (data.failed)
    return (
      <p className="login-error" role="alert">
        {r.errors.load}
      </p>
    )
  const d = data
  const select = (id?: string) => {
    setSelected(id)
    setDraft(undefined)
    setSaved(false)
    setError(undefined)
  }
  const reload = async () => setData(await load())

  async function move(i: number, way: 'up' | 'down') {
    const at = way === 'up' ? i - 1 : i
    const [upper, lower, rule] = [d.rules[at], d.rules[at + 1], d.rules[i]]
    if (!upper || !lower || !rule) return
    setBusy(true)
    setError(undefined)
    const { error } = await supabase.rpc('swap_ticket_rules', { p_upper_id: upper.id, p_lower_id: lower.id })
    if (error) setError(ruleError(error).text)
    if (!error || ruleError(error).stale) await reload()
    setMoved(error ? '' : r.moved.replace('{n}', String((way === 'up' ? i - 1 : i + 1) + 1)))
    focus.current = { id: rule.id, way }
    setBusy(false)
  }

  async function remove(rule: Rule) {
    const no = String(d.rules.indexOf(rule) + 1)
    if (!(await confirm({ title: r.deleteConfirm.replace('{n}', no), body: r.deleteHint, ok: r.delete, danger: true }))) return
    const { data: gone, error } = await supabase.from('ticket_rule').update({ deleted_at: new Date().toISOString() }).eq('id', rule.id).is('deleted_at', null).select('id')
    // No error and no row: RLS refused it, or someone else has deleted it already. The list shows which.
    select(error ? rule.id : undefined)
    if (error || !gone?.length) setError(ruleError(error ?? { code: 'P0002' }).text)
    if (!error) await reload()
  }

  const index = d.rules.findIndex((x) => x.id === selected)
  const onSaved = async (id: string) => {
    await reload()
    setSelected(id)
    setDraft(undefined)
    setSaved(true)
    setError(undefined)
  }
  // The names in the answer are from now, so the lists must be too. Nothing is saved here.
  const onDraft = async (x: Draft) => {
    const now = await load()
    if (now.failed) return false
    setData(now)
    select('new')
    setDraft(x)
    return true
  }
  const form = { data: d, saved, onEdit: () => setSaved(false), onClose: () => select(), onSaved }
  const edit = (id: string, label: string) => (
    <button className="btn" type="button" aria-label={label} aria-current={selected === id || undefined} onClick={() => select(id)}>
      {r.edit}
    </button>
  )
  const days = (n: ReactNode) => (
    <td className="c-days">
      <span className="cell-label muted">{r.col.days}: </span>
      {n}
    </td>
  )
  const give = (id: string | null) => (
    <td className="c-give">
      <span className="cell-label muted">{r.col.give}: </span>
      {id ? nameIn(d.groups, id) : <span className="muted">{r.noGroup}</span>}
    </td>
  )

  return (
    <div className="split">
      <div className="stack">
        <AutoTickets from={d.autoFrom} canManage={canManage} />
        {canManage && <PlainRule onDraft={onDraft} />}
        <div className="page-head">
          <span className="muted">{r.intro}</span>
          <div className="spacer" />
          {canManage && (
            <button className="btn" type="button" onClick={() => select('new')}>
              {r.add}
            </button>
          )}
        </div>
        {error && (
          <p className="login-error rules-error" role="alert">
            {error}
          </p>
        )}
        <span className="sr-only" role="status">
          {moved}
        </span>
        <div className="card table-wrap list cards rules">
          <table ref={table}>
            <thead>
              <tr>
                <th>
                  <span className="sr-only">{r.col.order}</span>
                </th>
                <th>{r.col.when}</th>
                <th>{r.col.give}</th>
                <th>{r.col.days}</th>
                {canManage && (
                  <th>
                    <span className="sr-only">{r.col.actions}</span>
                  </th>
                )}
              </tr>
            </thead>
            <tbody>
              {d.rules.map((x, i) => {
                const label = (text: string) => text.replace('{n}', String(i + 1))
                return (
                  <tr key={x.id} className={x.id === selected ? 'on' : undefined}>
                    <td className="c-no">{i + 1}</td>
                    <td className="c-when">
                      {summary(x, d)}
                      {!x.is_active && <span className="tag">{r.off}</span>}
                    </td>
                    {give(x.assignment_group_id)}
                    {!planned(x.ticket_type) ? (
                      <td className="muted c-none">—</td>
                    ) : x.lead_days === null ? (
                      days(
                        <>
                          {d.days} <span className="muted">{r.isDefault}</span>
                        </>,
                      )
                    ) : (
                      days(x.lead_days)
                    )}
                    {canManage && (
                      <td className="c-act">
                        <div className="order">
                          <button className="btn" type="button" data-move={`up:${x.id}`} aria-label={label(r.up)} disabled={busy || i === 0} onClick={() => void move(i, 'up')}>
                            ↑
                          </button>
                          <button className="btn" type="button" data-move={`down:${x.id}`} aria-label={label(r.down)} disabled={busy || i === d.rules.length - 1} onClick={() => void move(i, 'down')}>
                            ↓
                          </button>
                          {edit(x.id, label(r.editRule))}
                        </div>
                      </td>
                    )}
                  </tr>
                )
              })}
              <tr className={selected === 'default' ? 'on' : undefined}>
                <td className="c-no" />
                <td className="c-when">
                  {r.everythingElse}
                  <span className="tag">{r.default}</span>
                </td>
                {give(d.groupId)}
                {days(d.days)}
                {canManage && (
                  <td className="c-act">
                    <div className="order">{edit('default', r.editDefault)}</div>
                  </td>
                )}
              </tr>
            </tbody>
          </table>
        </div>
        <p className="muted hint">{r.defaultHint}</p>
        <p className="muted hint">{r.plannedHint}</p>
      </div>
      {canManage && selected === 'default' && <DefaultForm {...form} />}
      {canManage && (selected === 'new' || index >= 0) && (
        // Remount on another rule only: after a save the form already holds the saved values.
        <RuleForm key={draft?.ai_call_id ?? selected} {...form} draft={draft} rule={d.rules[index]} no={index + 1} onDelete={remove} />
      )}
      {dialog}
    </div>
  )
}

// 12.8: the switch for automatic tickets. It is saved at once. from: the day it was switched on, null when it is off.
function AutoTickets({ from: loaded, canManage }: { from: string | null; canManage: boolean }) {
  const fmt = useFmt()
  const [from, setFrom] = useState(loaded)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string>()

  async function turn(on: boolean) {
    if (busy) return
    setBusy(true)
    setError(undefined)
    const { data, error } = await supabase.rpc('set_auto_tickets', { p_on: on })
    if (error) setError(error.code === '42501' ? r.auto.noPermission : r.auto.failed)
    else setFrom(data)
    setBusy(false)
  }

  return (
    <section className="card">
      <h2>{r.auto.title}</h2>
      {canManage && (
        <label className="switch">
          <input type="checkbox" role="switch" aria-describedby="auto-hint" checked={!!from} onChange={(e) => void turn(e.target.checked)} />
          <span>{r.auto.label}</span>
        </label>
      )}
      <p className="muted hint" id="auto-hint">
        {from ? r.auto.on.replaceAll('{date}', showDate(from, fmt)) : r.auto.off}
      </p>
      {error && (
        <p className="login-error" role="alert">
          {error}
        </p>
      )}
    </section>
  )
}

// 12.13: a sentence to a filled-in new rule. Only with the AI add-on. If it fails, the sentence stays and the form by
// hand works as always.
function PlainRule({ onDraft }: { onDraft: (x: Draft) => Promise<boolean> }) {
  const a = r.plain
  const [on, setOn] = useState(false)
  const [text, setText] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string>()
  useEffect(() => {
    let live = true
    void hasAiAddon().then((x) => live && setOn(x))
    return () => {
      live = false
    }
  }, [])
  if (!on) return null

  async function submit(e: FormEvent) {
    e.preventDefault()
    const sentence = text.trim()
    if (busy) return
    if (!sentence) return setError(a.errors.bad_question)
    setBusy(true)
    setError(undefined)
    const token = (await supabase.auth.getSession()).data.session?.access_token ?? ''
    const res = await fetch(`${import.meta.env.VITE_API_URL}/ai/ticket-rule`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ sentence }),
    }).catch(() => null)
    const body = ((await res?.json().catch(() => null)) ?? {}) as Omit<Draft, 'sentence'> & { error?: string }
    const ok = res?.ok && (await onDraft({ ...body, sentence }))
    if (!ok) setError((a.errors as Record<string, string>)[body.error ?? ''] ?? a.errors.failed)
    setBusy(false)
  }

  return (
    <form className="card plain-rule" aria-labelledby="plain-title" noValidate onSubmit={(e) => void submit(e)}>
      <h2 id="plain-title">{a.title}</h2>
      <label className="field">
        {a.label}
        <textarea name="sentence" rows={2} maxLength={500} value={text} aria-describedby="plain-hint" onChange={(e) => setText(e.target.value)} />
        <span id="plain-hint" className="muted hint">
          {a.hint}
        </span>
      </label>
      {error && (
        <p className="login-error" role="alert">
          {error}
        </p>
      )}
      <button className="btn" type="submit" disabled={busy}>
        {busy ? a.busy : a.fill}
      </button>
    </form>
  )
}

function leftOutText(x: LeftOut): string {
  const a = r.plain.leftOut
  const label = { ticket_type: r.type, category_id: r.category, location_id: r.location, criticality: r.criticality, obligation_type: r.service, assignment_group_id: r.col.give, lead_days: r.days }
  const text = x.reason === 'none' && x.field === 'assignment_group_id' ? a.noGroup : a[x.reason]
  return fill(text, { field: x.field ? label[x.field] : '', text: x.text, options: x.options?.join(', ') ?? '' })
}

type FormProps = { data: Data; saved: boolean; onEdit: () => void; onClose: () => void; onSaved: (id: string) => Promise<void> }

// The card around both forms. Opening one moves the focus to its title: on a phone it is below the list.
function FormCard(props: { title: string; saved: boolean; error?: string; saving: boolean; save: string; onSubmit: () => Promise<void>; onClose: () => void; onDelete?: () => void; children: ReactNode }) {
  const title = useRef<HTMLHeadingElement>(null)
  useEffect(() => title.current?.focus(), [])
  return (
    <form
      className="card rule-form"
      aria-labelledby="rule-title"
      noValidate
      onSubmit={(e: FormEvent) => {
        e.preventDefault()
        void props.onSubmit()
      }}
    >
      <h2 id="rule-title" ref={title} tabIndex={-1}>
        {props.title}
      </h2>
      {props.children}
      {props.saved && (
        <p className="save-ok" role="status">
          ✓ {r.saved}
        </p>
      )}
      {props.error && (
        <p className="login-error" role="alert">
          {props.error}
        </p>
      )}
      <div className="page-head">
        {props.onDelete && (
          <button className="btn" type="button" onClick={props.onDelete}>
            {r.delete}
          </button>
        )}
        <div className="spacer" />
        <button className="btn" type="button" onClick={props.onClose}>
          {r.close}
        </button>
        <button className="btn btn-main" type="submit" disabled={props.saving}>
          {props.saving ? t.settings.saving : props.save}
        </button>
      </div>
    </form>
  )
}

// Active groups, and the one it has now even if that is switched off.
const groupOptions = (groups: Group[], now: string) =>
  groups
    .filter((x) => x.is_active || x.id === now)
    .map((x) => (
      <option key={x.id} value={x.id}>
        {x.is_active ? x.name : r.inactiveGroup.replace('{name}', x.name)}
      </option>
    ))

const wholeDays = (v: string) => /^\d{1,3}$/.test(v) && Number(v) <= 365

function RuleForm({ data, rule, draft, no, saved, onEdit, onClose, onSaved, onDelete }: FormProps & { rule?: Rule; draft?: Draft; no: number; onDelete: (rule: Rule) => Promise<void> }) {
  const [form, setForm] = useState({
    type: rule?.ticket_type ?? '',
    category: rule?.category_id ?? '',
    location: rule?.location_id ?? '',
    criticality: rule?.criticality ?? '',
    service: rule?.obligation_type ?? '',
    group: rule?.assignment_group_id ?? '',
    days: rule?.lead_days?.toString() ?? '',
    on: rule?.is_active ?? true,
    ...byFormKey(draft?.values ?? {}),
  })
  // 12.13: the fields that still hold what AI filled in.
  const [ai, setAi] = useState(() => new Set(Object.keys(byFormKey(draft?.values ?? {}))))
  const { dialog, confirm } = useDialog()
  const [error, setError] = useState<string>()
  const [saving, setSaving] = useState(false)
  const edit = (change: Partial<typeof form>) => {
    setForm({ ...form, ...change })
    setAi(new Set([...ai].filter((k) => !(k in change))))
    setError(undefined)
    onEdit()
  }
  const isPlanned = planned(form.type)
  // A part that left a field empty is settled once the admin fills in that field.
  const leftOut = (draft?.left_out ?? []).filter((x) => !x.field || !form[formKey[x.field]])
  const notes = Object.fromEntries(Object.entries(byFormKey(draft?.names ?? {})).flatMap(([k, text]) => (ai.has(k) && text ? [[k, { text }]] : [])))

  async function submit() {
    if (!form.group) return setError(r.errors.noGroup)
    if (isPlanned && form.days && !wholeDays(form.days)) return setError(r.errors.days)
    // Without a condition that was asked for, a rule takes more tickets than the admin meant.
    if (leftOut.length && !(await confirm({ title: r.plain.confirm, body: leftOut.map(leftOutText).join(' '), ok: r.save }))) return
    setError(undefined)
    setSaving(true)
    const { data: id, error } = await supabase.rpc('save_ticket_rule', {
      p_id: rule?.id,
      p_assignment_group_id: form.group,
      p_is_active: form.on,
      p_ticket_type: form.type || undefined,
      p_category_id: form.category || undefined,
      p_location_id: form.location || undefined,
      p_criticality: form.criticality || undefined,
      // Hidden for a breakdown or request, so never sent for one.
      p_obligation_type: (isPlanned && form.service) || undefined,
      p_lead_days: isPlanned && form.days ? Number(form.days) : undefined,
    })
    if (error) setError(ruleError(error).text)
    else await onSaved(id)
    setSaving(false)
  }

  const select = (key: 'type' | 'category' | 'location' | 'criticality' | 'service', label: string, any: string, options: ReactNode) => (
    <label className="field">
      <span>
        {label} <AiMark name={key} />
      </span>
      <select name={key} value={form[key]} onChange={(e) => edit({ [key]: e.target.value })}>
        <option value="">{any}</option>
        {options}
      </select>
    </label>
  )
  const tree = (rows: Node[], now: string) => {
    const parents = new Set(rows.map((x) => x.parent_id))
    return (
      <>
        {/* Never shown as "any": a place this person cannot see is still a condition. */}
        {now && !rows.some((x) => x.id === now) && <option value={now}>{r.unknown}</option>}
        {buildTree(rows).map(({ row, depth }) => (
          <option key={row.id} value={row.id} disabled={!row.on && row.id !== now}>
            {'— '.repeat(depth) + (parents.has(row.id) ? r.allBelow.replace('{name}', row.name) : row.name)}
          </option>
        ))}
      </>
    )
  }

  return (
    <AiMarks value={{ keys: ai, notes }}>
    <FormCard
      title={rule ? r.rule.replace('{n}', String(no)) : r.add}
      save={r.save}
      saved={saved}
      error={error}
      saving={saving}
      onSubmit={submit}
      onClose={onClose}
      onDelete={rule && (() => void onDelete(rule))}
    >
      {draft && <p className="muted hint">{fill(r.plain.filled, { text: draft.sentence })}</p>}
      {leftOut.length > 0 && (
        <div className="left-out" role="alert">
          <strong>{r.plain.leftOutTitle}</strong>
          <ul>
            {leftOut.map((x) => (
              <li key={[x.reason, x.field, x.text].join()}>{leftOutText(x)}</li>
            ))}
          </ul>
          {r.plain.leftOutHint}
        </div>
      )}
      {select('type', r.type, r.any, types.map((x) => <option key={x} value={x}>{t.tickets.types[x]}</option>))}
      {select('category', r.category, r.anyCategory, tree(data.categories, form.category))}
      {select('location', r.location, r.anyLocation, tree(data.locations, form.location))}
      <div className="pair">
        {select('criticality', r.criticality, r.any, ['A', 'B', 'C'].map((x) => <option key={x}>{x}</option>))}
        {isPlanned && select('service', r.service, r.any, services.map((x) => <option key={x} value={x}>{t.obligations.types[x]}</option>))}
      </div>
      <label className="field">
        <span>
          {r.col.give} <AiMark name="group" />
        </span>
        <select name="group" value={form.group} required onChange={(e) => edit({ group: e.target.value })}>
          {!form.group && <option value="">{r.chooseGroup}</option>}
          {groupOptions(data.groups, form.group)}
        </select>
      </label>
      {isPlanned && (
        <label className="field">
          <span>
            {r.days} <AiMark name="days" />
          </span>
          <input name="days" type="number" min={0} max={365} step={1} inputMode="numeric" value={form.days} aria-describedby="rule-days-hint" onChange={(e) => edit({ days: e.target.value })} />
          <span id="rule-days-hint" className="muted hint">
            {r.daysHint.replace('{n}', String(data.days))}
          </span>
        </label>
      )}
      <label className="check">
        <input name="on" type="checkbox" checked={form.on} onChange={(e) => edit({ on: e.target.checked })} />
        {r.on}
      </label>
      {isPlanned && <ServiceCount category={form.category} location={form.location} criticality={form.criticality} service={form.service} />}
    </FormCard>
    {dialog}
    </AiMarks>
  )
}

// How many services fit the conditions as they are in the form, before saving.
function ServiceCount({ category, location, criticality, service }: { category: string; location: string; criticality: string; service: string }) {
  const key = [category, location, criticality, service].join()
  const [count, setCount] = useState<{ key: string; n: number | null }>()
  useEffect(() => {
    let live = true
    const timer = setTimeout(() => {
      void supabase
        .rpc('count_rule_services', {
          p_category_id: category || undefined,
          p_location_id: location || undefined,
          p_criticality: criticality || undefined,
          p_obligation_type: service || undefined,
        })
        .then(({ data, error }) => live && setCount({ key, n: error ? null : data }))
    }, 300)
    return () => {
      live = false
      clearTimeout(timer)
    }
  }, [key, category, location, criticality, service])

  // A count of other conditions than the ones shown is never left on the screen.
  const now = count?.key === key ? count : undefined
  // No right to see services, or the count failed: no number rather than a wrong one.
  if (now && now.n === null) return null
  return (
    <div className="count" role="status">
      {now ? (now.n === 1 ? r.countOne : r.count).replace('{n}', String(now.n)) : r.counting}
      <span className="sub hint">{r.countHint}</span>
    </div>
  )
}

function DefaultForm({ data, saved, onEdit, onClose, onSaved }: FormProps) {
  const [group, setGroup] = useState(data.groupId ?? '')
  const [days, setDays] = useState(String(data.days))
  const [error, setError] = useState<string>()
  const [saving, setSaving] = useState(false)
  const edit = (set: (v: string) => void) => (e: { target: { value: string } }) => {
    set(e.target.value)
    setError(undefined)
    onEdit()
  }

  async function submit() {
    if (!wholeDays(days)) return setError(r.errors.days)
    setError(undefined)
    setSaving(true)
    const { error } = await supabase.rpc('save_ticket_default', { p_default_lead_days: Number(days), p_default_group_id: group || undefined })
    if (error) setError(ruleError(error).text)
    else await onSaved('default')
    setSaving(false)
  }

  return (
    <FormCard title={r.everythingElse} save={r.saveDefault} saved={saved} error={error} saving={saving} onSubmit={submit} onClose={onClose}>
      <label className="field">
        {r.col.give}
        <select name="group" value={group} onChange={edit(setGroup)}>
          <option value="">{r.noGroup}</option>
          {groupOptions(data.groups, group)}
        </select>
      </label>
      <label className="field">
        {r.days}
        <input name="days" type="number" min={0} max={365} step={1} inputMode="numeric" value={days} aria-describedby="rule-days-hint" onChange={edit(setDays)} />
        <span id="rule-days-hint" className="muted hint">
          {r.defaultDaysHint}
        </span>
      </label>
    </FormCard>
  )
}
