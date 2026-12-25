/**
 * How many NEW cards a deck offers each day, and what the next week looks like. Pure: only what is offered changes,
 * never a card's schedule. Cards already due for review are always offered, all of them; new cards beyond the day's
 * share wait behind "Study more". (The iPad counts with the same rules: ShellPage.cardDecks in ShellCards.swift.)
 */
import { addDays } from 'date-fns'
import type { Flashcard } from '../../db/types'
import { toDateKey } from '../../lib/util'

/** a deck with no exam and no number of its own */
export const USUAL_NEW = 20
/** an exam far away: still enough a day to feel like studying */
export const EXAM_LEAST = 5
/** "all of them at once" */
export const ALL_NEW = 100_000

type Studied = Pick<Flashcard, 'reps' | 'interval' | 'lapses' | 'reviewedOn' | 'startedOn'>

/** never answered yet. A forgotten card starts over but isn't new: it's a review, and always shown. */
export const neverStudied = (c: Studied) => c.reps === 0 && c.interval === 0 && c.lapses === 0 && !c.reviewedOn && !c.startedOn

export type Pace = 'set' | 'exam' | 'usual'

/** new cards a day for a deck: your own number, else what gets through them before its exam, else the usual.
 *  `waiting`: new cards not studied yet; `started`: those first studied today (so the pace holds all day). */
export function newPerDay(o: { set?: number; examDays?: number; waiting: number; started: number }): { perDay: number; pace: Pace } {
  if (o.set !== undefined) return { perDay: o.set > 0 ? o.set : ALL_NEW, pace: 'set' }
  if (o.examDays !== undefined) return { perDay: Math.max(EXAM_LEAST, Math.ceil((o.waiting + o.started) / Math.max(1, o.examDays))), pace: 'exam' }
  return { perDay: USUAL_NEW, pace: 'usual' }
}

/** how many of the waiting ones are offered now */
export const newToday = (perDay: number, waiting: number, started: number) => Math.max(0, Math.min(waiting, perDay - started))

export interface PacedDeck {
  /** new cards not studied yet */
  waiting: number
  /** first studied today */
  started: number
  perDay: number
}

/** cards to study on each of the next 7 days, today first: reviews on the day they fall due (late ones today), and
 *  each deck's daily share of new ones */
export function weekAhead(cards: Array<Studied & Pick<Flashcard, 'due'>>, decks: PacedDeck[], now = new Date()): Array<{ date: string; due: number }> {
  const days = Array.from({ length: 7 }, (_, i) => ({ date: toDateKey(addDays(now, i)), due: 0 }))
  const at = new Map(days.map((d) => [d.date, d]))
  const today = days[0].date
  for (const c of cards) {
    if (c.due > today) {
      const d = at.get(c.due)
      if (d) d.due++
    } else if (!neverStudied(c)) days[0].due++
  }
  for (const d of decks) {
    let left = d.waiting
    days.forEach((day, i) => {
      const n = newToday(d.perDay, left, i ? 0 : d.started)
      day.due += n
      left -= n
    })
  }
  return days
}

/** a big library: the cards the iPad gets (at most `max`). First what's due for review, then what was studied today
 *  (it's counted), then new cards in turns, so every deck has its share, then the rest by when they're due. */
export function cardsToSend<T extends Studied & Pick<Flashcard, 'due' | 'deck' | 'createdAt'>>(cards: T[], max: number, today = toDateKey()): T[] {
  if (cards.length <= max) return cards
  const place = new Map<string, number>()
  const rank = new Map<T, number>()
  for (const c of cards.filter((c) => neverStudied(c)).sort((a, b) => a.createdAt.localeCompare(b.createdAt))) {
    const n = place.get(c.deck) ?? 0
    rank.set(c, n)
    place.set(c.deck, n + 1)
  }
  const group = (c: T) => (rank.has(c) ? 2 : c.due <= today ? 0 : c.reviewedOn === today || c.startedOn === today ? 1 : 3)
  return cards
    .map((c) => ({ c, g: group(c) }))
    .sort((a, b) => a.g - b.g || (a.g === 2 ? rank.get(a.c)! - rank.get(b.c)! : 0) || a.c.due.localeCompare(b.c.due))
    .slice(0, max)
    .map((x) => x.c)
}
