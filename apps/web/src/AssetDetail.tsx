import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { Link, useParams, useSearchParams } from 'react-router'
import { AttachmentsTab } from './Attachments'
import { bestLine, CoverageCard, CoverageTab, StatusTag as CoverageState } from './Coverage'
import { Overlay } from './Dialog'
import { Icon } from './icons'
import { lineFields } from './AssetForm'
import { ObligationsCard, ObligationsTab, StateTag } from './Obligations'
import { ServiceHistoryTab } from './Service'
import { loadStatuses, statusName, StatusTag, type Status } from './Assets'
import { AiMark, AiMarks, ConfirmCard, fill, outcome, useDiscardOnLeave, useDraft, type Draft, type Line } from './AiDraft'
import { showDate, showDateTime, showMoney, showNumber, tenantToday, type Fmt } from './format'
import { t } from './i18n'
import { supabase } from './supabase'
import { buildTree, lineage } from './tree'
import type { Database, Json, Tables } from './types/database'

type Asset = Tables<'asset_view'>
type Field = Tables<'field_definition'>
type Node = { id: string; parent_id: string | null; name: string }
type Category = Node & { is_active: boolean }
type Place = Node & { active: boolean }
export type History = Database['public']['Functions']['asset_history']['Returns'][number]
export type Change = { field: string; from?: string; to?: string; hidden?: boolean }
type Can = (domain: string, operation: string) => boolean

const PAGE = 50
const d = t.assetDetail
const h = d.history
// Shown in the Audit tab under these labels; custom keys use their field's label.
const labels: Record<string, string> = {
  name: t.assetForm.name,
  tag: t.assetForm.tag,
  category_id: t.assetForm.category,
  location_id: t.assetForm.location,
  status: t.assetForm.status,
  status_id: t.assetForm.status,
  status_reason: d.statusReason,
  location_reason: d.transferReason,
  quantity: t.assetForm.quantity,
  parent_asset_id: t.assetForm.parent,
  criticality: t.assetForm.criticality,
  purchase_currency: t.assetForm.currency,
  oem_vendor_id: t.assetForm.oemVendor,
  om_vendor_id: t.assetForm.omVendor,
  ...t.settings.assetFields,
}
// Bookkeeping columns, not shown as changes.
const skip = new Set(['id', 'tenant_id', 'created_at', 'updated_at', 'created_by', 'updated_by', 'status_changed_at', 'location_changed_at', 'deleted_at', 'custom_values'])
const obj = (j: Json | undefined) => (j && typeof j === 'object' && !Array.isArray(j) ? j : {})
const same = (a: Json | undefined, b: Json | undefined) => JSON.stringify(a ?? null) === JSON.stringify(b ?? null)

// One history row to readable lines: each changed field old → new, then the ones masked for this user.
export function changes(row: History, label: (key: string) => string, show: (key: string, v: Json | undefined) => string): Change[] {
  const o = obj(row.old_data)
  const n = obj(row.new_data)
  const oc = obj(o.custom_values)
  const nc = obj(n.custom_values)
  const out: Change[] = []
  // The tenant status (3.7) says it better than the system status in the same row.
  const hide = (k: string) => skip.has(k) || (k === 'status' && 'status_id' in n)
  for (const k of new Set([...Object.keys(o), ...Object.keys(n)]))
    if (!hide(k) && !same(o[k], n[k])) out.push({ field: label(k), from: show(k, o[k]), to: show(k, n[k]) })
  for (const k of new Set([...Object.keys(oc), ...Object.keys(nc)]))
    if (!same(oc[k], nc[k])) out.push({ field: label(`custom.${k}`), from: show(`custom.${k}`, oc[k]), to: show(`custom.${k}`, nc[k]) })
  for (const k of row.hidden_fields) out.push({ field: label(k), hidden: true })
  return out
}

export function historyTitle(row: History): string {
  if (row.action === 'insert') return h.created
  if (row.action === 'soft_delete') return h.deleted
  const n = obj(row.new_data)
  if ('status_changed_at' in n) return h.statusChanged
  return 'location_reason' in n ? h.transferred : h.updated
}

