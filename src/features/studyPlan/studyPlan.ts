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
import { createTask, REVIEW_DAYS, updateTask } from '../../db/repo'
import type { Task } from '../../db/types'
import { fromDateKey, nowIso, toDateKey } from '../../lib/util'
import { practiseTitle } from '../cards/cards'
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

/** what a study task is for: its notebook, its deck, or everything (the last day) */
const covers = (t: Pick<Task, 'documentId' | 'tags'>) => t.documentId ?? (t.tags ?? []).find((x) => x.startsWith('deck:')) ?? 'all'

/** "Plan study for this exam": one task per notebook, then one per flashcard deck, spread before the exam, then
 *  "Revise everything" */
export async function planExam(examId: string, documentIds: string[], now = new Date(), decks: string[] = []): Promise<number> {
  const exam = await db.tasks.get(examId)
  if (!exam?.dueDate || !(documentIds.length || decks.length)) return 0
  const docs = (await db.documents.bulkGet(documentIds)).filter((d): d is NonNullable<typeof d> => !!d)
  const mark = `exam:${examId}`
  const have = new Set((await db.tasks.filter((t) => t.description === mark && t.status !== 'cancelled').toArray()).map(covers))
  const todo: Partial<Task>[] = [
    ...docs.filter((d) => !have.has(d.id)).map((d) => ({ title: `Study ${d.title}`, documentId: d.id, tags: ['exam-prep'] })),
    ...decks.filter((d) => !have.has(`deck:${d}`)).map((d) => ({ title: practiseTitle(d), tags: ['exam-prep', `deck:${d}`] })),
  ]
  const { days, revise } = spreadStudyDays(todo.length, exam.dueDate, now)
  let added = 0
  for (const [i, t] of todo.entries()) {
    await createTask({ ...t, description: mark, dueDate: days[i], priority: 'medium', subject: exam.title })
    added++
  }
  if (revise && !have.has('all')) {
    await createTask({ title: `Revise everything for ${exam.title}`, description: mark, dueDate: revise, tags: ['exam-prep'], priority: 'high', subject: exam.title })
    added++
  }
  // the decks chosen for the exam show on its page
  const tags = [...new Set([...(exam.tags ?? []), ...decks.map((d) => `deck:${d}`)])]
  if (tags.length !== (exam.tags ?? []).length) await updateTask(examId, { tags })
  return added
}

export interface Move {
  id: string
  from: string
  to: string
  exam: string
}

/**
 * A day of an exam's plan was missed (or the exam came forward): the study tasks left behind go to the days left,
 * the emptiest first. Only those move: what's still ahead keeps the day it has. "Revise everything" goes to the day
 * before the exam. The same tasks give the same answer on every device. Pure; dates are the iPad's own days.
 */
export function catchUp(tasks: Task[], now = new Date()): Move[] {
  const today = toDateKey(now)
  const open = (t: Task) => t.status !== 'done' && t.status !== 'cancelled'
  const exams = tasks.filter((t) => isExam(t) && open(t) && !!t.dueDate && t.dueDate >= today).sort((a, b) => a.dueDate!.localeCompare(b.dueDate!) || a.id.localeCompare(b.id))
  const left = (t: Task, exam: Task) => !!t.dueDate && (t.dueDate < today || t.dueDate > exam.dueDate!)
  const plans = exams.map((exam) => ({ exam, plan: tasks.filter((t) => t.description === `exam:${exam.id}` && open(t)) }))
  // how full each day is already, with every exam's study counted
  const load = new Map<string, number>()
  for (const { exam, plan } of plans) for (const t of plan) if (t.dueDate && !left(t, exam)) load.set(t.dueDate, (load.get(t.dueDate) ?? 0) + 1)
  const moves: Move[] = []
  for (const { exam, plan } of plans) {
    const n = daysUntil(exam.dueDate!, now)
    const day = (i: number) => toDateKey(addDays(fromDateKey(today), i))
    // today … two days before the exam (at least today)
    const days = Array.from({ length: Math.max(1, n - 1) }, (_, i) => day(i))
    const missed = plan.filter((t) => left(t, exam)).sort((a, b) => a.dueDate!.localeCompare(b.dueDate!) || a.createdAt.localeCompare(b.createdAt) || a.id.localeCompare(b.id))
    for (const t of missed) {
      const to = covers(t) === 'all' ? day(Math.max(0, n - 1)) : days.reduce((best, d) => ((load.get(d) ?? 0) < (load.get(best) ?? 0) ? d : best))
      load.set(to, (load.get(to) ?? 0) + 1)
      moves.push({ id: t.id, from: t.dueDate!, to, exam: exam.title })
    }
  }
  return moves
}

/** move the study tasks left behind (see catchUp); a task changed meanwhile is left alone */
export async function catchUpExams(now = new Date()): Promise<Move[]> {
  return db.transaction('rw', db.tasks, async () => {
    const moves = catchUp(await db.tasks.toArray(), now)
    for (const m of moves) await db.tasks.update(m.id, { dueDate: m.to, updatedAt: nowIso() })
    return moves
  })
}

/** Undo: back to the days they had, except those done, deleted or moved since */
export async function undoCatchUp(moves: Move[]) {
  await db.transaction('rw', db.tasks, async () => {
    for (const m of moves) {
      const t = await db.tasks.get(m.id)
      if (t && t.dueDate === m.to && t.status !== 'done') await db.tasks.update(m.id, { dueDate: m.from, updatedAt: nowIso() })
    }
  })
}

/** "2 study tasks moved to the days left before Pharmacology" */
export function movedText(moves: Move[]) {
  const exams = [...new Set(moves.map((m) => m.exam))]
  return `${moves.length} study task${moves.length === 1 ? '' : 's'} moved to the days left before ${exams.length === 1 ? exams[0] : 'your exams'}`
}
