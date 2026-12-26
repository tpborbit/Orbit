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
  return [{ id: ORBIT, label: 'Samut', color: '#0a84ff' }, ...shownCalendars().filter((c) => c.writable).map((c) => ({ id: c.id, label: c.account ? `${c.title} · ${c.account}` : c.title, color: c.color }))]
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
  const own = useLiveQuery(() => ownEvents(from, to), [from, to]) ?? []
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

/** `keep`: what this event doesn't say about place, link, repeat and alerts stays as the calendar has it */
const deviceInput = (e: PlannerEvent, calendarId: string, id?: string, occurrence?: number, keep = false) => ({
  id,
  calendarId,
  title: e.title,
  notes: e.notes,
  allDay: e.allDay,
  start: e.start,
  end: e.end,
  startDay: e.allDay ? toDateKey(e.start) : undefined,
  endDay: e.allDay ? toDateKey(e.end) : undefined,
  location: e.location ?? (keep ? undefined : ''),
  url: e.url ?? (keep ? undefined : ''),
  repeat: e.repeat ?? (keep ? undefined : ''),
  repeatUntil: e.repeatUntil ?? (keep ? undefined : ''),
  alerts: e.alerts ?? (keep ? undefined : []),
  occurrence,
})

/** save to one of the iPad's calendars (a change to a repeating one changes this repeat and the later ones) */
export async function saveToDevice(e: PlannerEvent, calendarId: string, eventId?: string, occurrence?: number) {
  await saveDeviceEvent(deviceInput(e, calendarId, eventId, occurrence))
  return refreshCalendars()
}

const DAY = 86_400_000

/* All-day events belong to calendar days, not to moments: start and end are local midnight where they were saved,
 * which is another day in another time zone. So the days are saved too, and start and end worked out from them. */

/** (two hours on: a day that began or ended an hour off midnight, at a clock change, is still the right one) */
const dayOf = (ms: number) => toDateKey(ms + 2 * 3_600_000)

/** an Orbit event as it is saved: an all-day one with its days */
export function withDays(e: CalendarEvent): CalendarEvent {
  const { startDay: _s, endDay: _e, daysFor: _f, ...rest } = e
  if (!e.allDay) return rest
  const startDay = dayOf(e.start)
  let endDay = dayOf(e.end)
  if (endDay <= startDay) {
    const next = fromDateKey(startDay)
    next.setDate(next.getDate() + 1)
    endDay = toDateKey(next)
  }
  return { ...rest, startDay, endDay, daysFor: `${e.start}|${e.end}` }
}

/** a saved event as it is shown here: an all-day one on its own days, whatever the time zone */
export function onItsDays(e: CalendarEvent): CalendarEvent {
  if (!e.allDay || !e.startDay || !e.endDay || e.daysFor !== `${e.start}|${e.end}`) return e
  const start = fromDateKey(e.startDay).getTime()
  const end = fromDateKey(e.endDay).getTime()
  return { ...e, start, end, daysFor: `${start}|${end}` }
}

/** Orbit's own events (every repeat) that overlap [from, to) */
export async function ownEvents(from: number, to: number): Promise<CalendarEvent[]> {
  // (the stored times of an all-day event can be a day off here: look a little wider, expandOwn then keeps to the range)
  const rows = await db.events.where('start').below(to + 2 * DAY).filter((e) => e.end > from - 2 * DAY || !!e.repeat).toArray()
  return expandOwn(rows.map(onItsDays), from, to)
}

/** a repeating event of Orbit's own: each time it happens between from and to (ids: base id, or id@start) */
export function expandOwn(list: CalendarEvent[], from: number, to: number): CalendarEvent[] {
  const out: CalendarEvent[] = []
  for (const e of list) {
    if (!e.repeat) {
      if (e.start < to && e.end > from) out.push(e)
      continue
    }
    const len = e.end - e.start
    const until = e.repeatUntil ? fromDateKey(e.repeatUntil).getTime() + DAY : Infinity
    const base = new Date(e.start)
    const at = (n: number): number => {
      const d = new Date(base)
      switch (e.repeat) {
        case 'daily': d.setDate(d.getDate() + n); break
        case 'weekly': d.setDate(d.getDate() + 7 * n); break
        case 'biweekly': d.setDate(d.getDate() + 14 * n); break
        case 'monthly': d.setMonth(d.getMonth() + n); break
        case 'yearly': d.setFullYear(d.getFullYear() + n); break
        default: d.setDate(d.getDate() + n)
      }
      return d.getTime()
    }
    const period = e.repeat === 'weekly' ? 7 : e.repeat === 'biweekly' ? 14 : e.repeat === 'monthly' ? 31 : e.repeat === 'yearly' ? 366 : 1
    let n = Math.max(0, Math.floor((from - len - e.start) / (period * DAY)) - 2)
    for (let guard = 0; guard < 800; guard++, n++) {
      const s = at(n)
      // a month (or year) without that day: not this time, as in the iPad's calendar (the 31st landed on the 1st to 3rd)
      if ((e.repeat === 'monthly' || e.repeat === 'yearly') && new Date(s).getDate() !== base.getDate()) continue
      if (s >= to || s >= until) break
      if (e.repeat === 'weekdays' && (new Date(s).getDay() === 0 || new Date(s).getDay() === 6)) continue
      if (s + len <= from) continue
      out.push(s === e.start ? e : { ...e, id: `${e.id}@${s}`, start: s, end: s + len })
    }
  }
  return out
}

/** save an event where it belongs (`target` only matters for a new event) */
export async function savePlannerEvent(e: PlannerEvent, target: string = ORBIT, occurrence?: number) {
  const { ext, ...own } = e
  if (ext) {
    // (dragged in the day, it said nothing of its alerts or repeat: they used to be wiped from the calendar)
    await saveDeviceEvent(deviceInput(e, ext.calendarId, ext.eventId, occurrence, true))
    return refreshCalendars()
  }
  if (target !== ORBIT) {
    await saveDeviceEvent(deviceInput(e, target))
    return refreshCalendars()
  }
  // one repeat of a repeating event: the whole series moves by the same amount
  if (own.id.includes('@')) {
    const [bid, occ] = own.id.split('@')
    const stored = await db.events.get(bid)
    if (stored) {
      const b = onItsDays(stored)
      const start = b.start + (own.start - Number(occ))
      await db.events.put(withDays({ ...b, ...own, id: bid, start, end: start + (own.end - own.start), createdAt: b.createdAt, updatedAt: nowIso() }))
      return
    }
  }
  await db.events.put(withDays({ ...own, updatedAt: nowIso() }))
}

export async function deletePlannerEvent(e: PlannerEvent) {
  if (e.ext) {
    await deleteDeviceEvent(e.ext.eventId)
    return refreshCalendars()
  }
  await db.events.delete(e.id.split('@')[0])
}

/** dragged to a new time in the Day view */
export async function movePlannerEvent(e: PlannerEvent, start: number, end: number) {
  await savePlannerEvent({ ...e, start, end })
}