// Keyset cursor for Load more: the last row shown, when the page came back full.
export function moreCursor(rows: History[]): { p_before: string; p_before_id: string } | undefined {
  const last = rows[PAGE - 1]
  return rows.length > PAGE && last ? { p_before: last.occurred_at, p_before_id: last.id } : undefined
}

// 11.3: a tab shows only when the user may open it; Overview and Audit always.
const tabDomain = { coverage: 'coverage_contract', obligations: 'obligation', service: 'service_record', attachments: 'asset_attachment' } as const
const allTabs = ['overview', 'coverage', 'obligations', 'service', 'attachments', 'audit'] as const
export const visibleTabs = (can: Can) => allTabs.filter((k) => !(k in tabDomain) || can(tabDomain[k as keyof typeof tabDomain], 'view'))

type Obligation = Tables<'obligation'>
type CoverageLine = Database['public']['Functions']['asset_coverage']['Returns'][number]
// 11.3 summary: the next due (active obligations only), the last done of any, and the best coverage line.
export function summary(obligations: Obligation[], lines: CoverageLine[]) {
  const next = obligations.filter((o) => o.is_active).sort((x, y) => x.next_due_date.localeCompare(y.next_due_date))[0]
  const last = obligations.map((o) => o.last_done_date).filter((x): x is string => !!x).sort().at(-1)
  return { next, last, best: bestLine(lines) }
}

const statusLabel = (s: string) => (t.assets.statuses as Record<string, string>)[s] ?? s
const a = d.actions

// A transfer or status action error to a message (codes from transfer_asset and change_asset_status).
export function actionError(e: { code?: string; message?: string }): string {
  if (e.code === '42501') return a.errors.noPermission
  if (e.code === 'P0002') return a.errors.notFound
  if (e.code === '23514') return a.errors.locationInactive
  if (e.code === '23502') return a.errors.reasonRequired
  if (e.code === '22023') return e.message?.includes('already at') ? a.errors.sameLocation : e.message?.includes('cannot be transferred') ? a.errors.disposed : a.errors.statusNotAllowed
  return a.errors.failed
}

