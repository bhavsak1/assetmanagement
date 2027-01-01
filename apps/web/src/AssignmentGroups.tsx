// Story 12.2: the Assignment groups tab under Settings (docs/data-model-goal12.md §4.1).
import { useEffect, useState, type FormEvent } from 'react'
import { t } from './i18n'
import { supabase } from './supabase'
import type { Database, Tables } from './types/database'

type Group = Pick<Tables<'assignment_group'>, 'id' | 'name' | 'is_active'>
// A null name is someone who has left the company.
type Member = Omit<Database['public']['Functions']['assignment_group_people']['Returns'][number], 'display_name'> & { display_name: string | null }
type Person = Database['public']['Functions']['ticket_people']['Returns'][number]
type Data = { groups: Group[]; members: Member[]; people: Person[]; ruleGroups: string[]; defaultGroup: string | null; failed: boolean }

const g = t.settings.groups

async function load(canManage: boolean): Promise<Data> {
  const [groups, members, people, rules, setting] = await Promise.all([
    supabase.from('assignment_group').select('id, name, is_active').is('deleted_at', null).order('name'),
    supabase.rpc('assignment_group_people'),
    canManage ? supabase.rpc('ticket_people') : { data: [], error: null },
    supabase.from('ticket_rule').select('assignment_group_id').eq('is_active', true).is('deleted_at', null),
    supabase.from('ticket_setting').select('default_group_id'),
  ])
  return {
    groups: groups.data ?? [],
    members: members.data ?? [],
    people: people.data ?? [],
    // Only for the hint under Active, so a failed read does not close the tab: the database refuses the save anyway.
    ruleGroups: (rules.data ?? []).map((x) => x.assignment_group_id),
    defaultGroup: setting.data?.[0]?.default_group_id ?? null,
    failed: !!(groups.error ?? members.error ?? people.error),
  }
}

function saveError(error: { code?: string; message?: string }): string {
  if (error.code === '42501') return g.errors.noPermission
  if (error.code === '23505' && error.message?.includes('assignment_group_name_uq')) return g.errors.duplicate
  if (error.code === '23503' && error.message?.includes('uses this group')) return g.errors.inUse
  return g.errors.generic
}

// 12.7: a group that an active rule or the default uses stays active. Undefined: nothing uses it.
function inUse(id: string, d: Data): string | undefined {
  const n = d.ruleGroups.filter((x) => x === id).length
  const isDefault = d.defaultGroup === id
  if (!n) return isDefault ? g.inUse.default : undefined
  return g.inUse[n === 1 ? (isDefault ? 'oneDefault' : 'one') : isDefault ? 'manyDefault' : 'many'].replace('{n}', String(n))
}

export function AssignmentGroupsTab({ canManage }: { canManage: boolean }) {
  const [data, setData] = useState<Data>()
  const [selected, setSelected] = useState<string>() // a group id, or 'new'
  const [saved, setSaved] = useState(false)

  useEffect(() => {
    let live = true
    void load(canManage).then((d) => live && setData(d))
    return () => {
      live = false
    }
  }, [canManage])

  if (!data) return null
  if (data.failed)
    return (
      <p className="login-error" role="alert">
        {g.errors.load}
      </p>
    )
  const current = selected === 'new' ? undefined : (data.groups.find((x) => x.id === selected) ?? data.groups[0])
  const select = (id: string) => {
    setSelected(id)
    setSaved(false)
  }

  return (
    <div className="split">
      <div className="card tree" role="group" aria-label={t.settings.tabs.groups}>
        {data.groups.length === 0 && <p className="muted">{g.none}</p>}
        {data.groups.map((row) => {
          const n = data.members.filter((m) => m.assignment_group_id === row.id).length
          return (
            <button key={row.id} type="button" className={`li${row.id === current?.id ? ' on' : ''}`} aria-current={row.id === current?.id} onClick={() => select(row.id)}>
              {row.name}
              {!row.is_active && <span className="tag">{g.inactive}</span>}
              <span className="node-count">{(n === 1 ? g.person : g.people).replace('{n}', String(n))}</span>
            </button>
          )
        })}
        {canManage && (
          <button className="btn block" type="button" onClick={() => select('new')}>
            {g.add}
          </button>
        )}
      </div>
      <div className="stack">
        {(current ?? selected === 'new') && (
          <GroupForm
            // Remount on another group only: after a save the form already holds the saved values.
            key={current?.id ?? 'new'}
            group={current}
            members={data.members.filter((m) => m.assignment_group_id === current?.id)}
            people={data.people}
            inUse={current && inUse(current.id, data)}
            canManage={canManage}
            saved={saved}
            onEdit={() => setSaved(false)}
            onSaved={async (id) => {
              setData(await load(canManage))
              setSelected(id)
              setSaved(true)
            }}
          />
        )}
      </div>
    </div>
  )
}

