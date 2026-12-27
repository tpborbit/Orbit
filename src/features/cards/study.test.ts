import 'fake-indexeddb/auto'
import { addDays } from 'date-fns'
import { beforeEach, describe, expect, it } from 'vitest'
import { db } from '../../db/db'
import { getSettings } from '../../db/repo'
import type { Flashcard, OrbitDocument, Task } from '../../db/types'
import { exportBackup, importBackup } from '../../lib/backup'
import { toDateKey } from '../../lib/util'
import { exportAnkiDeck, importAnkiCards, readAnkiPackage } from './anki'
import { addCards, addPictureCards, deleteDeck, rateCard, renameDeck, resetDeck, saveCard, setNewPerDay, setStudyOptions, unrateCard } from './cards'
import { ALL_NEW, cardsToSend, neverStudied, newPerDay, newToday, weekAhead } from './pace'
import { cardsInfo } from './summary'

const now = new Date(2026, 11, 25, 9)
const day = (n: number) => toDateKey(addDays(now, n))
let made = 0
const card = (over: Partial<Flashcard> = {}): Flashcard => {
  const n = ++made
  return { id: `c${n}`, deck: 'Pharm', front: `f${n}`, back: 'b', due: day(-3), interval: 0, ease: 2.5, reps: 0, lapses: 0, createdAt: String(n).padStart(6, '0'), updatedAt: '', ...over }
}
const many = (n: number, over: Partial<Flashcard> = {}) => Array.from({ length: n }, () => card(over))
const exam = (over: Partial<Task> = {}) => ({ id: 'e', title: 'Pharm', tags: ['exam'], dueDate: day(5), status: 'todo', description: '', ...over }) as unknown as Task

beforeEach(async () => {
  await Promise.all([db.cards.clear(), db.files.clear(), db.tasks.clear(), db.settings.clear(), db.documents.clear()])
})

describe('undo an answer', () => {
  it('puts back exactly the schedule, for a new card and a learnt one', async () => {
    const [a, b] = [card(), card({ reps: 4, interval: 12, ease: 2.36, lapses: 1, due: day(0), reviewedOn: day(-12), startedOn: day(-40) })]
    await db.cards.bulkAdd([a, b])
    for (const c of [a, b])
      for (const g of [0, 1, 2, 3] as const) {
        await rateCard(c.id, g)
        expect(await unrateCard(c.id)).toBe(true)
        const { updatedAt: _u, ...back } = (await db.cards.get(c.id))!
        const { updatedAt: _v, ...was } = c
        expect(back).toEqual(was)
      }
    expect(neverStudied((await db.cards.get(a.id))!)).toBe(true)
  })

  it('keeps words changed since', async () => {
    const a = card()
    await db.cards.add(a)
    await rateCard(a.id, 3)
    await saveCard(a.id, 'new question', 'new answer')
    expect(await unrateCard(a.id)).toBe(true)
    expect(await db.cards.get(a.id)).toMatchObject({ front: 'new question', back: 'new answer', reps: 0, interval: 0, due: a.due })
  })

  it('goes back one answer at a time, also when asked at once', async () => {
    const a = card()
    await db.cards.add(a)
    const all = await Promise.all([rateCard(a.id, 0), rateCard(a.id, 2), unrateCard(a.id)])
    expect(all[2]).toBe(true)
    expect(await db.cards.get(a.id)).toMatchObject({ reps: 0, interval: 0, startedOn: toDateKey(), reviewedOn: toDateKey() })
    expect(await unrateCard(a.id)).toBe(true)
    expect(await unrateCard(a.id)).toBe(false)
  })

  it('leaves a card alone when its schedule changed again, or it was deleted', async () => {
    const [a, b] = [card(), card()]
    await db.cards.bulkAdd([a, b])
    await rateCard(a.id, 2)
    await db.cards.update(a.id, { interval: 30, due: day(30) })
    expect(await unrateCard(a.id)).toBe(false)
    expect((await db.cards.get(a.id))?.interval).toBe(30)
    await rateCard(b.id, 2)
    await db.cards.delete(b.id)
    expect(await unrateCard(b.id)).toBe(false)
    expect(await db.cards.get(b.id)).toBeUndefined()
  })
})

