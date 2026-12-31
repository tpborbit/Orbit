/* Android: tell the phone what to remind of, as the iPad does (Swift ShellTaskReminder) — open tasks with a date and
 * a time still to come (not exams), and the alerts of Samut's own events (the phone's calendars alert by themselves). */
import { liveQuery } from 'dexie'
import { format } from 'date-fns'
import { db } from '../../db/db'
import type { CalendarEvent, Task } from '../../db/types'
import { fromDateKey } from '../../lib/util'
import { ownEvents } from '../calendar/events'

export interface Reminder {
  id: string
  at: number
  title: string
  body: string
  path: string
}

const KEY = 'orbit-task-reminders'
const CHANGED = 'orbit:reminders-changed'
const TASK_LIMIT = 40
const DAY = 86_400_000

/** Settings › Reminders (on unless switched off; nothing comes until notifications are allowed) */
export const taskRemindersOn = () => localStorage.getItem(KEY) !== 'off'
export function setTaskReminders(on: boolean) {
  localStorage.setItem(KEY, on ? 'on' : 'off')
  window.dispatchEvent(new CustomEvent(CHANGED, { detail: { ask: on } }))
}

export function taskReminders(tasks: Task[], now: number): Reminder[] {
  return tasks
    .flatMap((t) => {
      if (t.status === 'done' || t.status === 'cancelled' || t.tags?.includes('exam') || !t.dueDate || !/^\d{1,2}:\d{2}/.test(t.dueTime ?? '')) return []
      const [h, m] = t.dueTime!.split(':').map(Number)
      const day = fromDateKey(t.dueDate)
      day.setHours(h!, m, 0, 0)
      const at = day.getTime()
      return at > now ? [{ id: `task-${t.id}`, at, title: t.title || 'Task', body: `Due now · ${t.dueTime}`, path: '/tasks' }] : []
    })
    .sort((a, b) => a.at - b.at)
    .slice(0, TASK_LIMIT)
}

export function eventReminders(events: CalendarEvent[], now: number): Reminder[] {
  return events
    .flatMap((e) =>
      (e.alerts ?? []).map((minutes) => ({
        id: `event-${e.id}-${e.start}-${minutes}`,
        at: e.start - minutes * 60_000,
        title: e.title || 'Event',
        body: e.allDay ? format(e.start, 'EEE d MMM') : `${format(e.start, 'EEE d MMM, HH:mm')}${e.location ? ` · ${e.location}` : ''}`,
        path: '/planner',
      })),
    )
    .filter((r) => r.at > now)
    .sort((a, b) => a.at - b.at)
    .slice(0, 20)
}

/** keep the phone's alarms in step with the tasks and events; returns how to stop */
export function watchReminders(send: (list: Reminder[], ask: boolean) => void) {
  let tasks: Task[] = []
  let events: CalendarEvent[] = []
  let seen: Set<string> | null = null
  let timer = 0
  let asked = false
  const push = (ask: boolean) => {
    window.clearTimeout(timer)
    asked ||= ask
    timer = window.setTimeout(() => {
      const now = Date.now()
      const list = [...(taskRemindersOn() ? taskReminders(tasks, now) : []), ...eventReminders(events, now)].sort((a, b) => a.at - b.at)
      send(list, asked)
      asked = false
    }, 600)
  }
  // asked for notifications only when something new to be reminded of appears, not on the first look
  const look = () => {
    const now = Date.now()
    const next = new Set([...(taskRemindersOn() ? taskReminders(tasks, now) : []), ...eventReminders(events, now)].map((r) => `${r.id}|${r.at}`))
    const fresh = !!seen && [...next].some((k) => !seen!.has(k))
    seen = next
    push(fresh)
  }
  const a = liveQuery(() => db.tasks.toArray()).subscribe((x) => ((tasks = x), look()))
  const b = liveQuery(() => ownEvents(Date.now() - DAY, Date.now() + 60 * DAY)).subscribe((x) => ((events = x), look()))
  const changed = (e: Event) => push(!!(e as CustomEvent<{ ask?: boolean }>).detail?.ask)
  window.addEventListener(CHANGED, changed)
  return () => {
    window.clearTimeout(timer)
    a.unsubscribe()
    b.unsubscribe()
    window.removeEventListener(CHANGED, changed)
  }
}
