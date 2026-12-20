/**
 * Study plan: spaced reviews of notebook pages, and exams with a countdown.
 *
 * Both are ordinary tasks, so they sync, show in Today's plan and Tasks, and can be changed like any task:
 *  - a review: tags ['review'], documentId + pageId, reviewStep (0…4). Ticking it off adds the next review
 *    after 1 → 3 → 7 → 14 → 30 days (repo.setTaskDone).
 *  - an exam: tags ['exam'], high priority, a due date. Today's "Exams" card counts down to it.
 */
import { addDays } from 'date-fns'
import { db } from '../../db/db'
import { createTask, REVIEW_DAYS } from '../../db/repo'
import type { Task } from '../../db/types'
import { toDateKey } from '../../lib/util'
import { parseTaskEntry } from '../tasks/quickEntry'

export { REVIEW_DAYS }

/** "Review this page later": the first review tomorrow. A page already waiting for a review isn't added twice. */
export async function scheduleReview(documentId: string, pageId: string): Promise<{ task: Task; added: boolean } | null> {
  const doc = await db.documents.get(documentId)
  if (!doc) return null
  const open = await db.tasks.filter((t) => t.reviewStep !== undefined && t.documentId === documentId && t.pageId === pageId && t.status !== 'done' && t.status !== 'cancelled').first()
  if (open) return { task: open, added: false }
  const n = doc.pages.findIndex((p) => p.id === pageId)
  const title = `Review ${doc.title}${n >= 0 ? ` · page ${n + 1}` : ''}`
  const task = await createTask({ title, dueDate: toDateKey(addDays(new Date(), REVIEW_DAYS[0])), documentId, pageId, reviewStep: 0, tags: ['review'], priority: 'medium' })
  return { task, added: true }
}

/** an exam typed as "Pharmacology 15 jan" (dates as in quick entry, Thai too); with no date: in two weeks */
export async function addExam(text: string): Promise<Task | null> {
  const q = parseTaskEntry(text)
  if (!q.title.trim()) return null
  return createTask({ title: q.title.trim(), dueDate: q.dueDate ?? toDateKey(addDays(new Date(), 14)), ...(q.dueTime ? { dueTime: q.dueTime } : {}), tags: ['exam'], priority: 'high' })
}

export const isExam = (t: Pick<Task, 'tags'>) => (t.tags ?? []).includes('exam')

/** whole days from today to a yyyy-MM-dd date (0 = today, negative = passed) */
export function daysUntil(dateKey: string, now = new Date()): number {
  const [y, m, d] = dateKey.split('-').map(Number)
  const a = Date.UTC(now.getFullYear(), now.getMonth(), now.getDate())
  return Math.round((Date.UTC(y, m - 1, d) - a) / 864e5)
}