export function AssetDetailPage({ can }: { can: Can }) {
  const { assetId = '' } = useParams()
  const [asset, setAsset] = useState<Asset | null>()
  const [tags, setTags] = useState<Record<string, string>>({})
  const [children, setChildren] = useState<Pick<Asset, 'id' | 'tag' | 'name'>[]>([])
  const [categories, setCategories] = useState<Category[]>([])
  const [places, setPlaces] = useState<Place[]>([])
  const [fields, setFields] = useState<Field[]>([])
  const [domains, setDomains] = useState<Record<string, string>>({})
  const [tenant, setTenant] = useState<Fmt>()
  const [statuses, setStatuses] = useState<Status[]>([])
  const [vendors, setVendors] = useState<{ id: string; name: string; is_active: boolean }[]>([])
  // Change status offers what the database allows now (allowed_asset_statuses, 3.7).
  const [targets, setTargets] = useState<string[]>([])
  // ?tab= from a finished ticket (12.6); a tab the user cannot see falls back to Overview. Not in the state: the rights can load later.
  const [params] = useSearchParams()
  const [picked, setTab] = useState<(typeof allTabs)[number]>()
  const tab = picked ?? visibleTabs(can).find((k) => k === params.get('tab')) ?? 'overview'
  // 10.9: a chat draft opens its dialog prefilled; the dialog asks to confirm before it runs (AiDraft.tsx).
  const draft = useDraft(['transfer_asset', 'change_status'], assetId)
  const [dialog, setDialog] = useState<'transfer' | 'retire' | 'status' | undefined>(draft && (draft.intent === 'transfer_asset' ? 'transfer' : 'status'))
  const saved = useRef(false) // saved or discarded: the outcome is settled
  useDiscardOnLeave(draft, saved)
  const [aiLive, setAiLive] = useState(!!draft)
  // Bumped after an action: reloads the asset and the Audit tab.
  const [version, setVersion] = useState(0)

  useEffect(() => {
    let live = true
    void Promise.all([
      supabase.from('asset_view').select('*').eq('id', assetId),
      supabase.from('asset_view').select('id, tag, name').eq('parent_asset_id', assetId).order('tag'),
      supabase.from('asset_category').select('id, parent_id, name, is_active').is('deleted_at', null),
      supabase.from('location').select('id, parent_id, name, active').is('deleted_at', null),
      supabase.from('field_definition').select('*').eq('entity', 'asset').is('deleted_at', null),
      supabase.rpc('field_domains', { p_entity: 'asset' }),
      supabase.from('tenant').select('time_zone, date_format, locale'),
      loadStatuses(),
      supabase.rpc('allowed_asset_statuses', { p_asset_id: assetId }),
      supabase.from('vendor_view').select('id, name, is_active'),
    ]).then(async ([a, ch, c, l, f, dm, tn, st, al, vn]) => {
      const row = a.data?.[0] ?? null
      const parent = row?.parent_asset_id ? (await supabase.from('asset_view').select('id, tag').eq('id', row.parent_asset_id)).data?.[0] : undefined
      if (!live) return
      setAsset(row)
      setChildren(ch.data ?? [])
      setCategories(c.data ?? [])
      setPlaces(l.data ?? [])
      setFields(f.data ?? [])
      setDomains(Object.fromEntries((dm.data ?? []).map((x) => [x.id, x.code])))
      setTenant(tn.data?.[0])
      setStatuses(st.data ?? [])
      setTargets(al.data ?? [])
      setVendors((vn.data ?? []).map((x) => ({ id: x.id ?? '', name: x.name ?? '', is_active: x.is_active ?? false })))
      if (parent?.id && parent.tag) setTags((m) => ({ ...m, [parent.id as string]: parent.tag as string }))
    })
    return () => {
      live = false
    }
  }, [assetId, version])

  if (asset === undefined) return <p className="muted" role="status">{d.loading}</p>
  if (asset === null) return <p className="muted">{d.notFound}</p>

  const seeMoney = can('asset_financials', 'view')
  const canSee = (f: Field) => can(domains[f.security_domain_id] ?? '', 'view')
  const path = (rows: Node[], id: string | null) =>
    id
      ? lineage(rows, id)
          .reverse()
          .map((x) => rows.find((r) => r.id === x)?.name)
          .join(' › ') || '—'
      : '—'
  const line = lineFields(fields, categories, asset.category_id ?? '')
  const custom = obj(asset.custom_values)
  const fieldOf = (key: string) => fields.find((f) => f.key === key)
  // A value as text: ids to names and tags, statuses and list codes to labels.
  const show = (key: string, v: Json | undefined): string => {
    if (v === undefined || v === null || v === '') return '—'
    const s = String(v)
    if (key === 'category_id') return path(categories, s)
    if (key === 'location_id') return path(places, s)
    if (key === 'parent_asset_id') return tags[s] ?? '—'
    if (key === 'status') return statusLabel(s)
    if (key === 'status_id') return statusName(statuses, s)
    if (key === 'purchase_value' && typeof v === 'number') return showNumber(v, tenant)
    // Plain dates (purchase, in service, custom date fields) in the tenant format.
    if (/^\d{4}-\d{2}-\d{2}$/.test(s)) return showDate(s, tenant)
    // A merged (soft-deleted) vendor is not in vendor_view.
    if (key === 'oem_vendor_id' || key === 'om_vendor_id') return vendors.find((x) => x.id === s)?.name ?? (can('vendor_core', 'view') ? d.formerVendor : d.hidden)
    if (typeof v === 'boolean') return v ? t.categories.yes : t.categories.no
    const f = key.startsWith('custom.') ? fieldOf(key.slice(7)) : undefined
    const option = f?.type === 'list' && Array.isArray(f.options) ? (f.options as { code: string; label: string }[]).find((o) => o.code === s) : undefined
    return option?.label ?? s
  }
  const label = (key: string) => (key.startsWith('custom.') ? (fieldOf(key.slice(7))?.label ?? key.slice(7)) : (labels[key] ?? key))
  const money = !seeMoney ? <Hidden /> : asset.purchase_value == null ? '—' : showMoney(asset.purchase_value, asset.purchase_currency, tenant)
  const parentTag = asset.parent_asset_id ? tags[asset.parent_asset_id] : undefined
  const live = asset.status !== 'disposed'
  const lifecycle = live && can('asset_lifecycle', 'execute')
  const tag = asset.tag ?? ''
  const id = asset.id ?? assetId
  const close = () => {
    setDialog(undefined)
    setAiLive(false)
    if (draft && !saved.current) {
      saved.current = true
      void outcome(draft.ai_call_id, 'discarded')
    }
  }
  const done = () => {
    close()
    setVersion((v) => v + 1)
  }
  // The draft only for the dialog it was made for, and once: a later dialog opened by hand is plain.
  const ai = (kind: 'transfer' | 'status', title: string, lines: (choice: string, reason: string) => Line[]) =>
    draft && aiLive && dialog === kind ? {
      draft, title, lines,
      onSaved: () => {
        saved.current = true
        void outcome(draft.ai_call_id, 'saved')
      },
      onCancel: () => void outcome(draft.ai_call_id, 'discarded'),
    } : undefined
  const placeName = (id?: string | null) => places.find((p) => p.id === id)?.name ?? ''
  const reasonLine = (reason: string): Line[] => (reason.trim() ? [{ label: a.reason, to: reason.trim() }] : [])

  return (
    <>
      <title>{`${asset.name ?? t.pages.assetDetail} · ${t.app.name}`}</title>
      <div className="page-head">
        <div>
          <span className="muted">
            <Link className="row-link" to="/assets">
              {t.pages.assets}
            </Link>
            {` / ${categories.find((c) => c.id === asset.category_id)?.name ?? ''}`}
          </span>
          <h1>
            {asset.name}
            <StatusTag statuses={statuses} id={asset.status_id} system={asset.status} />
          </h1>
        </div>
        <div className="spacer" />
        <div className="ticket-actions">
          {(can('asset_core', 'view') || lifecycle || targets.length > 0) && (
            <More>
              {can('asset_core', 'view') && (
                <Link className="menu-item" to={`/assets/${asset.id}/label`}>
                  {d.label.button}
                </Link>
              )}
              {lifecycle && (
                <button className="menu-item" type="button" onClick={() => setDialog('transfer')}>
                  {a.transfer}
                </button>
              )}
              {targets.length > 0 && (
                <button className="menu-item" type="button" onClick={() => setDialog('status')}>
                  {a.changeStatus}
                </button>
              )}
              {lifecycle && (
                <button className="menu-item danger" type="button" onClick={() => setDialog('retire')}>
                  {a.retire}
                </button>
              )}
            </More>
          )}
          {/* 12.5: a disposed asset takes no new ticket (L11). */}
          {live && can('ticket', 'create') && (
            <Link className={can('asset_core', 'update') ? 'btn' : 'btn btn-main'} to={`/assets/${asset.id}/report`}>
              {t.report.title}
            </Link>
          )}
          {can('asset_core', 'update') && (
            <Link className="btn btn-main" to={`/assets/${asset.id}/edit`}>
              {d.edit}
            </Link>
          )}
        </div>
      </div>
      <Summary key={version} assetId={id} can={can} tenant={tenant} />
      <div className="tabs" role="tablist">
        {visibleTabs(can).map((k) => (
          <button key={k} type="button" role="tab" aria-selected={tab === k} className={tab === k ? 'on' : ''} onClick={() => setTab(k)}>
            {d.tabs[k]}
          </button>
        ))}
      </div>
      {tab === 'overview' ? (
        <div className="stack detail">
          <section className="card">
            <h2>{t.assetForm.details}</h2>
            <dl className="kv">
              <Row k={t.assetForm.tag}>
                <b>{asset.tag}</b>
              </Row>
              <Row k={t.assetForm.category}>{path(categories, asset.category_id)}</Row>
              <Row k={t.assetForm.location}>{path(places, asset.location_id)}</Row>
              <Row k={d.makeModel}>{[asset.manufacturer, asset.model].filter(Boolean).join(' ') || '—'}</Row>
              <Row k={t.settings.assetFields.serial_number}>{asset.serial_number ?? '—'}</Row>
              <Row k={d.purchase}>
                {showDate(asset.purchase_date, tenant)} · {money}
              </Row>
              <Row k={t.settings.assetFields.in_service_date}>{showDate(asset.in_service_date, tenant)}</Row>
              <Row k={t.assetForm.criticality}>{asset.criticality ?? '—'}</Row>
              <Row k={t.assetForm.quantity}>{asset.quantity}</Row>
              {asset.status_reason && <Row k={d.statusReason}>{asset.status_reason}</Row>}
              {asset.location_reason && <Row k={d.transferReason}>{asset.location_reason}</Row>}
              <Row k={t.assetForm.parent}>{parentTag ? <Link className="row-link" to={`/assets/${asset.parent_asset_id}`}>{parentTag}</Link> : '—'}</Row>
              <Row k={d.children}>
                {children.length
                  ? children.map((c, i) => (
                      <span key={c.id}>
                        {i > 0 && ', '}
                        <Link className="row-link" to={`/assets/${c.id}`}>
                          {c.tag}
                        </Link>{' '}
                        {c.name}
                      </span>
                    ))
                  : '—'}
              </Row>
              {([
                [t.assetForm.oemVendor, asset.oem_vendor_id],
                [t.assetForm.omVendor, asset.om_vendor_id],
              ] as const).map(([k, vid]) => {
                const x = vendors.find((y) => y.id === vid)
                return (
                  <Row key={k} k={k}>
                    {!vid ? (
                      '—'
                    ) : !can('vendor_core', 'view') ? (
                      <Hidden />
                    ) : (
                      <>
                        <Link className="row-link" to={`/vendors?id=${vid}`}>
                          {x?.name ?? d.formerVendor}
                        </Link>
                        {x && !x.is_active && <span className="tag">{t.vendors.inactive}</span>}
                      </>
                    )}
                  </Row>
                )
              })}
            </dl>
          </section>
          {can('coverage_contract', 'view') && <CoverageCard assetId={id} can={can} />}
          {can('obligation', 'view') && <ObligationsCard assetId={id} onRecord={can('obligation', 'complete') ? () => setTab('obligations') : undefined} />}
          {line.length > 0 && (
            <section className="card">
              <h2>{t.assetForm.fields}</h2>
              <dl className="kv">
                {line.map((f) => (
                  <Row key={f.id} k={f.unit ? `${f.label} (${f.unit})` : f.label}>
                    {canSee(f) ? show(`custom.${f.key}`, custom[f.key]) : <Hidden />}
                  </Row>
                ))}
              </dl>
            </section>
          )}
        </div>
      ) : tab === 'coverage' ? (
        <CoverageTab assetId={id} can={can} />
      ) : tab === 'obligations' ? (
        <ObligationsTab tenantId={asset.tenant_id ?? ''} assetId={id} asset={asset} can={can} />
      ) : tab === 'service' ? (
        <ServiceHistoryTab tenantId={asset.tenant_id ?? ''} assetId={id} can={can} />
      ) : tab === 'attachments' ? (
        <AttachmentsTab tenantId={asset.tenant_id ?? ''} entityId={id} can={can} tenant={tenant} />
      ) : (
        <AuditTab key={`${asset.id}-${version}`} assetId={asset.id ?? assetId} tenant={tenant} label={label} show={show} onTags={(m) => setTags((x) => ({ ...x, ...m }))} known={tags} />
      )}
      {dialog === 'transfer' && live && can('asset_lifecycle', 'execute') && (
        <ActionDialog
          ai={ai('transfer', fill(t.aiDraft.transferTitle, { tag }), (to, reason) => [{ label: a.to, from: placeName(asset.location_id), to: placeName(to) }, ...reasonLine(reason)])}
          choiceKey="location_id"
          title={a.transferTitle.replace('{tag}', tag)}
          hint={a.transferHint}
          submit={a.transfer}
          // Active places only; the current one cannot be picked. Inactive ones keep the tree shape.
          choices={{ label: a.to, placeholder: a.choose, options: buildTree(places).map(({ row, depth }) => ({ value: row.id, text: `${'— '.repeat(depth)}${row.name}`, off: !row.active || row.id === asset.location_id })) }}
          run={(to, reason) => supabase.rpc('transfer_asset', { p_asset_id: id, p_to_location_id: to, p_reason: reason })}
          onClose={close}
          onDone={done}
        />
      )}
      {dialog === 'retire' && (
        <ActionDialog
          danger
          title={a.retireTitle.replace('{tag}', tag)}
          hint={a.retireHint}
          submit={a.retire}
          run={(_, reason) => supabase.rpc('change_asset_status', { p_asset_id: id, p_status: 'disposed', p_reason: reason })}
          onClose={close}
          onDone={done}
        />
      )}
      {dialog === 'status' && targets.length > 0 && (
        <ActionDialog
          ai={ai('status', fill(t.aiDraft.statusTitle, { tag }), (to, reason) => [{ label: a.newStatus, from: statusName(statuses, asset.status_id ?? ''), to: statusName(statuses, to) }, ...reasonLine(reason)])}
          choiceKey="status_id"
          title={a.statusTitle.replace('{tag}', tag)}
          submit={a.changeStatus}
          choices={{ label: a.newStatus, placeholder: a.chooseStatus, options: targets.map((s) => ({ value: s, text: statusName(statuses, s) })) }}
          run={(status, reason) => supabase.rpc('change_asset_status', { p_asset_id: id, p_status_id: status, p_reason: reason })}
          onClose={close}
          onDone={done}
        />
      )}
    </>
  )
}

