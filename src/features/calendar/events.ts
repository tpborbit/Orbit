/* Planner events from every source in one list:
 *  - Orbit's own events (IndexedDB, synced through Orbit's cloud)
 *  - the device's calendars (iPad / Android app), shown and edited in place
 * Each device keeps its own choice of calendars (they differ per device), so external events are
 * never copied into Orbit's synced data — they're read live from where they belong. */
import { useEffect, useState } from 'react'
import { create } from 'zustand'
import { useLiveQuery } from 'dexie-react-hooks'
import { db } from '../../db/db'
import type { CalendarEvent } from '../../db/types'
import { fromDateKey, nowIso, toDateKey } from '../../lib/util'
import { calendarAccess, deleteDeviceEvent, deviceCalendarsAvailable, listCalendars, listEvents, saveDeviceEvent, type CalendarAccess, type DeviceCalendar } from './device'

export interface ExternalRef {
  provider: 'device'
  eventId: string
  calendarId: string
  calendarName: string
  /** false for read-only calendars and for repeating events (edit those in the calendar app) */
  editable: boolean
  recurring: boolean
}
export type PlannerEvent = CalendarEvent & { ext?: ExternalRef }

/** where a new event goes: Orbit's own calendar, or a device calendar id */
export const ORBIT = 'orbit'

interface Prefs {
  connected: boolean
  /** accounts (emails) switched on; a device can have many, so all start off */
  accounts: string[]
  /** device calendars the person switched off (new calendars show up by default) */
  hidden: string[]
  /** default calendar for new events */
  target: string
}
const KEY = 'orbit-device-calendars'
function loadPrefs(): Prefs {
  try {
    return { connected: false, accounts: [], hidden: [], target: ORBIT, ...(JSON.parse(localStorage.getItem(KEY) ?? '{}') as Partial<Prefs>) }
  } catch {
    return { connected: false, accounts: [], hidden: [], target: ORBIT }
  }
}

interface CalState extends Prefs {
  access: CalendarAccess | null
  calendars: DeviceCalendar[]
  /** bumped after every change so open views reload external events */
  version: number
}
export const useCalendars = create<CalState>(() => ({ ...loadPrefs(), access: null, calendars: [], version: 0 }))

function savePrefs(patch: Partial<Prefs>) {
  useCalendars.setState(patch)
  const { connected, accounts, hidden, target } = useCalendars.getState()
  try {
    localStorage.setItem(KEY, JSON.stringify({ connected, accounts, hidden, target }))
  } catch {
    /* ignore */
  }
}

export const refreshCalendars = () => useCalendars.setState((s) => ({ version: s.version + 1 }))

/** (re)load the device's calendars; turns the connection off if access was taken away */
export async function loadCalendars() {
  if (!deviceCalendarsAvailable() || !useCalendars.getState().connected) return
  const access = await calendarAccess(false).catch(() => 'denied' as const)
  useCalendars.setState({ access })
  if (access !== 'granted') return useCalendars.setState({ calendars: [] })
  const calendars = await listCalendars().catch(() => [])
  useCalendars.setState({ calendars })
  refreshCalendars()
}

/** Settings → Calendars → Connect: asks the device for permission */
export async function connectDeviceCalendars(): Promise<CalendarAccess> {
  const access = await calendarAccess(true)
  useCalendars.setState({ access })
  if (access === 'granted') {
    savePrefs({ connected: true })
    await loadCalendars()
  }
  return access
}

export function disconnectDeviceCalendars() {
  savePrefs({ connected: false, target: ORBIT })
  useCalendars.setState({ calendars: [] })
  refreshCalendars()
}

export function setCalendarShown(id: string, shown: boolean) {
  const hidden = new Set(useCalendars.getState().hidden)
  if (shown) hidden.delete(id)
  else hidden.add(id)
  savePrefs({ hidden: [...hidden] })
  refreshCalendars()
}

/** the account a calendar belongs to (its email, or "This device") */
export const accountOf = (c: Pick<DeviceCalendar, 'account'>) => c.account || 'This device'

export function setAccountShown(account: string, shown: boolean) {
  const accounts = new Set(useCalendars.getState().accounts)
  if (shown) accounts.add(account)
  else accounts.delete(account)
  savePrefs({ accounts: [...accounts] })
  refreshCalendars()
}

export const setDefaultCalendar = (target: string) => savePrefs({ target })