describe('new cards a day', () => {
  it('your number, else the exam, else the usual', () => {
    expect(newPerDay({ waiting: 100, started: 0 })).toEqual({ perDay: 20, pace: 'usual' })
    expect(newPerDay({ waiting: 100, started: 0, examDays: 5 })).toEqual({ perDay: 20, pace: 'exam' })
    expect(newPerDay({ waiting: 300, started: 0, examDays: 5 }).perDay).toBe(60)
    expect(newPerDay({ waiting: 30, started: 0, examDays: 90 }).perDay).toBe(5)
    expect(newPerDay({ waiting: 30, started: 10, examDays: 0 }).perDay).toBe(40)
    expect(newPerDay({ waiting: 100, started: 0, examDays: 5, set: 7 })).toEqual({ perDay: 7, pace: 'set' })
    expect(newPerDay({ waiting: 100, started: 0, set: 0 }).perDay).toBe(ALL_NEW)
    expect([newToday(20, 100, 0), newToday(20, 100, 15), newToday(20, 100, 30), newToday(20, 3, 0)]).toEqual([20, 5, 0, 3])
  })

  it('holds through the day and starts again after midnight', () => {
    const cards = [...many(80), ...many(20, { reps: 1, interval: 1, due: day(1), reviewedOn: day(0), startedOn: day(0) })]
    const of = (d: number) => cardsInfo(cards, [exam()], addDays(now, d)).decks[0]
    expect(of(0)).toMatchObject({ waiting: 80, started: 20, perDay: 20, newToday: 0, pace: 'exam', examTitle: 'Pharm' })
    expect(of(1)).toMatchObject({ waiting: 80, started: 0, perDay: 20, newToday: 20 })
  })

  it('counts each deck by itself and never holds back a review', () => {
    const cards = [...many(50), ...many(50, { deck: 'Anatomy' }), ...many(40, { deck: 'Anatomy', reps: 2, interval: 3 }), ...many(3, { reps: 0, lapses: 2, reviewedOn: day(-1) }), card({ reviewedOn: day(0), startedOn: day(0) })]
    const i = cardsInfo(cards, [exam()], now, { Anatomy: 8 })
    const by = Object.fromEntries(i.decks.map((d) => [d.deck, d]))
    expect(by.Pharm).toMatchObject({ waiting: 50, started: 1, perDay: 11, newToday: 10 })
    expect(by.Anatomy).toMatchObject({ waiting: 50, perDay: 8, newToday: 8, pace: 'set', examTitle: '' })
    // 40 reviews, 3 forgotten, 1 to see again today, and the two shares
    expect(i.week[0]).toEqual({ date: day(0), due: 40 + 3 + 1 + 10 + 8 })
  })

  it('goes by the nearest coming exam', () => {
    const d = cardsInfo(many(100), [exam({ id: 'far', dueDate: day(50) }), exam({ id: 'past', dueDate: day(-1) }), exam({ id: 'done', dueDate: day(1), status: 'done' }), exam({ dueDate: day(10) })], now).decks[0]
    expect(d.perDay).toBe(10)
  })

  it('a day of studying counts against the share; starting over gives it back', async () => {
    const cards = many(3, { due: toDateKey() })
    await db.cards.bulkAdd(cards)
    await rateCard(cards[0].id, 0)
    await rateCard(cards[0].id, 2)
    await rateCard(cards[1].id, 2)
    const deck = async () => cardsInfo(await db.cards.toArray(), []).decks[0]
    expect(await deck()).toMatchObject({ started: 2, waiting: 1 })
    await unrateCard(cards[1].id)
    expect(await deck()).toMatchObject({ started: 1, waiting: 2 })
    await resetDeck('Pharm')
    expect(await deck()).toMatchObject({ started: 0, waiting: 3 })
  })

  it('the deck keeps its number when renamed, and it goes with the deck', async () => {
    await db.cards.add(card())
    await setNewPerDay('Pharm', 12)
    await renameDeck('Pharm', 'Pharmacology')
    expect((await getSettings()).newCardsPerDay).toEqual({ Pharmacology: 12 })
    await setNewPerDay('Pharmacology', 0)
    expect((await getSettings()).newCardsPerDay).toEqual({ Pharmacology: 0 })
    await deleteDeck('Pharmacology')
    expect((await getSettings()).newCardsPerDay).toEqual({})
  })
})

describe('the week ahead', () => {
  it('late reviews today, others on their day, and the shares of new cards until they run out', () => {
    const cards = [...many(4, { reps: 2, interval: 3 }), ...many(2, { reps: 2, interval: 3, due: day(2) }), card({ reps: 2, interval: 9, due: day(7) }), ...many(25)]
    const w = weekAhead(cards, [{ waiting: 25, started: 4, perDay: 10 }], now)
    expect(w.map((d) => d.due)).toEqual([4 + 6, 10, 2 + 9, 0, 0, 0, 0])
    expect(w[6].date).toBe(day(6))
  })
})

describe('a big library', () => {
  it('sends every review and every deck’s share first', () => {
    const cards = [...many(50), ...many(50, { deck: 'Anatomy' }), ...many(5, { reps: 2, interval: 30, due: day(20) }), ...many(10, { reps: 2, interval: 3, due: day(0) }), card({ reps: 1, interval: 1, due: day(1), startedOn: day(0), reviewedOn: day(0) })]
    const sent = cardsToSend(cards, 31, day(0))
    expect(sent).toHaveLength(31)
    expect(sent.slice(0, 10).every((c) => c.reps === 2 && c.due === day(0))).toBe(true)
    expect(sent[10].startedOn).toBe(day(0))
    expect(sent.filter((c) => c.reps === 0 && c.deck === 'Pharm')).toHaveLength(10)
    expect(sent.filter((c) => c.reps === 0 && c.deck === 'Anatomy')).toHaveLength(10)
    expect(cardsToSend(cards, 500)).toBe(cards)
  })
})

