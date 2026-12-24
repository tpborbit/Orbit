/**
 * Flashcards: decks of question / answer cards, studied with spaced review (a small SM-2).
 *
 * Each study answer is one of: again (forgot), hard, good, easy. A new card comes back the same day (again),
 * after 1 day (hard / good) or 3 days (easy); after that the gap grows by the card's ease (2.5 to start),
 * less for hard, more for easy, and starts over at 1 day when forgotten. Cards sync like everything else.
 */
import { addDays } from 'date-fns'
import { db } from '../../db/db'
import type { CardCover, Flashcard } from '../../db/types'
import { newId, nowIso, toDateKey } from '../../lib/util'

export type Grade = 0 | 1 | 2 | 3
export const GRADES = ['Again', 'Hard', 'Good', 'Easy'] as const
const MAX_DAYS = 365

/** the schedule after answering: interval (days; 0 = again today), ease, reps, lapses */
export function nextSchedule(c: Pick<Flashcard, 'interval' | 'ease' | 'reps' | 'lapses'>, g: Grade) {
  let { interval, ease, reps, lapses } = c
  if (reps === 0) {
    interval = [0, 1, 1, 3][g]
    if (g === 3) ease += 0.15
    reps = g === 0 ? 0 : 1
  } else if (g === 0) {
    lapses += 1
    reps = 0
    interval = 0
    ease = Math.max(1.3, ease - 0.2)
  } else {
    reps += 1
    if (g === 1) {
      interval = Math.max(interval + 1, Math.round(interval * 1.2))
      ease = Math.max(1.3, ease - 0.15)
    } else if (g === 2) interval = Math.max(interval + 1, Math.round(interval * ease))
    else {
      interval = Math.max(interval + 2, Math.round(interval * ease * 1.3))
      ease += 0.15
    }
  }
  return { interval: Math.min(MAX_DAYS, interval), ease: Math.round(ease * 100) / 100, reps, lapses }
}

/** the four answers' gaps in days, for the buttons ("Good · 3d") */
export function previewDays(c: Pick<Flashcard, 'interval' | 'ease' | 'reps' | 'lapses'>): number[] {
  return ([0, 1, 2, 3] as Grade[]).map((g) => nextSchedule(c, g).interval)
}

export function isDue(c: Pick<Flashcard, 'due'>, today = toDateKey()) {
  return c.due <= today
}

const SEPARATORS = ['::', '\t', ' = ', ' – ', ' — ', ' - ', ': ', '=', '—', '–']

/** cards from typed or pasted lines: "front :: back" (or a tab, " = ", " – ", " - ", ": "); one per line */
export function parseCards(text: string): { front: string; back: string }[] {
  const out: { front: string; back: string }[] = []
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.replace(/^\s*(?:[-*•]|\d+[.)])\s+/, '').trim()
    if (!line) continue
    for (const sep of SEPARATORS) {
      const i = line.indexOf(sep)
      if (i > 0) {
        const front = line.slice(0, i).trim()
        const back = line.slice(i + sep.length).trim()
        if (front && back) out.push({ front, back })
        break
      }
    }
  }
  return out
}

/** add cards to a deck; a card with the same front already in the deck gets the new back instead */
export async function addCards(deck: string, cards: { front: string; back: string }[], documentId?: string): Promise<number> {
  const name = deck.trim() || 'My cards'
  const now = nowIso()
  const have = new Map((await db.cards.where('deck').equals(name).toArray()).map((c) => [c.front.toLowerCase(), c]))
  let n = 0
  for (const c of cards) {
    const old = have.get(c.front.toLowerCase())
    if (old) {
      if (old.back !== c.back) await db.cards.update(old.id, { back: c.back, updatedAt: now })
      continue
    }
    // a millisecond apart: new cards are studied in the order they were typed
    const at = new Date(Date.parse(now) + n).toISOString()
    const card: Flashcard = { id: newId(), deck: name, front: c.front, back: c.back, due: toDateKey(), interval: 0, ease: 2.5, reps: 0, lapses: 0, createdAt: at, updatedAt: at, ...(documentId ? { documentId } : {}) }
    await db.cards.add(card)
    have.set(c.front.toLowerCase(), card)
    n++
  }
  return n
}