// One modal for transfer, retire and change status: an optional choice, a reason, the action.
function ActionDialog(props: {
  title: string
  hint?: string
  submit: string
  danger?: boolean
  choices?: { label: string; placeholder: string; options: { value: string; text: string; off?: boolean }[] }
  run: (choice: string, reason: string) => PromiseLike<{ error: { code?: string; message?: string } | null }>
  onClose: () => void
  onDone: () => void
  // 10.9: prefilled from a chat draft; Submit then shows the confirm step, and only Confirm runs.
  ai?: { draft: Draft; title: string; lines: (choice: string, reason: string) => Line[]; onSaved: () => void; onCancel: () => void }
  choiceKey?: string
}) {
  const { choices, ai } = props
  const start = ai && props.choiceKey ? ai.draft.values[props.choiceKey] ?? '' : ''
  // A drafted choice the dialog does not offer (inactive, the current place, not allowed now) stays empty.
  const [choice, setChoice] = useState(choices?.options.some((o) => o.value === start && !o.off) ? start : '')
  const [reason, setReason] = useState(ai?.draft.values.reason ?? '')
  const [aiKeys, setAiKeys] = useState(() => new Set([...(choice ? ['choice'] : []), ...(reason ? ['reason'] : [])]))
  const [confirming, setConfirming] = useState(false)
  const [error, setError] = useState<string>()
  const [busy, setBusy] = useState(false)
  const note = ai && props.choiceKey ? ai.draft.notes[props.choiceKey] : undefined
  const edit = (k: string) => setAiKeys((s) => (s.has(k) ? new Set([...s].filter((x) => x !== k)) : s))

  async function go() {
    setBusy(true)
    const { error } = await props.run(choice, reason)
    setBusy(false)
    setConfirming(false)
    if (error) return setError(actionError(error))
    ai?.onSaved()
    props.onDone()
  }

  function send(ev: FormEvent) {
    ev.preventDefault()
    if (ai) {
      setError(undefined)
      return setConfirming(true)
    }
    void go()
  }

  const back = () => {
    setConfirming(false)
    ai?.onCancel()
  }
  // One overlay for the form and its confirm step, so focus goes back to the opener at the end.
  return (
    <Overlay onCancel={ai && confirming ? back : props.onClose}>
    {ai && confirming ? (
      <ConfirmCard title={ai.title} lines={ai.lines(choice, reason)} busy={busy} onConfirm={() => void go()} onCancel={back} />
    ) : (
    <AiMarks.Provider value={{ keys: aiKeys, notes: note ? { choice: note } : {} }}>
      <form className="card dialog" role="dialog" aria-modal="true" aria-labelledby="action-title" onSubmit={send} noValidate>
        <h2 id="action-title">{props.title}</h2>
        {props.hint && <p className="muted">{props.hint}</p>}
        {ai && <p className="banner">{t.aiDraft.dialogBanner}</p>}
        {error && (
          <p className="login-error" role="alert">
            {error}
          </p>
        )}
        {choices && (
          <label className="field">
            {choices.label}
            <select name="choice" value={choice} autoFocus onChange={(ev) => {
              setChoice(ev.target.value)
              edit('choice')
            }}>
              <option value="">{choices.placeholder}</option>
              {choices.options.map((o) => (
                <option key={o.value} value={o.value} disabled={o.off}>
                  {o.text}
                </option>
              ))}
            </select>
            <AiMark name="choice" />
          </label>
        )}
        <label className="field">
          {a.reason}
          <textarea name="reason" rows={3} value={reason} autoFocus={!choices} onChange={(ev) => {
            setReason(ev.target.value)
            edit('reason')
          }} />
          <AiMark name="reason" />
        </label>
        <div className="page-head">
          <div className="spacer" />
          <button className="btn" type="button" onClick={props.onClose}>
            {a.cancel}
          </button>
          <button className={props.danger ? 'btn btn-danger' : 'btn btn-main'} type="submit" disabled={busy || (!!choices && !choice)}>
            {props.submit}
          </button>
        </div>
      </form>
    </AiMarks.Provider>
    )}
    </Overlay>
  )
}

