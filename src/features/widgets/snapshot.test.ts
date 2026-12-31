import { describe, expect, it } from 'vitest'
import { DEFAULT_SETTINGS } from '../../db/repo'
import type { FocusSession, OrbitDocument, Task } from '../../db/types'
import { widgetSnapshot, type SnapshotInput } from './snapshot'

const task = (p: Partial<Task>) => ({ id: p.title, status: 'todo', tags: [], subtasks: [], priority: 'medium', ...p }) as Task
const base: SnapshotInput = {
  now: new Date(2027, 0, 1, 12, 0), // a Friday
  look: { paper: true, night: false, accent: '#000000', accentDark: '#ffffff', tabs: [] },
  tasks: [],
  events: [],
  cards: [],
  docs: [],
  sessions: [],
  projects: [],
  settings: DEFAULT_SETTINGS,
  timer: { mode: 'focus', status: 'idle', plannedMs: 0, accumulatedMs: 0, segmentStartedAt: null, startedAt: null, sessionId: null, focusCount: 0 },
  noLimit: false,
}

describe('widget snapshot', () => {
  it('keeps the week of open tasks and what was ticked off today', () => {
    const s = widgetSnapshot({
      ...base,
      tasks: [
        task({ title: 'today', dueDate: '2027-01-01' }),
        task({ title: 'far', dueDate: '2027-03-01' }),
        task({ title: 'ticked', status: 'done', completedAt: new Date(2027, 0, 1, 9).toISOString() }),
        task({ title: 'old', status: 'done', completedAt: new Date(2026, 11, 1).toISOString() }),
      ],
    })
    expect(s.tasks.map((t) => t.title).sort()).toEqual(['ticked', 'today'])
  })
  it('adds up focus, leaves locked and planner notebooks out, and writes a running timer by its start', () => {
    const s = widgetSnapshot({
      ...base,
      sessions: [
        { id: 'a', mode: 'focus', date: '2027-01-01', elapsedMs: 25 * 60_000, startedAt: 1, subject: 'Anatomy' } as unknown as FocusSession,
        { id: 'b', mode: 'short', date: '2027-01-01', elapsedMs: 5 * 60_000, startedAt: 2 } as unknown as FocusSession,
      ],
      docs: [
        { id: 'l', title: 'locked', locked: true, updatedAt: '2027', pages: [] },
        { id: 'p', title: 'planner', isPlanner: true, updatedAt: '2027', pages: [] },
        { id: 'n', title: 'notes', updatedAt: '2026', lastPageId: 'p2', pages: [{ id: 'p1' }, { id: 'p2' }] },
      ] as unknown as OrbitDocument[],
      timer: { ...base.timer, status: 'running', plannedMs: 1_500_000, accumulatedMs: 60_000, segmentStartedAt: 1_000_000 },
    })
    expect(s.minutes['2027-01-01']).toBe(25)
    expect(s.subjects).toEqual([{ name: 'Anatomy', minutes: 25 }])
    expect(s.docs).toEqual([{ id: 'n', title: 'notes', updated: '2026', page: 2, pages: 2 }])
    expect(s.focus.since).toBe(940_000)
    expect(s.focus.before).toBe(0)
    expect(s.subjectsWeek).toBe('2026-12-28')
  })
})
