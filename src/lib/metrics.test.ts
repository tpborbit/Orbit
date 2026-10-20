import { describe, expect, it } from 'vitest'
import { actualMinutes, analytics, filterTasks, goalProgress, projectProgress } from './metrics'
import type { FocusSession, Goal, Task } from '../db/types'

const t = (p: Partial<Task>): Task => ({
  id: Math.random().toString(36).slice(2),
  title: 't',
  description: '',
  status: 'todo',
  priority: 'none',
  manualMinutes: 0,
  tags: [],
  subtasks: [],
  createdAt: '2026-10-01T00:00:00.000Z',
  updatedAt: '2026-10-01T00:00:00.000Z',
  ...p,
})

const today = '2026-10-20'

describe('task views', () => {
  const tasks = [
    t({ id: 'inbox' }),
    t({ id: 'today', dueDate: today }),
    t({ id: 'overdue', dueDate: '2026-10-18' }),
    t({ id: 'future', dueDate: '2026-10-25' }),
    t({ id: 'done', dueDate: today, status: 'done' }),
    t({ id: 'proj', projectId: 'p1' }),
  ]
  const ids = (v: Parameters<typeof filterTasks>[1]) => filterTasks(tasks, v, today, 'p1').map((x) => x.id)
  it('inbox has no date/project', () => expect(ids('inbox')).toEqual(['inbox']))
  it('today includes overdue open tasks', () => expect(ids('today').sort()).toEqual(['overdue', 'today']))
  it('upcoming is strictly future', () => expect(ids('upcoming')).toEqual(['future']))
  it('overdue', () => expect(ids('overdue')).toEqual(['overdue']))
  it('completed', () => expect(ids('completed')).toEqual(['done']))
  it('project', () => expect(ids('project')).toEqual(['proj']))
})

describe('progress', () => {
  it('project progress uses real tasks and ignores cancelled', () => {
    const tasks = [t({ projectId: 'p', status: 'done' }), t({ projectId: 'p' }), t({ projectId: 'p', status: 'cancelled' }), t({ projectId: 'x', status: 'done' })]
    expect(projectProgress('p', tasks)).toEqual({ done: 1, total: 2, ratio: 0.5 })
    expect(projectProgress('empty', tasks).ratio).toBeNull()
  })
  it('goal progress averages measurable projects only', () => {
    const tasks = [t({ projectId: 'a', status: 'done' }), t({ projectId: 'b' })]
    const g: Goal = { id: 'g', title: '', description: '', projectIds: ['a', 'b', 'c'], measure: { kind: 'projects' }, archived: false, createdAt: '', updatedAt: '' }
    expect(goalProgress(g, tasks)).toBe(0.5)
    expect(goalProgress({ ...g, projectIds: ['c'] }, tasks)).toBeNull()
    expect(goalProgress({ ...g, measure: { kind: 'numeric', unit: 'x', target: 4, current: 3 } }, tasks)).toBe(0.75)
  })
})

describe('time tracking', () => {
  it('derives actual time from sessions + manual minutes without double counting', () => {
    const task = t({ id: 'k', manualMinutes: 10 })
    const s = (p: Partial<FocusSession>): FocusSession => ({ id: Math.random() + '', mode: 'focus', plannedMs: 0, startedAt: 0, endedAt: 0, elapsedMs: 25 * 60000, status: 'completed', date: today, taskId: 'k', ...p })
    expect(actualMinutes(task, [s({}), s({ mode: 'short_break' }), s({ taskId: 'other' })])).toBe(35)
  })
})

describe('analytics', () => {
  it('computes completion rate from tasks due in range', () => {
    const tasks = [t({ dueDate: today, status: 'done', completedAt: '2026-10-20T10:00:00' }), t({ dueDate: today }), t({ dueDate: '2026-09-01', status: 'done', completedAt: '2026-09-01T10:00:00' })]
    const a = analytics({ tasks, sessions: [], habits: [], habitLogs: [], range: { from: '2026-10-14', to: today } })
    expect(a.completionRate).toBe(0.5)
    expect(a.completedCount).toBe(1)
    expect(a.days.length).toBe(7)
    expect(a.habitConsistency).toBeNull()
  })
})