// 11.3: secondary actions behind one button. Closes on a pick, outside click or Esc; focus stays on the button.
export function More({ children }: { children: ReactNode }) {
  const [open, setOpen] = useState(false)
  const box = useRef<HTMLDivElement>(null)
  const button = useRef<HTMLButtonElement>(null)
  const id = useId()

  useEffect(() => {
    if (!open) return
    const outside = (e: MouseEvent) => !box.current?.contains(e.target as globalThis.Node) && setOpen(false)
    const esc = (e: KeyboardEvent) => {
      if (e.key !== 'Escape') return
      setOpen(false)
      button.current?.focus()
    }
    document.addEventListener('mousedown', outside)
    document.addEventListener('keydown', esc)
    return () => {
      document.removeEventListener('mousedown', outside)
      document.removeEventListener('keydown', esc)
    }
  }, [open])

  return (
    <div className="more" ref={box}>
      <button ref={button} className="btn" type="button" aria-expanded={open} aria-controls={id} onClick={() => setOpen(!open)}>
        {d.more} <Icon name="down" />
      </button>
      {open && (
        // A pick opens a dialog: focus the button first so the dialog returns focus there, not to a removed item.
        <div
          className="more-menu card"
          id={id}
          onClick={() => {
            button.current?.focus()
            setOpen(false)
          }}
        >
          {children}
        </div>
      )}
    </div>
  )
}

