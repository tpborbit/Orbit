// All-day events stay on their calendar day when the device's time zone changes.
import 'fake-indexeddb/auto'
import { afterAll, beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('./device', () => ({ saveDeviceEvent: async () => 'x', deviceCalendarsAvailable: () => false }))
vi.stubGlobal('localStorage', { getItem: () => null, setItem: () => {} })
const { db } = await import('../../db/db')
const events = await import('./events')

const was = process.env.TZ
const zone = (z: string) => (process.env.TZ = z)
afterAll(() => {
  process.env.TZ = was
})
beforeEach(() => db.events.clear())

const allDay = (repeat?: 'weekly') => ({ id: 'e', title: 'Exam', start: new Date(2026, 2, 10).getTime(), end: new Date(2026, 2, 11).getTime(), allDay: true, color: '', notes: '', repeat, createdAt: '', updatedAt: '' })
const day = (ms: number) => new Date(ms).toLocaleString('sv-SE')
/** what the Planner shows on that day, here */
const on = async (d: number) => (await events.ownEvents(new Date(2026, 2, d).getTime(), new Date(2026, 2, d + 1).getTime())).map((e) => [day(e.start), day(e.end)])
const march = (d: number) => [[`2026-03-${d} 00:00:00`, `2026-03-${d + 1} 00:00:00`]]

describe('an all-day event', () => {
  for (const [from, to] of [['Asia/Bangkok', 'America/New_York'], ['America/New_York', 'Asia/Bangkok'], ['Pacific/Kiritimati', 'Pacific/Pago_Pago'], ['Pacific/Pago_Pago', 'Pacific/Kiritimati']]) {
    it(`saved in ${from} is on the same day in ${to}`, async () => {
      zone(from)
      await events.savePlannerEvent(allDay())
      zone(to)
      expect(await on(10)).toEqual(march(10))
      expect(await on(9)).toEqual([])
      expect(await on(11)).toEqual([])
    })
  }

  it('repeating: every time on the same weekday, and saving one repeat elsewhere keeps the days', async () => {
    zone('Asia/Bangkok')
    await events.savePlannerEvent(allDay('weekly'))
    zone('America/New_York')
    expect(await on(17)).toEqual(march(17))
    const [second] = await events.ownEvents(new Date(2026, 2, 17).getTime(), new Date(2026, 2, 18).getTime())
    await events.savePlannerEvent({ ...second, title: 'Exam 2' })
    zone('Europe/London')
    expect(await on(10)).toEqual(march(10))
    expect((await on(31))[0]).toEqual(['2026-03-31 00:00:00', '2026-04-01 00:00:00'])
  })

  it('saved before the days were kept: as before', async () => {
    zone('Asia/Bangkok')
    await db.events.put(allDay())
    zone('America/New_York')
    expect((await on(9))[0][0]).toBe('2026-03-09 13:00:00')
  })

  it('moved by an older Orbit, which leaves the days as they were: the new times count', async () => {
    zone('Asia/Bangkok')
    await events.savePlannerEvent(allDay())
    await db.events.update('e', { start: new Date(2026, 2, 12).getTime(), end: new Date(2026, 2, 13).getTime() })
    expect(await on(12)).toEqual(march(12))
    expect(await on(10)).toEqual([])
  })

  it('made timed: the days are dropped', async () => {
    zone('Asia/Bangkok')
    await events.savePlannerEvent(allDay())
    await events.savePlannerEvent({ ...(await db.events.get('e'))!, allDay: false })
    const e = (await db.events.get('e'))!
    for (const k of ['startDay', 'endDay', 'daysFor']) expect(e).not.toHaveProperty(k)
  })
})
