/* The daily study reminder (iPad: ShellStudyReminder): at the chosen time, "12 flashcards and 2 page reviews to study
 * today", only on days with something due, set for the week ahead whenever cards or tasks change. Android only: the
 * website can't ring when it's closed. */
import { addDays } from 'date-fns'
import { create } from 'zustand'
import type { Flashcard, Task } from '../../db/types'
import { OrbitNative, isAndroidApp } from '../../native'
import { toDateKey } from '../../lib/util'
import { neverStudied } from './pace'
import { cardsInfo } from './summary'

const KEY = 'orbit-study-reminder'
const stored = () => {
  try {
    const v = localStorage.getItem(KEY)
    return v === null ? null : Number(v)
  } catch {
    return null
  }
}
export const useReminder = create<{ minute: number | null }>(() => ({ minute: stored() }))
export function setReminder(minute: number | null) {
  if (minute === null) localStorage.removeItem(KEY)
  else localStorage.setItem(KEY, String(minute))
  useReminder.setState({ minute })
}
export const REMINDER_TIMES = [8, 12, 17, 19, 20, 21].map((h) => h * 60)
export const reminderText = (m: number) => new Date(2020, 0, 1, Math.floor(m / 60), m % 60).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })

/** the next week's reminders */
export function reminderPlan(cards: Flashcard[], tasks: Task[], minute: number, perDay: Record<string, number> = {}, now = new Date()) {
  const decks = cardsInfo(cards, tasks, now, perDay).decks
  const reviews = cards.filter((c) => !neverStudied(c)).map((c) => c.due)
  const newNow = decks.reduce((n, d) => n + d.newToday, 0)
  const newLater = decks.reduce((n, d) => n + Math.min(d.perDay, d.waiting), 0)
  const out: Array<{ at: number; title: string; body: string }> = []
  for (let i = 0; i < 7; i++) {
    const day = addDays(now, i)
    const at = new Date(day.getFullYear(), day.getMonth(), day.getDate(), Math.floor(minute / 60), minute % 60)
    if (at <= now) continue
    const key = toDateKey(day)
    const n = reviews.filter((d) => d <= key).length + (i === 0 ? newNow : newLater)
    const pages = tasks.filter((t) => (t.tags ?? []).includes('review') && t.status !== 'done' && t.dueDate && t.dueDate <= key).length
    const parts = [n ? `${n} flashcard${n === 1 ? '' : 's'}` : '', pages ? `${pages} page review${pages === 1 ? '' : 's'}` : ''].filter(Boolean)
    if (parts.length) out.push({ at: at.getTime(), title: 'Time to study', body: `${parts.join(' and ')} to study today` })
  }
  return out
}

let last = ''
export function scheduleReminders(cards: Flashcard[], tasks: Task[], minute: number | null, perDay: Record<string, number>) {
  if (!isAndroidApp) return
  const items = minute === null ? [] : reminderPlan(cards, tasks, minute, perDay)
  const sig = JSON.stringify(items)
  if (sig === last) return
  last = sig
  void OrbitNative.studyReminder({ items }).catch(() => {})
}