// 11.3: next service, coverage state and last service, each only with the right to see it.
function Summary({ assetId, can, tenant }: { assetId: string; can: Can; tenant?: Fmt }) {
  const seeObligations = can('obligation', 'view')
  const seeCoverage = can('coverage_contract', 'view')
  const [data, setData] = useState<{ obligations: Obligation[]; lines: CoverageLine[] }>()
  useEffect(() => {
    let live = true
    void Promise.all([
      seeObligations ? supabase.from('obligation').select('*').eq('asset_id', assetId).is('deleted_at', null) : undefined,
      seeCoverage ? supabase.rpc('asset_coverage', { p_asset_ids: [assetId] }) : undefined,
    ]).then(([o, c]) => live && setData({ obligations: o?.data ?? [], lines: c?.data ?? [] }))
    return () => {
      live = false
    }
  }, [assetId, seeObligations, seeCoverage])

  if (!data || !tenant || (!seeObligations && !seeCoverage)) return null
  const s = d.summary
  const { next, last, best } = summary(data.obligations, data.lines)
  return (
    <dl className="summary card">
      {seeObligations && (
        <div>
          <dt>{s.nextService}</dt>
          <dd>
            {next ? (
              <>
                {showDate(next.next_due_date, tenant)} <StateTag state={next.due_state} />
              </>
            ) : (
              s.none
            )}
          </dd>
        </div>
      )}
      {seeCoverage && (
        <div>
          <dt>{s.coverage}</dt>
          <dd>
            {best ? (
              <>
                <CoverageState row={best} today={tenantToday(tenant.time_zone)} /> <span className="muted">{t.coverage.to.replace('{date}', showDate(best.end_date, tenant))}</span>
              </>
            ) : (
              <span className="tag status neutral">{t.coverage.status.none}</span>
            )}
          </dd>
        </div>
      )}
      {seeObligations && (
        <div>
          <dt>{s.lastService}</dt>
          <dd>{last ? showDate(last, tenant) : s.never}</dd>
        </div>
      )}
    </dl>
  )
}

