/* Which cards a sitting has, and in what order: the same rules as the iPad's (Shell/ShellCardOptions.swift and
 * ShellPage.cardDecks / dueCards in ShellCards.swift). Pure. */
import type { CardStudyOptions, Flashcard } from '../../db/types'
import { toDateKey } from '../../lib/util'
import type { DeckInfo } from './summary'
import { neverStudied } from './pace'

export interface Choice {
  order: 'due' | 'random' | 'deck'
  count: number
  show: 'front' | 'back' | 'mixed'
  which: 'due' | 'all' | 'hard'
}
export const choiceOf = (saved?: CardStudyOptions): Choice => ({ order: 'due', count: 0, show: 'front', which: 'due', ...saved })

/** reviews that are due, and today's share of new cards; `more`: the new cards waiting behind "Study more" */
export const dueNow = (d: DeckInfo) => d.due - d.waiting + d.newToday
export const moreOf = (d: DeckInfo) => d.waiting - d.newToday

/** the same number for a card all through one sitting, another the next time */
export function cardMix(seed: number, id: string): number {
  let h = (0x811c9dc5 ^ seed) >>> 0
  for (let i = 0; i < id.length; i++) h = Math.imul(h ^ id.charCodeAt(i), 0x01000193) >>> 0
  h = Math.imul(h ^ (h >>> 16), 0x85ebca6b) >>> 0
  h = Math.imul(h ^ (h >>> 13), 0xc2b2ae35) >>> 0
  return (h ^ (h >>> 16)) >>> 0
}

/** forgotten at least once, or answered Hard enough to have become harder */
export const isHard = (c: Flashcard) => !neverStudied(c) && (c.lapses > 0 || c.ease < 2.5)

const byDue = (a: Flashcard, b: Flashcard) => a.due.localeCompare(b.due)
const byAdded = (a: Flashcard, b: Flashcard) => a.createdAt.localeCompare(b.createdAt)

/** due reviews (longest waiting first), due new ones (as added), then the rest by when they're due */
function dueFirst(list: Flashcard[], today: string) {
  const due = list.filter((c) => c.due <= today)
  return [...due.filter((c) => !neverStudied(c)).sort(byDue), ...due.filter(neverStudied).sort(byAdded), ...list.filter((c) => c.due > today).sort(byDue)]
}

/** every card that can be studied with "which cards"; `key`: a deck, or "*". Due now keeps to the new cards a day
 *  (`more`: every new card that's waiting); reviews are never held back. */
export function cardPool(cards: Flashcard[], decks: DeckInfo[], key: string, which: Choice['which'], more: boolean, today = toDateKey()): Flashcard[] {
  if (which === 'due') {
    const names = key === '*' ? decks.map((d) => d.deck) : [key]
    return names.flatMap((name) => {
      const due = cards.filter((c) => c.deck === name && c.due <= today)
      const reviews = due.filter((c) => !neverStudied(c)).sort(byDue)
      const fresh = due.filter(neverStudied).sort(byAdded)
      return [...reviews, ...(more ? fresh : fresh.slice(0, decks.find((d) => d.deck === name)?.newToday ?? 0))]
    })
  }
  const mine = cards.filter((c) => key === '*' || c.deck === key)
  return dueFirst(which === 'hard' ? mine.filter(isHard) : mine, today)
}

export function ordered(pool: Flashcard[], order: Choice['order'], seed: number): Flashcard[] {
  if (order === 'random') return [...pool].sort((a, b) => cardMix(seed, a.id) - cardMix(seed, b.id))
  if (order === 'deck') return [...pool].sort((a, b) => a.deck.localeCompare(b.deck) || byAdded(a, b) || a.id.localeCompare(b.id))
  return pool
}

export function cardSession(cards: Flashcard[], decks: DeckInfo[], key: string, choice: Choice, more: boolean, seed: number, today = toDateKey()) {
  const all = ordered(cardPool(cards, decks, key, choice.which, more, today), choice.order, seed)
  return choice.count > 0 ? all.slice(0, choice.count) : all
}

const BLANK = /(_{3,}|\[(?:…|\.\.\.|[^\]]{0,40}\?)\])/
/** the parts of a question, the blanks to fill in as the odd ones */
export const clozeParts = (text: string) => text.split(new RegExp(BLANK, 'g'))

/** answer first: words on both sides, and no blank to fill in (those only make sense from the front) */
export const canTurn = (c: Flashcard) => !c.cover && !c.frontImages?.length && !c.backImages?.length && !!c.back.trim() && !BLANK.test(c.front)

export function sides(c: Flashcard, show: Choice['show'], seed: number) {
  const turned = show === 'back' || (show === 'mixed' && (cardMix(seed ^ 0x5a5a, c.id) & 1) === 1)
  return turned && canTurn(c) ? { ask: c.back, answer: c.front } : { ask: c.front, answer: c.back }
}

/** "3d", "2w", "4mo": how long until a card comes back */
export const cardGap = (d: number) => (d <= 0 ? 'now' : d < 14 ? `${d}d` : d < 60 ? `${Math.round(d / 7)}w` : d < 365 ? `${Math.round(d / 30)}mo` : '1y')
