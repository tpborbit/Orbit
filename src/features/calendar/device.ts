/* The calendars already set up on this iPad / Android device (iCloud, Google, Samsung, work
 * Exchange / Microsoft 365 accounts…), read and edited through the operating system.
 * Only in the apps; the website has no access to device calendars. */
import { OrbitNative, isNativeApp, type DeviceCalendar, type DeviceEvent, type DeviceEventInput } from '../../native'

export type { DeviceCalendar, DeviceEvent, DeviceEventInput }
export type CalendarAccess = 'granted' | 'denied' | 'prompt'

/** test hook (development builds only): a fake device calendar */
interface CalendarMock {
  status: CalendarAccess
  calendars: DeviceCalendar[]
  events: DeviceEvent[]
}
const mock = (): CalendarMock | null => (import.meta.env.DEV ? ((window as unknown as { __orbitCalendarMock?: CalendarMock }).__orbitCalendarMock ?? null) : null)

export const deviceCalendarsAvailable = () => isNativeApp || !!mock()

export async function calendarAccess(ask = false): Promise<CalendarAccess> {
  const m = mock()
  if (m) {
    if (ask && m.status === 'prompt') m.status = 'granted'
    return m.status
  }
  if (!isNativeApp) return 'denied'
  const { status } = await OrbitNative.calendarAccess({ ask })
  return status === 'granted' ? 'granted' : status === 'prompt' ? 'prompt' : 'denied'
}

export async function listCalendars(): Promise<DeviceCalendar[]> {
  const m = mock()
  if (m) return m.calendars.map((c) => ({ ...c }))
  return (await OrbitNative.calendars()).calendars
}

export async function listEvents(from: number, to: number, calendarIds: string[]): Promise<DeviceEvent[]> {
  if (!calendarIds.length) return []
  const m = mock()
  if (m) {
    const span = (e: DeviceEvent) => (e.allDay && e.startDay && e.endDay ? [new Date(e.startDay + 'T00:00').getTime(), new Date(e.endDay + 'T00:00').getTime()] : [e.start, e.end])
    return m.events.filter((e) => calendarIds.includes(e.calendarId) && span(e)[0] < to && span(e)[1] > from).map((e) => ({ ...e }))
  }
  return (await OrbitNative.calendarEvents({ from, to, calendarIds })).events
}

export async function saveDeviceEvent(e: DeviceEventInput): Promise<string> {
  const m = mock()
  if (m) {
    const cal = m.calendars.find((c) => c.id === e.calendarId)
    const row: DeviceEvent = { id: e.id || `m${Date.now()}`, calendarId: e.calendarId, title: e.title, notes: e.notes, allDay: e.allDay, start: e.start, end: e.end, startDay: e.startDay, endDay: e.endDay, recurring: false, writable: cal?.writable ?? true }
    m.events = [...m.events.filter((x) => x.id !== row.id), row]
    return row.id
  }
  return (await OrbitNative.saveCalendarEvent(e)).id
}

export async function deleteDeviceEvent(id: string): Promise<void> {
  const m = mock()
  if (m) {
    m.events = m.events.filter((x) => x.id !== id)
    return
  }
  await OrbitNative.deleteCalendarEvent({ id })
}
