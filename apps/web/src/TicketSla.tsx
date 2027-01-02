// Story 12.10: the SLA tab under Settings (docs/assetly-screens.html, SLA). The switch for automatic tickets is on
// the Ticket rules tab (L32). The database sets the targets on each ticket; this screen only edits the hours.
import { useEffect, useState, type FormEvent } from 'react'
import { t } from './i18n'
import { supabase } from './supabase'

const s = t.settings.sla
// The defaults of ticket_setting, when the company has no row yet.
const SLA_DEFAULTS = { respond_breakdown_hours: 4, respond_planned_hours: 24, respond_request_hours: 24, fix_high_hours: 24, fix_medium_hours: 72, fix_low_hours: 168 }
type Key = keyof typeof SLA_DEFAULTS
const keys = Object.keys(SLA_DEFAULTS) as Key[]
const MAX_HOURS = 2160
const wholeHours = (v: string) => /^\d{1,4}$/.test(v) && Number(v) >= 1 && Number(v) <= MAX_HOURS

export function TicketSlaTab({ canManage }: { canManage: boolean }) {
  const [hours, setHours] = useState<Record<Key, string>>()
  const [error, setError] = useState<string>()
  const [saved, setSaved] = useState(false)
  const [saving, setSaving] = useState(false)

  useEffect(() => {
    let live = true
    void supabase
      .from('ticket_setting')
      .select('respond_breakdown_hours, respond_planned_hours, respond_request_hours, fix_high_hours, fix_medium_hours, fix_low_hours')
      .then(({ data, error }) => {
        if (!live) return
        if (error) return setError(s.errors.load)
        const row = data?.[0] ?? SLA_DEFAULTS
        setHours(Object.fromEntries(keys.map((k) => [k, String(row[k])])) as Record<Key, string>)
      })
    return () => {
      live = false
    }
  }, [])

  async function submit(e: FormEvent) {
    e.preventDefault()
    if (!hours || saving) return
    setSaved(false)
    if (!keys.every((k) => wholeHours(hours[k]))) return setError(s.errors.hours)
    setError(undefined)
    setSaving(true)
    const { error } = await supabase.rpc('save_ticket_sla', {
      p_respond_breakdown: Number(hours.respond_breakdown_hours),
      p_respond_planned: Number(hours.respond_planned_hours),
      p_respond_request: Number(hours.respond_request_hours),
      p_fix_high: Number(hours.fix_high_hours),
      p_fix_medium: Number(hours.fix_medium_hours),
      p_fix_low: Number(hours.fix_low_hours),
    })
    setSaving(false)
    if (error) setError(error.code === '42501' ? s.errors.noPermission : error.code === '23514' ? s.errors.hours : s.errors.failed)
    else setSaved(true)
  }

  const alert = error && (
    <p className="login-error" role="alert">
      {error}
    </p>
  )
  if (!hours) return alert || null
  const field = (key: Key, label: string) => (
    <label className="field">
      {label}
      <span className="hours">
        <input
          type="number"
          name={key}
          min={1}
          max={MAX_HOURS}
          step={1}
          inputMode="numeric"
          value={hours[key]}
          aria-invalid={(error === s.errors.hours && !wholeHours(hours[key])) || undefined}
          onChange={(e) => {
            setHours({ ...hours, [key]: e.target.value })
            setSaved(false)
            setError(undefined)
          }}
        />{' '}
        {s.hours}
      </span>
    </label>
  )
  const types = t.tickets.types
  return (
    <form className="stack narrow sla" onSubmit={(e) => void submit(e)} noValidate>
      <fieldset className="card" disabled={!canManage}>
        <h2>{s.respond}</h2>
        <p className="muted hint">{s.respondHint}</p>
        <div className="three">
          {field('respond_breakdown_hours', types.breakdown)}
          {field('respond_planned_hours', types.planned)}
          {field('respond_request_hours', types.request)}
        </div>
      </fieldset>
      <fieldset className="card" disabled={!canManage}>
        <h2>{s.fix}</h2>
        <p className="muted hint">{s.fixHint}</p>
        <div className="three">
          {field('fix_high_hours', s.high)}
          {field('fix_medium_hours', s.medium)}
          {field('fix_low_hours', s.low)}
        </div>
        <p className="muted hint">{s.plannedHint}</p>
      </fieldset>
      <p className="muted hint">{s.clockHint}</p>
      {alert}
      {canManage && (
        <div className="page-head">
          <div className="spacer" />
          {saved && (
            <span className="save-ok" role="status">
              ✓ {s.saved}
            </span>
          )}
          <button className="btn btn-main" type="submit" disabled={saving}>
            {saving ? t.settings.saving : s.save}
          </button>
        </div>
      )}
    </form>
  )
}
