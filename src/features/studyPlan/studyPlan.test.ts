import 'fake-indexeddb/auto'
import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest'
import type { Task } from '../../db/types'

// the owner's days: Bangkok, whatever the machine is set to
const TZ = process.env.TZ
beforeAll(() => {
  process.env.TZ = 'Asia/Bangkok'
})
afterAll(() => {
  process.env.TZ = TZ
})
vi.mock('../../components/glass/toast', () => ({ toast: vi.fn() }))

const { db } = await import('../../db/db')
const { catchUp, catchUpExams, movedText, planExam, undoCatchUp } = await import('./studyPlan')
const { upToDate } = await import('./autoCatchUp')

const task = (id: string, dueDate: string, more: Partial<Task> = {}): Task => ({
  id,
  title: id,
  description: 'exam:e',
  status: 'todo',
  priority: 'medium',
  dueDate,
  manualMinutes: 0,
  tags: ['exam-prep'],
  subtasks: [],
  documentId: `doc-${id}`,
  createdAt: '2026-12-01T00:00:00.000Z',
  updatedAt: '2026-12-01T00:00:00.000Z',
  ...more,
})
const exam = (dueDate: string, more: Partial<Task> = {}) => task('e', dueDate, { title: 'Pharmacology', description: '', tags: ['exam'], documentId: undefined, ...more })
// 21 Dec 2026, 10:00 in Bangkok
const now = new Date('2026-12-21T03:00:00Z')
const to = (ts: Task[], at = now) => Object.fromEntries(catchUp(ts, at).map((m) => [m.id, m.to]))

describe('a missed study day', () => {
  it('goes to the emptiest days left; what is ahead stays put', () => {
    const plan = [exam('2026-12-26'), task('a', '2026-12-19'), task('b', '2026-12-20'), task('c', '2026-12-21'), task('d', '2026-12-23')]
    // days left: 21, 22, 23, 24 (25 is for revising)
    expect(to(plan)).toEqual({ a: '2026-12-22', b: '2026-12-24' })
  })
  it('leaves done, cancelled and other tasks alone', () => {
    expect(to([exam('2026-12-30'), task('a', '2026-12-19', { status: 'done' }), task('b', '2026-12-19', { status: 'cancelled' }), task('c', '2026-12-19', { description: 'groceries' })])).toEqual({})
  })
  it('keeps revising for the day before, and today when the exam is today or tomorrow', () => {
    const revise = task('r', '2026-12-20', { documentId: undefined })
    expect(to([exam('2026-12-24'), revise])).toEqual({ r: '2026-12-23' })
    expect(to([exam('2026-12-22'), revise, task('a', '2026-12-20')])).toEqual({ r: '2026-12-21', a: '2026-12-21' })
    expect(to([exam('2026-12-21'), revise, task('a', '2026-12-20')])).toEqual({ r: '2026-12-21', a: '2026-12-21' })
  })
  it('a deck task is study, not the revising day', () => {
    expect(to([exam('2026-12-24'), task('k', '2026-12-20', { documentId: undefined, tags: ['exam-prep', 'deck:ANS'] })])).toEqual({ k: '2026-12-21' })
  })
  it('an exam that came forward pulls its study before it; one that is over changes nothing', () => {
    expect(to([exam('2026-12-23'), task('a', '2026-12-28')])).toEqual({ a: '2026-12-21' })
    expect(to([exam('2026-12-20'), task('a', '2026-12-19')])).toEqual({})
    expect(to([exam('2026-12-30', { status: 'done' }), task('a', '2026-12-19')])).toEqual({})
  })
  it('counts the study of other exams, and gives every device the same answer', () => {
    const list = [exam('2026-12-24'), exam('2026-12-25', { id: 'f', title: 'Anatomy' }), task('x', '2026-12-21', { description: 'exam:f' }), task('b', '2026-12-20'), task('a', '2026-12-20')]
    expect(to(list)).toEqual({ a: '2026-12-22', b: '2026-12-21' })
    expect(to([...list].reverse())).toEqual(to(list))
  })
  it('the day changes at midnight in Bangkok, not in London', () => {
    const plan = [exam('2026-12-30'), task('a', '2026-12-21')]
    expect(to(plan, new Date('2026-12-21T16:59:00Z'))).toEqual({}) // 23:59
    expect(to(plan, new Date('2026-12-21T17:01:00Z'))).toEqual({ a: '2026-12-22' }) // 00:01 on the 22nd
  })
  it('running it again changes nothing', () => {
    const plan = [exam('2026-12-26'), task('a', '2026-12-10'), task('b', '2026-12-20')]
    const moved = plan.map((t) => ({ ...t, dueDate: catchUp(plan, now).find((m) => m.id === t.id)?.to ?? t.dueDate }))
    expect(catchUp(moved, now)).toEqual([])
  })
})

describe('waits for today’s sync', () => {
  const s = { authChecked: true, user: { id: 'u' }, state: 'idle', lastSync: now.getTime() as number | null }
  it('signed in: only after a sync today', () => {
    expect(upToDate(s, now)).toBe(true)
    expect(upToDate({ ...s, lastSync: null }, now)).toBe(false)
    expect(upToDate({ ...s, state: 'offline' }, now)).toBe(false)
    expect(upToDate(s, new Date('2026-12-21T17:01:00Z'))).toBe(false)
  })
  it('signed out: at once, when that is known', () => {
    expect(upToDate({ ...s, user: null, state: 'off', lastSync: null }, now)).toBe(true)
    expect(upToDate({ ...s, user: null, authChecked: false }, now)).toBe(false)
  })
})

describe('in the database', () => {
  beforeEach(async () => {
    await db.tasks.clear()
  })
  it('moves, and Undo puts back only what is untouched', async () => {
    await db.tasks.bulkAdd([exam('2026-12-26'), task('a', '2026-12-19'), task('b', '2026-12-20')])
    const moves = await catchUpExams(now)
    expect(movedText(moves)).toBe('2 study tasks moved to the days left before Pharmacology')
    expect((await db.tasks.get('a'))?.dueDate).toBe('2026-12-21')
    await db.tasks.update('b', { status: 'done' })
    await undoCatchUp(moves)
    expect((await db.tasks.get('a'))?.dueDate).toBe('2026-12-19')
    expect(await db.tasks.get('b')).toMatchObject({ dueDate: '2026-12-22', status: 'done' })
  })
  it('plans decks too, once, and links them to the exam', async () => {
    await db.tasks.add(exam('2026-12-26'))
    expect(await planExam('e', [], now, ['ANS drugs'])).toBe(2)
    expect(await planExam('e', [], now, ['ANS drugs'])).toBe(0)
    expect((await db.tasks.get('e'))?.tags).toEqual(['exam', 'deck:ANS drugs'])
    const t = await db.tasks.filter((x) => x.tags.includes('exam-prep')).toArray()
    expect(t.map((x) => [x.title, x.dueDate]).sort()).toEqual([
      ['Practise cards: ANS drugs', '2026-12-22'],
      ['Revise everything for Pharmacology', '2026-12-25'],
    ])
  })
})
