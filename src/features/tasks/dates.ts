/* Days as the iPad writes them (ShellDates.friendly). */
import { addDays, format, isSameYear, startOfWeek } from 'date-fns'
import { fromDateKey, toDateKey } from '../../lib/util'

export function friendlyDay(key: string, now = new Date()): string {
  if (!key) return ''
  if (key === toDateKey(now)) return 'Today'
  if (key === toDateKey(addDays(now, 1))) return 'Tomorrow'
  if (key === toDateKey(addDays(now, -1))) return 'Yesterday'
  const d = fromDateKey(key)
  return format(d, isSameYear(d, now) ? 'EEE d MMM' : 'd MMM yyyy')
}

/** Monday of this week, as the iPad counts */
export const weekStartKey = (now = new Date()) => toDateKey(startOfWeek(now, { weekStartsOn: 1 }))

/** focus minutes per day */
export function focusByDay(sessions: Array<{ mode: string; date: string; elapsedMs: number }>): Map<string, number> {
  const m = new Map<string, number>()
  for (const s of sessions) if (s.mode === 'focus') m.set(s.date, (m.get(s.date) ?? 0) + s.elapsedMs)
  return m
}

/** days in a row with focus, up to today (a day not studied yet doesn't break it) */
export function studyStreak(by: Map<string, number>, now = new Date()): number {
  let d = now
  if (!by.get(toDateKey(d))) d = addDays(d, -1)
  let n = 0
  while (by.get(toDateKey(d))) {
    n++
    d = addDays(d, -1)
  }
  return n
}