export async function rateCard(id: string, g: Grade) {
  const c = await db.cards.get(id)
  if (!c) return null
  const s = nextSchedule(c, g)
  const due = toDateKey(addDays(new Date(), s.interval))
  await db.cards.update(id, { ...s, due, reviewedOn: toDateKey(), updatedAt: nowIso() })
  return { ...c, ...s, due }
}

export async function saveCard(id: string, front: string, back: string) {
  // a picture card's answer can be the picture alone
  if (!front.trim() || (!back.trim() && (await db.cards.get(id))?.source !== 'picture')) return
  await db.cards.update(id, { front: front.trim(), back: back.trim(), updatedAt: nowIso() })
}

export async function deleteCard(id: string) {
  await deleteCards(await db.cards.where('id').equals(id).toArray())
}

/** cards, and the notebook pictures only they used (one picture is shared by all its covered labels) */
async function deleteCards(cards: Flashcard[]) {
  await db.transaction('rw', db.cards, db.files, async () => {
    await db.cards.bulkDelete(cards.map((c) => c.id))
    const pics = new Set(cards.filter((c) => c.source === 'picture').flatMap((c) => [...(c.frontImages ?? []), ...(c.backImages ?? [])]))
    if (!pics.size) return
    await db.cards.each((c) => [...(c.frontImages ?? []), ...(c.backImages ?? [])].forEach((f) => pics.delete(f)))
    await db.files.bulkDelete([...pics])
  })
}

export interface PictureCard {
  front: string
  back: string
  /** the picture is the question (default) or the answer */
  side?: 'front' | 'back'
  /** the covered label this card asks for (its place in `boxes`) */
  box?: number
}

/** the covered boxes, kept inside the picture; null when one isn't a box (then nothing is covered by mistake) */
export function cleanBoxes(boxes: unknown): CardCover['boxes'] | null {
  if (!Array.isArray(boxes)) return null
  const out: CardCover['boxes'] = []
  for (const b of boxes) {
    if (!Array.isArray(b) || b.length !== 4 || !b.every((v) => typeof v === 'number' && Number.isFinite(v))) return null
    const [x0, y0] = [Math.max(0, b[0]), Math.max(0, b[1])]
    const [x1, y1] = [Math.min(1, b[0] + b[2]), Math.min(1, b[1] + b[3])]
    if (x1 <= x0 || y1 <= y0) return null
    out.push([x0, y0, x1 - x0, y1 - y0].map((v) => Math.round(v * 1e4) / 1e4) as [number, number, number, number])
  }
  return out
}

/** cards from a picture circled in a notebook (its file is stored already): one card, or one per covered label */
export async function addPictureCards(deck: string, fileId: string, list: PictureCard[], boxes: unknown, documentId?: string): Promise<number> {
  const covers = cleanBoxes(boxes) ?? []
  const now = Date.now()
  const cards = list
    .filter((c) => c.box === undefined || !!covers[c.box])
    .map((c, i): Flashcard => {
      const at = new Date(now + i).toISOString()
      return {
        id: newId(),
        deck: deck.trim() || 'My cards',
        front: c.front.trim() || (c.box === undefined ? 'What is this?' : 'What’s covered here?'),
        back: c.back.trim(),
        due: toDateKey(),
        interval: 0,
        ease: 2.5,
        reps: 0,
        lapses: 0,
        createdAt: at,
        updatedAt: at,
        source: 'picture',
        ...(c.side === 'back' ? { backImages: [fileId] } : { frontImages: [fileId] }),
        ...(c.box === undefined ? {} : { cover: { boxes: covers, at: c.box } }),
        ...(documentId ? { documentId } : {}),
      }
    })
  await db.cards.bulkAdd(cards)
  return cards.length
}