describe('where a card is from', () => {
  const doc = { id: 'doc1', title: 'L14', pages: [{ id: 'p1' }, { id: 'p2' }] } as unknown as OrbitDocument

  it('is kept with the card, only when there is a notebook', async () => {
    await addCards('A', [{ front: 'a', back: 'b', pageId: 'p2' }], 'doc1')
    await addCards('B', [{ front: 'a', back: 'b', pageId: 'p2' }])
    await addPictureCards('C', 'pic', [{ front: '', back: 'x' }], [], 'doc1', 'p1')
    const at = Object.fromEntries((await db.cards.toArray()).map((c) => [c.deck, `${c.documentId}/${c.pageId}`]))
    expect(at).toEqual({ A: 'doc1/p2', B: 'undefined/undefined', C: 'doc1/p1' })
  })

  it('goes out to an Anki file and comes back when the notebook is here', async () => {
    await db.documents.add(doc)
    await addCards('A', [{ front: 'a', back: 'b', pageId: 'p2' }, { front: 'c', back: 'd' }], 'doc1')
    const f = await exportAnkiDeck('A')
    const pkg = await readAnkiPackage(new Uint8Array(await f.arrayBuffer()), f.name)
    expect(pkg.cards.map((c) => [c.front, c.back])).toEqual([['a', 'b'], ['c', 'd']])
    await importAnkiCards(pkg, { keepProgress: true, into: 'Back' })
    const back = await db.cards.where('deck').equals('Back').sortBy('createdAt')
    expect(back[0]).toMatchObject({ documentId: 'doc1', pageId: 'p2' })
    expect(back[1].pageId).toBeUndefined()
    // a classmate's Orbit has no such notebook
    await db.documents.clear()
    await importAnkiCards(pkg, { keepProgress: true, into: 'Mate' })
    expect((await db.cards.where('deck').equals('Mate').toArray()).every((c) => !c.pageId && !c.documentId)).toBe(true)
  })

  it('a backup keeps the page, the first day and the deck’s number', async () => {
    await addCards('A', [{ front: 'a', back: 'b', pageId: 'p2' }], 'doc1')
    const [c] = await db.cards.toArray()
    await rateCard(c.id, 2)
    await setNewPerDay('A', 15)
    const b = await exportBackup()
    await Promise.all([db.cards.clear(), db.settings.clear()])
    await importBackup(new File([await b.arrayBuffer()], 'b.zip'))
    expect(await db.cards.get(c.id)).toMatchObject({ pageId: 'p2', documentId: 'doc1', startedOn: toDateKey() })
    expect((await getSettings()).newCardsPerDay).toEqual({ A: 15 })
  })
})

describe('study options', () => {
  const saved = async () => (await getSettings()).cardStudy ?? {}

  it('keeps only what differs from normal, one change at a time', async () => {
    await setStudyOptions('A', { order: 'random', count: 20 })
    await setStudyOptions('A', { show: 'mixed', which: 'hard' })
    expect(await saved()).toEqual({ A: { order: 'random', count: 20, show: 'mixed', which: 'hard' } })
    await setStudyOptions('A', { order: 'due', count: 0, show: 'front' })
    expect(await saved()).toEqual({ A: { which: 'hard' } })
    await setStudyOptions('A', { which: 'due' })
    expect(await saved()).toEqual({})
  })

  it('goes back to normal, leaves other decks alone and caps the number', async () => {
    await setStudyOptions('A', { count: 5000 })
    await setStudyOptions('B', { show: 'back' })
    expect(await saved()).toEqual({ A: { count: 999 }, B: { show: 'back' } })
    await setStudyOptions('A', null)
    expect(await saved()).toEqual({ B: { show: 'back' } })
  })

  it('follows a renamed deck and goes with a deleted one', async () => {
    await addCards('A', [{ front: 'a', back: 'b' }])
    await setStudyOptions('A', { order: 'deck' })
    await renameDeck('A', 'C')
    expect(await saved()).toEqual({ C: { order: 'deck' } })
    expect((await getSettings()).newCardsPerDay).toBeUndefined()
    await deleteDeck('C')
    expect(await saved()).toEqual({})
  })

  it('travels in a backup', async () => {
    await setStudyOptions('A', { count: 10 })
    const b = await exportBackup()
    await db.settings.clear()
    await importBackup(new File([await b.arrayBuffer()], 'b.zip'))
    expect(await saved()).toEqual({ A: { count: 10 } })
  })
})
