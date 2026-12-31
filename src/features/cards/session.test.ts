import { describe, expect, it } from 'vitest'
import type { Flashcard } from '../../db/types'
import { cardsInfo } from './summary'
import { cardPool, cardSession, choiceOf, dueNow, moreOf, sides } from './session'

const card = (id: string, o: Partial<Flashcard> = {}): Flashcard => ({ id, deck: 'A', front: id, back: id + '!', due: '2027-01-01', interval: 0, ease: 2.5, reps: 0, lapses: 0, createdAt: id, updatedAt: id, ...o })
const now = new Date(2027, 0, 1, 12)

describe('card sessions', () => {
  const cards = [card('n1'), card('n2'), card('n3'), card('r', { reps: 2, interval: 3, due: '2026-12-30', ease: 2.35 }), card('later', { reps: 1, interval: 9, due: '2027-01-09' })]
  const decks = cardsInfo(cards, [], now, { A: 2 }).decks
  it('offers reviews and today’s share of new cards', () => {
    expect(cardPool(cards, decks, 'A', 'due', false, '2027-01-01').map((c) => c.id)).toEqual(['r', 'n1', 'n2'])
    expect([dueNow(decks[0]), moreOf(decks[0])]).toEqual([3, 1])
  })
  it('keeps the count, the order and which cards', () => {
    expect(cardSession(cards, decks, 'A', choiceOf({ which: 'all' }), false, 1, '2027-01-01').map((c) => c.id)).toEqual(['r', 'n1', 'n2', 'n3', 'later'])
    expect(cardSession(cards, decks, '*', choiceOf({ which: 'hard' }), false, 1, '2027-01-01').map((c) => c.id)).toEqual(['r'])
    expect(cardSession(cards, decks, 'A', choiceOf({ count: 2, order: 'random' }), true, 7, '2027-01-01')).toHaveLength(2)
  })
  it('turns only cards that can be turned', () => {
    expect(sides(card('a'), 'back', 1).ask).toBe('a!')
    expect(sides(card('a', { front: 'The ___ nerve' }), 'back', 1).ask).toBe('The ___ nerve')
  })
})
