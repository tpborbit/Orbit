/**
 * What Today and Tasks show about flashcards and exams (docs/flashcards.md › cardsInfo): one pure function,
 * shared by the native shell state and the web pages.
 */
import { addDays } from 'date-fns'
import type { Flashcard, Task } from '../../db/types'
import { toDateKey } from '../../lib/util'

export interface ExamInfo {
  id: string
  title: string
  dueDate: string
  dueTime: string
  days: number
  studied: number
  planned: number
}

export interface DeckInfo {
  deck: string
  total: number
  due: number
  fresh: number
  learnt: number
  learntFraction: number
  exam: string
  anki: boolean
  hasPictures: boolean
}

export interface CardsInfo {
  dueToday: number
  minutes: number
  doneToday: number
  ring: number
  learntThisWeek: number
  decks: DeckInfo[]
  nextExam: ExamInfo | null
  exams: ExamInfo[]
  past: Array<{ id: string; title: string; dueDate: string }>
}

const daysBetween = (from: string, to: string) => {
  const p = (k: string) => {
    const [y, m, d] = k.split('-').map(Number)
    return Date.UTC(y, m - 1, d)
  }
  return Math.round((p(to) - p(from)) / 864e5)
}

const isExamTask = (t: Task) => (t.tags ?? []).includes('exam')

export function cardsInfo(cards: Flashcard[], tasks: Task[], now = new Date()): CardsInfo {
  const today = toDateKey(now)
  const weekAgo = toDateKey(addDays(now, -6))
  const exams = tasks.filter((t) => isExamTask(t) && t.status !== 'cancelled')
  // a deck linked to an exam: the exam task carries tag "deck:<name>"
  const deckExam = new Map<string, string>()
  for (const e of exams) for (const tag of e.tags ?? []) if (tag.startsWith('deck:')) deckExam.set(tag.slice(5), e.id)
  const by = new Map<string, DeckInfo>()
  let dueToday = 0
  let doneToday = 0
  let learntThisWeek = 0
  for (const c of cards) {
    const d = by.get(c.deck) ?? { deck: c.deck, total: 0, due: 0, fresh: 0, learnt: 0, learntFraction: 0, exam: deckExam.get(c.deck) ?? '', anki: false, hasPictures: false }
    d.total++
    const isNew = c.reps === 0 && c.interval === 0
    if (c.due <= today) {
      d.due++
      dueToday++
    }
    if (isNew) d.fresh++
    if (c.interval >= 21) d.learnt++
    if (c.source === 'anki') d.anki = true
    if (c.frontImages?.length || c.backImages?.length) d.hasPictures = true
    if (c.reviewedOn === today) doneToday++
    if (c.reviewedOn && c.reviewedOn >= weekAgo && c.interval >= 21) learntThisWeek++
    by.set(c.deck, d)
  }
  const decks = [...by.values()]
    .map((d) => ({ ...d, learntFraction: d.total ? Math.round((d.learnt / d.total) * 100) / 100 : 0 }))
    .sort((a, b) => b.due - a.due || a.deck.localeCompare(b.deck))
  const examInfo = (e: Task): ExamInfo => {
    const study = tasks.filter((t) => t.description === `exam:${e.id}` && t.status !== 'cancelled')
    return { id: e.id, title: e.title, dueDate: e.dueDate ?? '', dueTime: e.dueTime ?? '', days: e.dueDate ? daysBetween(today, e.dueDate) : 0, studied: study.filter((t) => t.status === 'done').length, planned: study.length }
  }
  const coming = exams
    .filter((e) => e.status !== 'done' && (e.dueDate ?? '') >= today)
    .map(examInfo)
    .sort((a, b) => a.dueDate.localeCompare(b.dueDate) || a.title.localeCompare(b.title))
  const past = exams
    .filter((e) => e.status === 'done' || (e.dueDate ?? '') < today)
    .sort((a, b) => (b.dueDate ?? '').localeCompare(a.dueDate ?? ''))
    .map((e) => ({ id: e.id, title: e.title, dueDate: e.dueDate ?? '' }))
  return {
    dueToday,
    minutes: dueToday ? Math.max(1, Math.ceil((dueToday * 15) / 60)) : 0,
    doneToday,
    ring: doneToday + dueToday ? Math.round((doneToday / (doneToday + dueToday)) * 100) / 100 : 0,
    learntThisWeek,
    decks,
    nextExam: coming[0] ?? null,
    exams: coming,
    past,
  }
}
