import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it } from 'vitest'
import { db } from '../../db/db'
import type { Task } from '../../db/types'
import { exportAnkiDeck, readAnkiPackage } from './anki'
import { addPictureCards, cleanBoxes, deleteCard, deleteDeck, makeQuiz, renameDeck, saveCard } from './cards'
import { cardsInfo, examDecks } from './summary'

const file = (id: string) => db.files.add({ id, name: 'Flashcard.jpg', type: 'image/jpeg', size: 3, blob: new Blob([new Uint8Array([1, 2, 3])], { type: 'image/jpeg' }), createdAt: '' })
const boxes = [
  [0.1, 0.1, 0.2, 0.05],
  [0.5, 0.5, 0.2, 0.05],
]

describe('picture cards', () => {
  beforeEach(async () => {
    await Promise.all([db.cards.clear(), db.files.clear(), db.tasks.clear()])
    await file('pic')
  })

  it('one card per covered label, sharing the picture', async () => {
    expect(
      await addPictureCards(
        'Kidney',
        'pic',
        [
          { front: '', back: 'Loop of Henle', box: 0 },
          { front: '', back: '', box: 1 },
          { front: '', back: 'x', box: 7 },
        ],
        boxes,
        'doc',
      ),
    ).toBe(2)
    const cards = await db.cards.orderBy('id').toArray()
    expect(cards.map((c) => c.cover?.at).sort()).toEqual([0, 1])
    expect(cards.every((c) => c.frontImages?.[0] === 'pic' && c.cover?.boxes.length === 2 && c.documentId === 'doc' && c.source === 'picture')).toBe(true)
  })

  it('boxes stay inside the picture; anything odd is refused', () => {
    expect(cleanBoxes([[-0.1, 0.9, 0.3, 0.3]])).toEqual([[0, 0.9, 0.2, 0.1]])
    expect(cleanBoxes([[0, 0, 0, 0.1]])).toBeNull()
    expect(cleanBoxes([[0, 0, Number.NaN, 0.1]])).toBeNull()
    expect(cleanBoxes('x')).toBeNull()
  })

  it('the picture goes only with its last card, and other files stay', async () => {
    await file('notes')
    await addPictureCards(
      'Kidney',
      'pic',
      [
        { front: '', back: 'a', box: 0 },
        { front: '', back: 'b', box: 1 },
      ],
      boxes,
    )
    const [a] = await db.cards.toArray()
    await deleteCard(a.id)
    expect(await db.files.get('pic')).toBeTruthy()
    await deleteDeck('Kidney')
    expect(await db.files.get('pic')).toBeUndefined()
    expect(await db.files.get('notes')).toBeTruthy()
  })

  it('the question can change while the answer is the picture alone', async () => {
    await addPictureCards('Kidney', 'pic', [{ front: 'Name it', back: '' }], [])
    const [c] = await db.cards.toArray()
    await saveCard(c.id, 'Which cell?', '')
    expect((await db.cards.get(c.id))?.front).toBe('Which cell?')
  })

  it('a quiz asks only cards with a word to choose', () => {
    const q = makeQuiz(['a', 'b', 'c', 'd', ''].map((back, i) => ({ id: String(i), front: 'What’s covered here?', back })))
    expect(q.map((x) => x.id).sort()).toEqual(['0', '1', '2', '3'])
    expect(q.every((x) => !x.options.includes(''))).toBe(true)
  })

  it('an Anki export never shows the answer on the question side', async () => {
    await addPictureCards('Kidney', 'pic', [{ front: '', back: 'Loop of Henle', box: 0 }], boxes)
    const f = await exportAnkiDeck('Kidney')
    const back = await readAnkiPackage(new Uint8Array(await f.arrayBuffer()), f.name)
    // (pictures can't be drawn in this test: the question has none, rather than an uncovered one)
    expect(back.cards[0].frontImages).toEqual([])
    expect(back.cards[0].backImages).toHaveLength(1)
  })
})

describe('an exam’s decks', () => {
  const exam = { id: 'e', title: 'สอบ Pharmacology', tags: ['exam'], dueDate: '2026-12-31', status: 'todo', description: '' } as unknown as Task

  it('the chosen ones, or those named like it', () => {
    expect(examDecks(exam, ['Anatomy', 'Pharmacology L14'])).toEqual(['Pharmacology L14'])
    expect(examDecks({ ...exam, tags: ['exam', 'deck:Anatomy'] }, ['Anatomy', 'Pharmacology L14'])).toEqual(['Anatomy'])
  })

  it('cards a day: never learnt, or due again before the exam', () => {
    const card = (over: object) => ({
      id: Math.random().toString(),
      deck: 'Pharmacology L14',
      front: 'f',
      back: 'b',
      due: '2026-12-21',
      interval: 0,
      ease: 2.5,
      reps: 0,
      lapses: 0,
      createdAt: '',
      updatedAt: '',
      ...over,
    })
    const cards = [...Array.from({ length: 21 }, () => card({})), card({ reps: 3, interval: 5, due: '2026-12-26' }), card({ reps: 5, interval: 40, due: '2027-01-20' })]
    const study = { ...exam, id: 's', tags: ['exam-prep'], description: 'exam:e', dueDate: '2026-12-20' } as Task
    const e = cardsInfo(cards, [exam, study], new Date(2026, 11, 21, 9)).exams[0]
    expect(e.decks).toEqual([{ deck: 'Pharmacology L14', left: 22 }])
    expect(e).toMatchObject({ days: 10, cardsPerDay: 3, missed: 1 })
  })

  it('a renamed deck keeps its exam and study task', async () => {
    await db.tasks.clear()
    await db.tasks.bulkAdd([
      { ...exam, tags: ['exam', 'deck:ANS'] },
      { ...exam, id: 's', title: 'Practise cards: ANS', tags: ['exam-prep', 'deck:ANS'] },
    ])
    await renameDeck('ANS', 'Autonomic')
    expect((await db.tasks.get('e'))?.tags).toEqual(['exam', 'deck:Autonomic'])
    expect((await db.tasks.get('s'))?.title).toBe('Practise cards: Autonomic')
  })
})
