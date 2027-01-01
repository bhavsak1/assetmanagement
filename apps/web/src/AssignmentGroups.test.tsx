// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { SettingsPage } from './Settings'
import { t } from './i18n'

const db = vi.hoisted(() => ({ groups: [] as unknown[], people: [] as unknown[], rules: [] as unknown[], setting: [] as unknown[], save: vi.fn() }))

vi.mock('./supabase', () => {
  const chain = (table: string) => {
    const q: Record<string, unknown> = {}
    for (const m of ['select', 'eq', 'is', 'order']) q[m] = () => q
    q.then = (resolve: (v: unknown) => void) => resolve({ data: ({ assignment_group: db.groups, ticket_rule: db.rules, ticket_setting: db.setting } as Record<string, unknown[]>)[table] ?? [], error: null })
    return q
  }
  const rpc = (name: string, args: unknown) =>
    Promise.resolve(
      name === 'save_assignment_group'
        ? db.save(args)
        : { data: name === 'assignment_group_people' ? db.people : name === 'ticket_people' ? pool : null, error: null },
    )
  const pool = ['Asha', 'Meera', 'Ravi', 'Sunil'].map((n) => ({ user_id: n.toLowerCase(), display_name: n }))
  return { supabase: { from: chain, rpc } }
})

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
const g = t.settings.groups
let root: Root
let container: HTMLDivElement

beforeEach(() => {
  container = document.createElement('div')
  document.body.append(container)
  root = createRoot(container)
  db.groups = [{ id: 'g1', name: 'Pune mechanical', is_active: true }, { id: 'g2', name: 'Stores', is_active: false }]
  db.people = [
    { assignment_group_id: 'g1', user_id: 'asha', role: 'lead', display_name: 'Asha' },
    { assignment_group_id: 'g1', user_id: 'meera', role: 'backup', display_name: 'Meera' },
    { assignment_group_id: 'g1', user_id: 'gone', role: 'member', display_name: null },
  ]
  db.rules = []
  db.setting = []
  db.save.mockReset().mockReturnValue({ data: 'g1', error: null })
})
afterEach(() => {
  act(() => root.unmount())
  container.remove()
})

// As a Planner (no tenant settings): the groups tab opens by itself.
const render = (canManageGroups: boolean) =>
  act(async () => root.render(<SettingsPage tenantId="ta" canView={false} canManage={false} canViewGroups canManageGroups={canManageGroups} />))
const field = <T extends Element>(name: string) => container.querySelector<T>(`[name="${name}"]`)!
const button = (text: string) => [...container.querySelectorAll('button')].find((b) => b.textContent === text)
const options = (name: string) => [...field<HTMLSelectElement>(name).options].map((o) => o.textContent)
const choose = (name: string, value: string) =>
  act(async () => {
    field<HTMLSelectElement>(name).value = value
    field(name).dispatchEvent(new Event('change', { bubbles: true }))
  })
const save = () => act(async () => container.querySelector('form')!.requestSubmit())

test('view only: group shown, nothing to change', async () => {
  await render(false)
  expect(container.textContent).not.toContain(t.settings.noAccess)
  expect(container.textContent).toContain('3 people')
  expect(field<HTMLSelectElement>('lead').selectedOptions[0]!.textContent).toBe('Asha')
  expect([...container.querySelectorAll<HTMLInputElement>('input, select')].every((x) => x.disabled)).toBe(true)
  for (const b of [g.add, g.remove, g.addButton, g.save]) expect(button(b)).toBeUndefined()
})

test('manage: a person has one role; save sends the whole group', async () => {
  await render(true)
  expect(container.textContent).toContain(g.left)
  expect(options('lead')).toEqual(['Asha', g.noLead, 'Ravi', 'Sunil'])
  await choose('pick', 'ravi')
  await act(async () => button(g.addButton)!.click())
  expect(options('backup')).toEqual(['Meera', g.noBackup, 'Sunil'])
  await choose('backup', '')
  await save()
  expect(db.save).toHaveBeenCalledWith({ p_id: 'g1', p_name: 'Pune mechanical', p_is_active: true, p_lead: 'asha', p_backup: undefined, p_members: ['gone', 'ravi'] })
  expect(container.querySelector('[role="status"]')?.textContent).toContain(g.saved)
  // An edit makes the message stale.
  await choose('backup', 'sunil')
  expect(container.querySelector('[role="status"]')).toBeNull()
})

test('a new group needs a name; a used name is explained', async () => {
  await render(true)
  await act(async () => button(g.add)!.click())
  expect(field<HTMLInputElement>('name').value).toBe('')
  await save()
  expect(db.save).not.toHaveBeenCalled()
  expect(container.querySelector('[role="alert"]')?.textContent).toBe(g.errors.name)
  await act(async () => {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(field('name'), 'stores')
    field('name').dispatchEvent(new Event('input', { bubbles: true }))
  })
  db.save.mockReturnValue({ data: null, error: { code: '23505', message: 'duplicate key value violates unique constraint "assignment_group_name_uq"' } })
  await save()
  expect(container.querySelector('[role="alert"]')?.textContent).toBe(g.errors.duplicate)
})

test('a group that a rule or the default uses cannot be switched off', async () => {
  db.rules = [{ assignment_group_id: 'g1' }, { assignment_group_id: 'g1' }]
  db.setting = [{ default_group_id: 'g1' }]
  await render(true)
  expect(field<HTMLInputElement>('active').disabled).toBe(true)
  expect(container.textContent).toContain('2 ticket rules and the default use this group')
  await act(async () => [...container.querySelectorAll('button')].find((b) => b.textContent!.startsWith('Stores'))!.click())
  expect(field<HTMLInputElement>('active').disabled).toBe(false)
  expect(container.textContent).toContain(g.activeHint)
  // A rule made meanwhile by someone else: the database refuses, and the form says why.
  db.save.mockReturnValue({ data: null, error: { code: '23503', message: 'a ticket rule or the default uses this group' } })
  await save()
  expect(container.querySelector('[role="alert"]')?.textContent).toBe(g.errors.inUse)
})
