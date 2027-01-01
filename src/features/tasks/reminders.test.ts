import { describe, expect, it } from 'vitest'
import type { CalendarEvent, Task } from '../../db/types'
import { eventReminders, taskReminders } from './reminders'

const now = new Date(2027, 0, 1, 12, 0).getTime()
const task = (id: string, patch: Partial<Task>) => ({ id, title: id, status: 'todo', tags: [], dueDate: '2027-01-01', dueTime: '14:00', ...patch }) as Task

describe('reminders', () => {
  it('are for open tasks with a time still to come, not exams, soonest first', () => {
    const list = taskReminders(
      [task('later', { dueDate: '2027-01-02' }), task('soon', {}), task('past', { dueTime: '09:00' }), task('done', { status: 'done' }), task('exam', { tags: ['exam'] }), task('untimed', { dueTime: undefined })],
      now,
    )
    expect(list.map((r) => r.title)).toEqual(['soon', 'later'])
    expect(list[0]!.body).toBe('Due now · 14:00')
  })
  it('come before an event by its alerts', () => {
    const e = { id: 'e', title: 'Lecture', start: now + 3_600_000, end: now + 7_200_000, allDay: false, alerts: [15, 120] } as CalendarEvent
    expect(eventReminders([e], now).map((r) => r.at)).toEqual([e.start - 15 * 60_000])
  })
})