function AuditTab(props: {
  assetId: string
  tenant?: Fmt
  label: (key: string) => string
  show: (key: string, v: Json | undefined) => string
  known: Record<string, string>
  onTags: (m: Record<string, string>) => void
}) {
  const { assetId, onTags, known } = props
  const [rows, setRows] = useState<History[]>()
  const [more, setMore] = useState<ReturnType<typeof moreCursor>>()
  const [error, setError] = useState(false)
  const [busy, setBusy] = useState(false)

  const fetchPage = (after?: ReturnType<typeof moreCursor>) => supabase.rpc('asset_history', { p_asset_id: assetId, p_limit: PAGE + 1, ...after })

  async function apply(after: ReturnType<typeof moreCursor>, { data, error }: Awaited<ReturnType<typeof fetchPage>>) {
    setBusy(false)
    setError(!!error)
    const page = data ?? []
    setRows((r) => [...(after ? (r ?? []) : []), ...page.slice(0, PAGE)])
    setMore(moreCursor(page))
    // Parent changes show as tags.
    const ids = [...new Set(page.flatMap((x) => [obj(x.old_data).parent_asset_id, obj(x.new_data).parent_asset_id]))].filter((v): v is string => typeof v === 'string' && !known[v])
    if (ids.length) {
      const { data: found } = await supabase.from('asset_view').select('id, tag').in('id', ids)
      onTags(Object.fromEntries((found ?? []).map((a) => [a.id, a.tag])))
    }
  }

  useEffect(() => {
    let live = true
    void fetchPage().then((res) => (live ? apply(undefined, res) : undefined))
    return () => {
      live = false
    }
    // Once per asset (the tab is keyed by it).
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [assetId])

  if (rows === undefined) return <p className="muted" role="status">{d.loading}</p>
  const when = (iso: string) => showDateTime(iso, props.tenant)
  return (
    <div className="stack detail">
      {error && (
        <p className="login-error" role="alert">
          {h.error}
        </p>
      )}
      <section className="card history">
        {rows.length === 0 && <p className="muted">{h.none}</p>}
        <ol>
          {rows.map((r) => (
            <li key={r.id}>
              <div>
                <b>{historyTitle(r)}</b>
                <span className="muted">
                  {' · '}
                  {r.actor_type === 'system' ? h.system : r.actor_name || h.formerMember}
                  {' · '}
                  <time dateTime={r.occurred_at}>{when(r.occurred_at)}</time>
                </span>
              </div>
              <ul>
                {changes(r, props.label, props.show).map((c, i) => (
                  <li key={i}>
                    <span className="muted">{c.field}: </span>
                    {c.hidden ? <Hidden /> : `${c.from} → ${c.to}`}
                  </li>
                ))}
              </ul>
            </li>
          ))}
        </ol>
      </section>
      {more && (
        <div className="page-head">
          <button className="btn" type="button" disabled={busy} onClick={() => {
              setBusy(true)
              void fetchPage(more).then((res) => apply(more, res))
            }}>
            {h.more}
          </button>
        </div>
      )}
    </div>
  )
}

function Row({ k, children }: { k: string; children: ReactNode }) {
  return (
    <>
      <dt>{k}</dt>
      <dd>{children}</dd>
    </>
  )
}

function Hidden() {
  return <span className="tag">{d.hidden}</span>
}
