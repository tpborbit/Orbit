// Planner events: repeats fall on the right days, and dragging an iPad event only moves it.
import 'fake-indexeddb/auto'
import { describe, expect, it, vi } from 'vitest'
const saved: Array<Record<string, unknown>> = []
vi.mock('./device', () => ({ saveDeviceEvent: async (e: Record<string, unknown>) => (saved.push(e), 'x'), deviceCalendarsAvailable: () => false }))
vi.stubGlobal('localStorage', { getItem: () => null, setItem: () => {} })
const { ORBIT, expandOwn, savePlannerEvent } = await import('./events')

const ev = (start: Date, repeat: string) =>
  ({ id: 'e', title: 'Rounds', start: start.getTime(), end: start.getTime() + 3600_000, allDay: false, color: '', notes: '', repeat, createdAt: '', updatedAt: '' }) as never
const days = (list: Array<{ start: number }>) => list.map((x) => new Date(x.start)).map((d) => `${d.getFullYear()}-${d.getMonth() + 1}-${d.getDate()}`)

describe('repeating events', () => {
  it('the 31st of every month: only months that have one', () => {
    const out = expandOwn([ev(new Date(2026, 0, 31, 9), 'monthly')], new Date(2026, 0, 1).getTime(), new Date(2026, 7, 1).getTime())
    expect(days(out)).toEqual(['2026-1-31', '2026-3-31', '2026-5-31', '2026-7-31'])
  })
  it('a monthly event is still there years later', () => {
    for (const y of [2027, 2029, 2036]) {
      const out = expandOwn([ev(new Date(2024, 2, 5, 9), 'monthly')], new Date(y, 5, 1).getTime(), new Date(y, 6, 1).getTime())
      expect(days(out)).toEqual([`${y}-6-5`])
    }
  })
  it('29 February comes back in leap years', () => {
    const out = expandOwn([ev(new Date(2024, 1, 29, 9), 'yearly')], new Date(2024, 0, 1).getTime(), new Date(2033, 0, 1).getTime())
    expect(days(out)).toEqual(['2024-2-29', '2028-2-29', '2032-2-29'])
  })
})

it('dragging an iPad calendar event says nothing about its alerts, place, link or repeat', async () => {
  const start = Date.now()
  await savePlannerEvent(
    {
      id: 'dev:x:1',
      title: 'Clinic',
      start,
      end: start + 1,
      allDay: false,
      color: '',
      notes: 'n',
      createdAt: '',
      updatedAt: '',
      ext: { provider: 'device', eventId: 'x', calendarId: 'c', calendarName: '', editable: true, recurring: false },
    },
    ORBIT,
    1,
  )
  const sent = JSON.parse(JSON.stringify(saved[0]))
  expect(sent).toMatchObject({ id: 'x', title: 'Clinic', start, occurrence: 1 })
  for (const k of ['alerts', 'repeat', 'location', 'url']) expect(sent).not.toHaveProperty(k)
})
