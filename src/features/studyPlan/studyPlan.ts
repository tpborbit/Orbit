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

/**
 * Days to study n things before an exam: spread evenly from tomorrow to two days before the exam (the day
 * before is for revising everything). Keys yyyy-MM-dd, in order; several a day when days are short.
 */
export function spreadStudyDays(n: number, examKey: string, now = new Date()): { days: string[]; revise?: string } {
  const day0 = new Date(now.getFullYear(), now.getMonth(), now.getDate())
  const left = daysUntil(examKey, now) // 1 = tomorrow
  const revise = left >= 2 ? toDateKey(addDays(day0, left - 1)) : undefined
  const avail = Math.max(1, left - 2) // tomorrow … exam − 2
  const days = Array.from({ length: n }, (_, i) => toDateKey(addDays(day0, 1 + Math.floor((i * avail) / Math.max(1, n)))))
  return { days, revise }
}

/** "Plan study for this exam": one task per notebook, spread before the exam, then "Revise everything" */
export async function planExam(examId: string, documentIds: string[], now = new Date()): Promise<number> {
  const exam = await db.tasks.get(examId)
  if (!exam?.dueDate || !documentIds.length) return 0
  const docs = (await db.documents.bulkGet(documentIds)).filter((d): d is NonNullable<typeof d> => !!d)
  const mark = `exam:${examId}`
  const have = new Set((await db.tasks.filter((t) => t.description === mark && t.status !== 'cancelled').toArray()).map((t) => t.documentId ?? 'all'))
  const todo = docs.filter((d) => !have.has(d.id))
  const { days, revise } = spreadStudyDays(todo.length, exam.dueDate, now)
  let added = 0
  for (const [i, d] of todo.entries()) {
    await createTask({ title: `Study ${d.title}`, description: mark, dueDate: days[i], documentId: d.id, tags: ['exam-prep'], priority: 'medium', subject: exam.title })
    added++
  }
  if (revise && !have.has('all')) {
    await createTask({ title: `Revise everything for ${exam.title}`, description: mark, dueDate: revise, tags: ['exam-prep'], priority: 'high', subject: exam.title })
    added++
  }
  return added
}
