import type { FocusSession, Goal, Habit, HabitLog, Project, Task } from '../db/types'
import { fromDateKey, toDateKey } from './util'
import { addDays, differenceInCalendarDays } from 'date-fns'

/* ------------------------------ Task views ---------------------------- */

export type TaskView = 'inbox' | 'today' | 'upcoming' | 'all' | 'overdue' | 'completed' | 'project'

const isOpen = (t: Task) => t.status === 'todo' || t.status === 'in_progress'

/** True when a task is scheduled (time block) on the given local date. */
export const scheduledOn = (t: Task, date: string) =>
  t.scheduledStart !== undefined && toDateKey(t.scheduledStart) === date

export function filterTasks(tasks: Task[], view: TaskView, today = toDateKey(), projectId?: string) {
  switch (view) {
    case 'inbox':
      return tasks.filter((t) => isOpen(t) && !t.projectId && !t.dueDate && t.scheduledStart === undefined)
    case 'today':
      return tasks.filter(
        (t) => isOpen(t) && ((t.dueDate !== undefined && t.dueDate <= today) || scheduledOn(t, today)),
      )
    case 'upcoming':
      return tasks.filter((t) => isOpen(t) && t.dueDate !== undefined && t.dueDate > today)
    case 'overdue':
      return tasks.filter((t) => isOpen(t) && t.dueDate !== undefined && t.dueDate < today)
    case 'completed':
      return tasks.filter((t) => t.status === 'done')
    case 'project':
      return tasks.filter((t) => t.projectId === projectId && t.status !== 'cancelled')
    case 'all':
    default:
      return tasks.filter((t) => t.status !== 'cancelled')
  }
}

const PRIORITY_RANK = { high: 0, medium: 1, low: 2, none: 3 } as const

export function sortTasks(tasks: Task[], by: 'due' | 'priority' | 'created' | 'title') {
  const arr = [...tasks]
  arr.sort((a, b) => {
    if (by === 'priority') return PRIORITY_RANK[a.priority] - PRIORITY_RANK[b.priority] || cmpDue(a, b)
    if (by === 'created') return b.createdAt.localeCompare(a.createdAt)
    if (by === 'title') return a.title.localeCompare(b.title)
    return cmpDue(a, b) || PRIORITY_RANK[a.priority] - PRIORITY_RANK[b.priority]
  })
  return arr
}

function cmpDue(a: Task, b: Task) {
  const da = a.dueDate ? a.dueDate + (a.dueTime ?? '99:99') : '9999'
  const dbb = b.dueDate ? b.dueDate + (b.dueTime ?? '99:99') : '9999'
  return da.localeCompare(dbb)
}

/* ------------------------- Time tracking ------------------------------ */

/**
 * Actual minutes on a task = focus-session time linked to it + manually logged minutes.
 * Derived on read, so a session can never be counted twice.
 */
export function actualMinutes(task: Task, sessions: FocusSession[]) {
  const ms = sessions.filter((s) => s.taskId === task.id && s.mode === 'focus').reduce((a, s) => a + s.elapsedMs, 0)
  return ms / 60000 + (task.manualMinutes || 0)
}

/* --------------------------- Project progress ------------------------- */

export interface Progress {
  done: number
  total: number
  /** 0..1, or null when there is nothing to measure */
  ratio: number | null
}

/** Project progress = completed tasks / (all tasks except cancelled). */
export function projectProgress(projectId: string, tasks: Task[]): Progress {
  const relevant = tasks.filter((t) => t.projectId === projectId && t.status !== 'cancelled')
  const done = relevant.filter((t) => t.status === 'done').length
  return { done, total: relevant.length, ratio: relevant.length ? done / relevant.length : null }
}

export function milestoneProgress(p: Project): Progress {
  const done = p.milestones.filter((m) => m.done).length
  return { done, total: p.milestones.length, ratio: p.milestones.length ? done / p.milestones.length : null }
}

