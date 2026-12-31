/* Settings › Reminders: a notification when a task with a time is due (Shell/ShellTaskReminder.swift), on Android. */
import type { Task } from '../../db/types'
import { OrbitNative, isAndroidApp } from '../../native'
import { fromDateKey } from '../../lib/util'

const KEY = 'orbit-task-reminders'
export const taskRemindersOn = () => localStorage.getItem(KEY) !== '0'
export const setTaskRemindersOn = (on: boolean) => localStorage.setItem(KEY, on ? '1' : '0')

/** the open tasks still to come that have a date and a time, soonest first (not exams) */
export function taskReminderPlan(tasks: Task[], now: Date, limit = 40) {
  const out: Array<{ at: number; title: string; body: string }> = []
  for (const t of tasks) {
    if (t.status === 'done' || t.tags?.includes('exam') || !t.dueDate || !t.dueTime) continue
    const [h, m] = t.dueTime.split(':').map(Number)
    if (!Number.isFinite(h) || !Number.isFinite(m)) continue
    const at = fromDateKey(t.dueDate)
    at.setHours(h, m, 0, 0)
    if (at <= now) continue
    out.push({ at: at.getTime(), title: t.title || 'Task', body: `Due now · ${t.dueTime}` })
  }
  return out.sort((a, b) => a.at - b.at).slice(0, limit)
}

let last = ''
export async function scheduleTaskReminders(tasks: Task[]) {
  if (!isAndroidApp) return
  const plan = taskRemindersOn() ? taskReminderPlan(tasks, new Date()) : []
  const key = JSON.stringify(plan)
  if (key === last) return
  last = key
  await OrbitNative.taskReminders({ at: plan.map((p) => p.at), titles: plan.map((p) => p.title), bodies: plan.map((p) => p.body) }).catch(() => (last = ''))
}
