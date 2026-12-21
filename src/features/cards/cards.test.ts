import { describe, expect, it } from 'vitest'
import { deckSummary, makeQuiz, nextSchedule, parseCards, previewDays } from './cards'
import type { Flashcard } from '../../db/types'

const fresh = { interval: 0, ease: 2.5, reps: 0, lapses: 0 }

describe('flashcards', () => {
  it('reads pasted lines', () => {
    const c = parseCards(['Atropine :: muscarinic antagonist', 'β-blocker - lowers heart rate', '1. ACh = acetylcholine', '• MAO\tmonoamine oxidase', 'just a heading', 'ยาลดไข้: พาราเซตามอล', ''].join('\n'))
    expect(c).toEqual([
      { front: 'Atropine', back: 'muscarinic antagonist' },
      { front: 'β-blocker', back: 'lowers heart rate' },
      { front: 'ACh', back: 'acetylcholine' },
      { front: 'MAO', back: 'monoamine oxidase' },
      { front: 'ยาลดไข้', back: 'พาราเซตามอล' },
    ])
  })
  it('schedules a new card', () => {
    expect(previewDays(fresh)).toEqual([0, 1, 1, 3])
    expect(nextSchedule(fresh, 0).reps).toBe(0)
  })
  it('grows the gap and starts over when forgotten', () => {
    let c = { ...fresh, ...nextSchedule(fresh, 2) }
    expect(c.interval).toBe(1)
    c = { ...c, ...nextSchedule(c, 2) }
    expect(c.interval).toBe(3)
    c = { ...c, ...nextSchedule(c, 2) }
    expect(c.interval).toBe(8)
    const easy = nextSchedule(c, 3)
    expect(easy.interval).toBeGreaterThan(8 * 2.5)
    const hard = nextSchedule(c, 1)
    expect(hard.interval).toBeGreaterThanOrEqual(9)
    expect(hard.interval).toBeLessThan(20)
    const lost = nextSchedule(c, 0)
    expect(lost).toMatchObject({ interval: 0, reps: 0, lapses: 1, ease: 2.3 })
    let low = { interval: 5, ease: 1.3, reps: 3, lapses: 0 }
    low = { ...low, ...nextSchedule(low, 0) }
    expect(low.ease).toBe(1.3)
    expect(nextSchedule({ interval: 300, ease: 3, reps: 9, lapses: 0 }, 3).interval).toBe(365)
  })
  it('sums up decks', () => {
    const mk = (deck: string, due: string, interval = 0, reps = 0) => ({ id: deck + due + interval, deck, front: 'a', back: 'b', due, interval, ease: 2.5, reps, lapses: 0, createdAt: '', updatedAt: '' }) as Flashcard
    const s = deckSummary([mk('Pharm', '2026-12-20'), mk('Pharm', '2026-12-30', 30, 4), mk('Anat', '2026-12-21', 2, 1)], '2026-12-21')
    expect(s).toEqual([
      { deck: 'Anat', total: 1, due: 1, fresh: 0, learnt: 0 },
      { deck: 'Pharm', total: 2, due: 1, fresh: 1, learnt: 1 },
    ])
  })
})

describe('quiz', () => {
  const deck = ['Atropine', 'Propranolol', 'Salbutamol', 'Pilocarpine', 'Adrenaline'].map((f, i) => ({ id: String(i), front: f, back: ['antimuscarinic', 'beta blocker', 'beta-2 agonist', 'muscarinic agonist', 'alpha/beta agonist'][i] }))
  let seed = 1
  const rand = () => ((seed = (seed * 16807) % 2147483647) / 2147483647)

  it('asks each card once with four different answers, one right', () => {
    const q = makeQuiz(deck, 10, rand)
    expect(q).toHaveLength(5)
    expect(new Set(q.map((x) => x.id)).size).toBe(5)
    for (const x of q) {
      expect(x.options).toHaveLength(4)
      expect(new Set(x.options).size).toBe(4)
      expect(x.options[x.answer]).toBe(deck.find((c) => c.id === x.id)!.back)
    }
  })

  it('needs four different answers', () => {
    expect(makeQuiz(deck.slice(0, 3))).toEqual([])
    expect(makeQuiz([...deck.slice(0, 3), { id: 'x', front: 'Copy', back: 'Antimuscarinic' }])).toEqual([])
  })

  it('stops at the number asked', () => {
    expect(makeQuiz(deck, 2, rand)).toHaveLength(2)
  })
})
