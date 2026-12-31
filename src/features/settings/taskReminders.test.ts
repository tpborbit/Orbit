import { describe, expect, it } from 'vitest'
import type { Task } from '../../db/types'
import { taskReminderPlan } from './taskReminders'

const t = (p: Partial<Task>) => ({ id: p.title, title: 'x', status: 'todo', tags: [], ...p }) as Task

describe('task reminders', () => {
  it('takes open timed tasks still to come, soonest first, never exams', () => {
    const now = new Date(2027, 0, 1, 12, 0)
    const plan = taskReminderPlan(
      [
        t({ title: 'later', dueDate: '2027-01-02', dueTime: '09:00' }),
        t({ title: 'soon', dueDate: '2027-01-01', dueTime: '13:30' }),
        t({ title: 'past', dueDate: '2027-01-01', dueTime: '11:00' }),
        t({ title: 'done', dueDate: '2027-01-02', dueTime: '10:00', status: 'done' }),
        t({ title: 'exam', dueDate: '2027-01-02', dueTime: '10:00', tags: ['exam'] }),
        t({ title: 'no time', dueDate: '2027-01-02' }),
      ],
      now,
    )
    expect(plan.map((p) => p.title)).toEqual(['soon', 'later'])
    expect(plan[0].body).toBe('Due now · 13:30')
  })
})