/**
 * Goal progress:
 * - numeric goal: current / target (capped at 1)
 * - projects goal: unweighted average of linked projects' task completion
 *   (projects without tasks are ignored); null if nothing is measurable.
 */
export function goalProgress(goal: Goal, tasks: Task[]): number | null {
  if (goal.measure.kind === 'numeric') {
    if (goal.measure.target <= 0) return null
    return Math.min(1, Math.max(0, goal.measure.current / goal.measure.target))
  }
  const ratios = goal.projectIds.map((id) => projectProgress(id, tasks).ratio).filter((r): r is number => r !== null)
  if (!ratios.length) return null
  return ratios.reduce((a, b) => a + b, 0) / ratios.length
}

/* ------------------------------- Analytics ---------------------------- */

export interface Range {
  from: string // inclusive yyyy-MM-dd
  to: string // inclusive
}

export const inRange = (date: string | undefined, r: Range) => !!date && date >= r.from && date <= r.to

export function rangeDays(r: Range) {
  const start = fromDateKey(r.from)
  const n = differenceInCalendarDays(fromDateKey(r.to), start) + 1
  return Array.from({ length: Math.max(0, n) }, (_, i) => toDateKey(addDays(start, i)))
}

export function analytics(input: {
  tasks: Task[]
  sessions: FocusSession[]
  habits: Habit[]
  habitLogs: HabitLog[]
  range: Range
}) {
  const { tasks, sessions, habits, habitLogs, range } = input
  const days = rangeDays(range)

  const completed = tasks.filter((t) => t.status === 'done' && t.completedAt && inRange(toDateKey(new Date(t.completedAt)), range))

  // Completion rate: of tasks DUE inside the range (not cancelled), how many are done.
  const dueInRange = tasks.filter((t) => t.status !== 'cancelled' && inRange(t.dueDate, range))
  const dueDone = dueInRange.filter((t) => t.status === 'done')
  const completionRate = dueInRange.length ? dueDone.length / dueInRange.length : null

  const focus = sessions.filter((s) => s.mode === 'focus' && inRange(s.date, range))
  const focusMinutes = focus.reduce((a, s) => a + s.elapsedMs, 0) / 60000
  const sessionsCompleted = focus.filter((s) => s.status === 'completed').length

  const perDay = days.map((d) => ({
    date: d,
    focusMinutes: Math.round(focus.filter((s) => s.date === d).reduce((a, s) => a + s.elapsedMs, 0) / 60000),
    tasksCompleted: completed.filter((t) => toDateKey(new Date(t.completedAt!)) === d).length,
  }))

  // Habit consistency: check-ins / (active habits × days in range), counting a habit only from its creation date.
  const activeHabits = habits.filter((h) => !h.archived)
  let expected = 0
  let done = 0
  const perHabit = activeHabits.map((h) => {
    const created = toDateKey(new Date(h.createdAt))
    const hDays = days.filter((d) => d >= created)
    const logs = habitLogs.filter((l) => l.habitId === h.id && hDays.includes(l.date)).length
    expected += hDays.length
    done += logs
    return { habit: h, done: logs, expected: hDays.length, ratio: hDays.length ? logs / hDays.length : null }
  })
  const habitConsistency = expected ? done / expected : null

  // Estimate vs actual for tasks completed in range that have an estimate.
  const estVsActual = completed
    .filter((t) => (t.estimateMinutes ?? 0) > 0)
    .map((t) => ({ task: t, estimate: t.estimateMinutes!, actual: Math.round(actualMinutes(t, sessions)) }))

  return {
    days,
    completedCount: completed.length,
    completionRate,
    dueCount: dueInRange.length,
    dueDoneCount: dueDone.length,
    focusMinutes,
    sessionsCompleted,
    sessionsTotal: focus.length,
    perDay,
    perHabit,
    habitConsistency,
    estVsActual,
  }
}
