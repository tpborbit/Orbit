// Tasks repeating on chosen weekdays: ticking one makes the next.
import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it } from 'vitest'
import { db } from './db'
import { createTask, setTaskDone } from './repo'
import type { Recurrence } from './types'

const next = async (dueDate: string, recurrence: Recurrence) => {
  const t = await createTask({ title: 'gym', dueDate, recurrence })
  await setTaskDone(t.id, true)
  return (await db.tasks.filter((x) => x.recurringFromId === t.id).first())!
}

describe('repeat on weekdays', () => {
  beforeEach(() => db.tasks.clear())
  const monThu: Recurrence = { freq: 'weekly', interval: 1, days: [1, 4] }

  it('goes to the next chosen day and keeps the days', async () => {
    // 21 Dec 2026 is a Monday
    expect(await next('2026-12-21', monThu)).toMatchObject({ dueDate: '2026-12-24', recurrence: monThu })
    expect((await next('2026-12-24', monThu)).dueDate).toBe('2026-12-28')
    expect((await next('2026-12-26', monThu)).dueDate).toBe('2026-12-28')
  })
  it('Sunday ends the week, and "every 2 weeks" skips one', async () => {
    expect((await next('2026-12-26', { freq: 'weekly', interval: 1, days: [0, 6] })).dueDate).toBe('2026-12-27')
    expect((await next('2026-12-24', { ...monThu, interval: 2 })).dueDate).toBe('2027-01-04')
  })
  it('without days it repeats as before', async () => {
    expect((await next('2026-12-21', { freq: 'weekly', interval: 1 })).dueDate).toBe('2026-12-28')
    expect((await next('2026-12-21', { freq: 'weekly', interval: 1, days: [] })).dueDate).toBe('2026-12-28')
  })
})