export async function renameDeck(from: string, to: string) {
  const name = to.trim()
  if (!name || name === from) return
  const now = nowIso()
  await db.transaction('rw', db.cards, db.tasks, async () => {
    await db.cards.where('deck').equals(from).modify({ deck: name, updatedAt: now })
    // the exams and study plans it belongs to follow
    await db.tasks
      .filter((t) => (t.tags ?? []).includes(`deck:${from}`))
      .modify((t) => {
        t.tags = [...new Set(t.tags.map((x) => (x === `deck:${from}` ? `deck:${name}` : x)))]
        if (t.title === practiseTitle(from)) t.title = practiseTitle(name)
        t.updatedAt = now
      })
  })
}

/** the study task for a deck in an exam's plan (studyPlan.ts) */
export const practiseTitle = (deck: string) => `Practise cards: ${deck}`

export async function deleteDeck(deck: string) {
  await deleteCards(await db.cards.where('deck').equals(deck).toArray())
}

/** start a deck over: every card new and due today */
export async function resetDeck(deck: string) {
  const now = nowIso()
  await db.cards.where('deck').equals(deck).modify({ due: toDateKey(), interval: 0, ease: 2.5, reps: 0, lapses: 0, updatedAt: now })
}

/** a deck's cards to study now: reviews first (the longest waiting first), then new ones in the order they were added */
export function studyOrder(cards: Flashcard[], deck: string, today = toDateKey()) {
  // deck '*': every deck (Today's “Study now”)
  const due = cards.filter((c) => (deck === '*' || c.deck === deck) && isDue(c, today))
  const isNew = (c: Flashcard) => c.reps === 0 && c.interval === 0
  return [...due.filter((c) => !isNew(c)).sort((a, b) => a.due.localeCompare(b.due)), ...due.filter(isNew).sort((a, b) => a.createdAt.localeCompare(b.createdAt))]
}

/** decks with their counts, most due first */
export function deckSummary(cards: Flashcard[], today = toDateKey()) {
  const by = new Map<string, { deck: string; total: number; due: number; fresh: number; learnt: number }>()
  for (const c of cards) {
    const d = by.get(c.deck) ?? { deck: c.deck, total: 0, due: 0, fresh: 0, learnt: 0 }
    d.total++
    if (isDue(c, today)) d.due++
    if (c.reps === 0 && c.interval === 0) d.fresh++
    if (c.interval >= 21) d.learnt++
    by.set(c.deck, d)
  }
  return [...by.values()].sort((a, b) => b.due - a.due || a.deck.localeCompare(b.deck))
}

export interface QuizQuestion {
  id: string
  front: string
  options: string[]
  answer: number
}

/** a multiple-choice quiz from a deck: up to `n` cards, each with its own answer and three other answers from the
 *  deck (all different). Needs at least 4 different answers. `rand` makes it repeatable in tests. */
export function makeQuiz(all: Pick<Flashcard, 'id' | 'front' | 'back'>[], n = 10, rand: () => number = Math.random): QuizQuestion[] {
  // (a covered label without its word has no answer to choose)
  const cards = all.filter((c) => c.back.trim())
  const backs = [...new Map(cards.map((c) => [c.back.trim().toLowerCase(), c.back.trim()])).values()]
  if (backs.length < 4) return []
  const shuffle = <T,>(a: T[]) => {
    const b = [...a]
    for (let i = b.length - 1; i > 0; i--) {
      const j = Math.floor(rand() * (i + 1))
      ;[b[i], b[j]] = [b[j], b[i]]
    }
    return b
  }
  return shuffle(cards)
    .slice(0, n)
    .map((c) => {
      const right = c.back.trim()
      const wrong = shuffle(backs.filter((b) => b.toLowerCase() !== right.toLowerCase())).slice(0, 3)
      const options = shuffle([right, ...wrong])
      return { id: c.id, front: c.front, options, answer: options.indexOf(right) }
    })
}