function GroupForm({
  group,
  members,
  people,
  inUse,
  canManage,
  saved,
  onEdit,
  onSaved,
}: {
  group?: Group
  members: Member[]
  people: Person[]
  inUse?: string
  canManage: boolean
  saved: boolean
  onEdit: () => void
  onSaved: (id: string) => Promise<void>
}) {
  const withRole = (role: string) => members.filter((m) => m.role === role).map((m) => m.user_id)
  const [form, setForm] = useState({
    name: group?.name ?? '',
    active: group?.is_active ?? true,
    lead: withRole('lead')[0] ?? '',
    backup: withRole('backup')[0] ?? '',
    members: withRole('member'),
  })
  const [pick, setPick] = useState('')
  const [error, setError] = useState<string>()
  const [saving, setSaving] = useState(false)
  const edit = (change: Partial<typeof form>) => {
    setForm({ ...form, ...change })
    setError(undefined)
    onEdit()
  }

  // People already in the group stay named even if they can no longer work on tickets.
  const nameOf = (id: string) => (people.find((p) => p.user_id === id) ?? members.find((m) => m.user_id === id))?.display_name ?? g.left
  const taken = [form.lead, form.backup, ...form.members]
  const free = people.filter((p) => !taken.includes(p.user_id))

  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    const name = form.name.trim()
    if (!name) return setError(g.errors.name)
    setError(undefined)
    setSaving(true)
    const { data, error } = await supabase.rpc('save_assignment_group', {
      p_id: group?.id,
      p_name: name,
      p_is_active: form.active,
      p_lead: form.lead || undefined,
      p_backup: form.backup || undefined,
      p_members: form.members,
    })
    if (error) setError(saveError(error))
    else await onSaved(data)
    setSaving(false)
  }

  const role = (key: 'lead' | 'backup') => (
    <label className="field">
      {g[key]}
      <select name={key} value={form[key]} disabled={!canManage} aria-describedby={`${key}-hint`} onChange={(e) => edit({ [key]: e.target.value })}>
        {form[key] && <option value={form[key]}>{nameOf(form[key])}</option>}
        <option value="">{g[key === 'lead' ? 'noLead' : 'noBackup']}</option>
        {free.map((p) => (
          <option key={p.user_id} value={p.user_id}>
            {p.display_name}
          </option>
        ))}
      </select>
      <span id={`${key}-hint`} className="muted hint">
        {g[key === 'lead' ? 'leadHint' : 'backupHint']}
      </span>
    </label>
  )

  return (
    <form className="card" aria-labelledby="group-title" onSubmit={(e) => void submit(e)} noValidate>
      <h2 id="group-title">{group?.name ?? g.add}</h2>
      <label className="field">
        {g.name}
        <input name="name" value={form.name} required maxLength={80} disabled={!canManage} onChange={(e) => edit({ name: e.target.value })} />
      </label>
      <div className="form-grid">
        {role('lead')}
        {role('backup')}
      </div>
      <div className="legend" id="group-members">
        {g.members}
      </div>
      {form.members.length === 0 && <p className="muted">{g.noMembers}</p>}
      <ul className="set-list" aria-labelledby="group-members">
        {form.members.map((id) => (
          <li key={id}>
            {nameOf(id)}
            {canManage && (
              <span className="actions">
                <button className="btn" type="button" aria-label={`${g.remove} ${nameOf(id)}`} onClick={() => edit({ members: form.members.filter((x) => x !== id) })}>
                  {g.remove}
                </button>
              </span>
            )}
          </li>
        ))}
      </ul>
      {canManage && (
        <>
          <div className="actions-row">
            <label className="field inline">
              {g.addMember}
              <select name="pick" value={pick} onChange={(e) => setPick(e.target.value)}>
                <option value="">{g.choose}</option>
                {free.map((p) => (
                  <option key={p.user_id} value={p.user_id}>
                    {p.display_name}
                  </option>
                ))}
              </select>
            </label>
            <button
              className="btn"
              type="button"
              disabled={!free.some((p) => p.user_id === pick)}
              onClick={() => {
                edit({ members: [...form.members, pick] })
                setPick('')
              }}
            >
              {g.addButton}
            </button>
          </div>
          <p className="muted hint">{g.peopleHint}</p>
        </>
      )}
      <label className="check">
        <input name="active" type="checkbox" checked={form.active} disabled={!canManage || !!inUse} aria-describedby="group-active-hint" onChange={(e) => edit({ active: e.target.checked })} />
        {g.active}
      </label>
      <p className="muted hint" id="group-active-hint">
        {inUse ?? g.activeHint}
      </p>
      {canManage && (
        <div className="page-head">
          <div className="spacer" />
          {saved && (
            <span className="save-ok" role="status">
              ✓ {g.saved}
            </span>
          )}
          {error && (
            <span className="login-error save-error" role="alert">
              {error}
            </span>
          )}
          <button className="btn btn-main" type="submit" disabled={saving}>
            {saving ? t.settings.saving : g.save}
          </button>
        </div>
      )}
    </form>
  )
}
