/**
 * What Today and Tasks show about flashcards and exams (docs/flashcards.md › cardsInfo): one pure function,
 * shared by the native shell state and the web pages.
 */
import { addDays } from 'date-fns'
import type { Flashcard, Task } from '../../db/types'
import { toDateKey } from '../../lib/util'
import { neverStudied, newPerDay, newToday, weekAhead, type Pace } from './pace'

export interface ExamInfo {
  id: string
  title: string
  dueDate: string
  dueTime: string
  days: number
  studied: number
  planned: number
  /** study tasks left behind: their day went by, or the exam came before them */
  missed: number
  /** its flashcard decks, with the cards still to learn or due before it */
  decks: Array<{ deck: string; left: number }>
  /** cards a day to get through those in time */
  cardsPerDay: number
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
  /** new cards: not studied yet, first studied today, how many a day (pace.ts) and how many of them are offered now */
  waiting: number
  started: number
  perDay: number
  pace: Pace
  newToday: number
  /** the coming exam it's paced to (its title), chosen for it or named like it */
  examTitle: string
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
  /** cards to study on each of the next 7 days, today first */
  week: Array<{ date: string; due: number }>
}

const daysBetween = (from: string, to: string) => {
  const p = (k: string) => {
    const [y, m, d] = k.split('-').map(Number)
    return Date.UTC(y, m - 1, d)
  }
  return Math.round((p(to) - p(from)) / 864e5)
}

const isExamTask = (t: Task) => (t.tags ?? []).includes('exam')

/** the decks for an exam: those chosen for it (tags "deck:<name>"), or the ones named like it ("Pharmacology" →
 *  "Pharmacology L14 · Autacoids") */
export function examDecks(exam: Pick<Task, 'title' | 'tags'>, decks: string[]): string[] {
  const chosen = new Set((exam.tags ?? []).filter((x) => x.startsWith('deck:')).map((x) => x.slice(5)))
  if (chosen.size) return decks.filter((d) => chosen.has(d))
  const key = exam.title.toLowerCase().replaceAll('สอบ', '').trim()
  const first = key.split(' ')[0]
  if (!first) return []
  return decks.filter((d) => d.toLowerCase().includes(first) || key.includes(d.toLowerCase()))
}

/** a card still to work on before the exam: never learnt, or due again by then */
const needsWork = (c: Pick<Flashcard, 'reps' | 'due'>, examKey: string) => c.reps === 0 || c.due <= examKey

/** `perDay`: the new cards a day chosen for a deck (Settings.newCardsPerDay) */
export function cardsInfo(cards: Flashcard[], tasks: Task[], now = new Date(), perDay: Record<string, number> = {}): CardsInfo {
  const today = toDateKey(now)
  const weekAgo = toDateKey(addDays(now, -6))
  const exams = tasks.filter((t) => isExamTask(t) && t.status !== 'cancelled')
  // a deck linked to an exam: the exam task carries tag "deck:<name>"
  const deckExam = new Map<string, string>()
  for (const e of exams) for (const tag of e.tags ?? []) if (tag.startsWith('deck:')) deckExam.set(tag.slice(5), e.id)
  const by = new Map<string, Omit<DeckInfo, 'perDay' | 'pace' | 'newToday' | 'examTitle'>>()
  let dueToday = 0
  let doneToday = 0
  let learntThisWeek = 0
  for (const c of cards) {
    const d = by.get(c.deck) ?? { deck: c.deck, total: 0, due: 0, fresh: 0, learnt: 0, learntFraction: 0, exam: deckExam.get(c.deck) ?? '', anki: false, hasPictures: false, waiting: 0, started: 0 }
    d.total++
    const isNew = c.reps === 0 && c.interval === 0
    if (c.due <= today) {
      d.due++
      dueToday++
    }
    if (isNew) d.fresh++
    if (neverStudied(c) && c.due <= today) d.waiting++
    if (c.startedOn === today) d.started++
    if (c.interval >= 21) d.learnt++
    if (c.source === 'anki') d.anki = true
    if (c.frontImages?.length || c.backImages?.length) d.hasPictures = true
    if (c.reviewedOn === today) doneToday++
    if (c.reviewedOn && c.reviewedOn >= weekAgo && c.interval >= 21) learntThisWeek++
    by.set(c.deck, d)
  }
  const names = [...by.keys()].sort((a, b) => a.localeCompare(b))
  const isComing = (e: Task) => e.status !== 'done' && (e.dueDate ?? '') >= today
  // each deck's nearest exam
  const examOf = new Map<string, Task>()
  for (const e of exams.filter(isComing).sort((a, b) => a.dueDate!.localeCompare(b.dueDate!))) for (const d of examDecks(e, names)) if (!examOf.has(d)) examOf.set(d, e)
  const decks = [...by.values()]
    .map((d): DeckInfo => {
      const exam = examOf.get(d.deck)
      const p = newPerDay({ set: perDay[d.deck], examDays: exam && daysBetween(today, exam.dueDate!), waiting: d.waiting, started: d.started })
      return { ...d, ...p, newToday: newToday(p.perDay, d.waiting, d.started), examTitle: exam?.title ?? '', learntFraction: d.total ? Math.round((d.learnt / d.total) * 100) / 100 : 0 }
    })
    .sort((a, b) => b.due - a.due || a.deck.localeCompare(b.deck))
  const examInfo = (e: Task): ExamInfo => {
    const mine = new Map(examDecks(e, names).map((d) => [d, 0]))
    if (e.dueDate) for (const c of cards) if (mine.has(c.deck) && needsWork(c, e.dueDate)) mine.set(c.deck, mine.get(c.deck)! + 1)
    const left = [...mine.values()].reduce((a, b) => a + b, 0)
    const days = e.dueDate ? daysBetween(today, e.dueDate) : 0
    const study = tasks.filter((t) => t.description === `exam:${e.id}` && t.status !== 'cancelled')
    return { id: e.id, title: e.title, dueDate: e.dueDate ?? '', dueTime: e.dueTime ?? '', days, studied: study.filter((t) => t.status === 'done').length, planned: study.length, missed: study.filter((t) => t.status !== 'done' && !!t.dueDate && (t.dueDate < today || t.dueDate > (e.dueDate ?? ''))).length, decks: [...mine].map(([deck, n]) => ({ deck, left: n })), cardsPerDay: Math.ceil(left / Math.max(1, days)) }
  }
  const coming = exams
    .filter(isComing)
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
    week: weekAhead(cards, decks, now),
  }
}