/** device calendars that appear in the Planner */
export function shownCalendars(s: Pick<CalState, 'connected' | 'calendars' | 'hidden' | 'accounts'> = useCalendars.getState()) {
  return s.connected ? s.calendars.filter((c) => s.accounts.includes(accountOf(c)) && !s.hidden.includes(c.id)) : []
}
/** calendars a new event can be saved to (Orbit first) */
export function writableTargets(): { id: string; label: string; color: string }[] {
  return [{ id: ORBIT, label: 'Orbit', color: '#0a84ff' }, ...shownCalendars().filter((c) => c.writable).map((c) => ({ id: c.id, label: c.account ? `${c.title} · ${c.account}` : c.title, color: c.color }))]
}

let started = false
function startWatching() {
  if (started) return
  started = true
  void loadCalendars()
  // events may have changed in the calendar app while Orbit was in the background
  document.addEventListener('visibilitychange', () => document.visibilityState === 'visible' && void loadCalendars())
}

/** Orbit's events plus the shown device calendars' events that overlap [from, to) */
export function usePlannerEvents(from: number, to: number): PlannerEvent[] {
  const own = useLiveQuery(() => db.events.where('start').below(to).filter((e) => e.end > from).toArray(), [from, to]) ?? []
  const connected = useCalendars((s) => s.connected)
  const calendars = useCalendars((s) => s.calendars)
  const hidden = useCalendars((s) => s.hidden)
  const accounts = useCalendars((s) => s.accounts)
  const version = useCalendars((s) => s.version)
  const [ext, setExt] = useState<PlannerEvent[]>([])
  useEffect(() => {
    if (connected) startWatching()
  }, [connected])
  useEffect(() => {
    let live = true
    const shown = shownCalendars({ connected, calendars, hidden, accounts })
    if (!shown.length) return
    const byId = new Map(shown.map((c) => [c.id, c]))
    void listEvents(from, to, [...byId.keys()])
      .then((rows) => {
        if (!live) return
        setExt(
          rows.map((r) => {
            const cal = byId.get(r.calendarId)
            const start = r.allDay && r.startDay ? fromDateKey(r.startDay).getTime() : r.start
            const end = r.allDay && r.endDay ? fromDateKey(r.endDay).getTime() : r.end
            return {
              id: `dev:${r.id}:${r.start}`,
              title: r.title || '(No title)',
              start,
              end: Math.max(end, start + (r.allDay ? 86_400_000 : 0)),
              allDay: r.allDay,
              color: cal?.color ?? '#8e8e93',
              notes: r.notes,
              createdAt: '',
              updatedAt: '',
              ext: { provider: 'device', eventId: r.id, calendarId: r.calendarId, calendarName: cal?.title ?? '', editable: r.writable && !r.recurring, recurring: r.recurring },
            }
          }),
        )
      })
      .catch(() => live && setExt([]))
    return () => {
      live = false
    }
  }, [from, to, connected, calendars, hidden, accounts, version])
  // nothing connected / all calendars hidden: only Orbit's events (stale external rows are ignored)
  return shownCalendars({ connected, calendars, hidden, accounts }).length ? [...own, ...ext] : own
}

const deviceInput = (e: PlannerEvent, calendarId: string, id?: string) => ({
  id,
  calendarId,
  title: e.title,
  notes: e.notes,
  allDay: e.allDay,
  start: e.start,
  end: e.end,
  startDay: e.allDay ? toDateKey(e.start) : undefined,
  endDay: e.allDay ? toDateKey(e.end) : undefined,
})

/** save an event where it belongs (`target` only matters for a new event) */
export async function savePlannerEvent(e: PlannerEvent, target: string = ORBIT) {
  const { ext, ...own } = e
  if (ext) {
    await saveDeviceEvent(deviceInput(e, ext.calendarId, ext.eventId))
    return refreshCalendars()
  }
  if (target !== ORBIT) {
    await saveDeviceEvent(deviceInput(e, target))
    return refreshCalendars()
  }
  await db.events.put({ ...own, updatedAt: nowIso() })
}

export async function deletePlannerEvent(e: PlannerEvent) {
  if (e.ext) {
    await deleteDeviceEvent(e.ext.eventId)
    return refreshCalendars()
  }
  await db.events.delete(e.id)
}

/** dragged to a new time in the Day view */
export async function movePlannerEvent(e: PlannerEvent, start: number, end: number) {
  await savePlannerEvent({ ...e, start, end })
}
