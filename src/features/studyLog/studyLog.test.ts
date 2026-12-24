import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it } from 'vitest'
import { db } from '../../db/db'
import { addLearned, recentLearned, removeLearned } from './studyLog'
import { toDateKey } from '../../lib/util'

describe('study log', () => {
  beforeEach(async () => {
    await db.dayPlans.clear()
  })

  it('keeps lines on the day, without touching the day plan', async () => {
    const today = toDateKey()
    await db.dayPlans.put({ date: today, priorityTaskIds: ['t1'], notes: 'planner note', docId: 'd1', updatedAt: '' })
    await addLearned('  Atropine   blocks muscarinic receptors ')
    await addLearned('Beta-2 agonists relax the airways')
    const p = await db.dayPlans.get(today)
    expect(p?.learned).toEqual(['Atropine blocks muscarinic receptors', 'Beta-2 agonists relax the airways'])
    expect(p?.priorityTaskIds).toEqual(['t1'])
    expect(p?.notes).toBe('planner note')
    expect(p?.docId).toBe('d1')
  })

  it('ignores empty lines and removes one by its place', async () => {
    const today = toDateKey()
    await addLearned('   ')
    expect(await db.dayPlans.get(today)).toBeUndefined()
    await addLearned('one')
    await addLearned('two')
    await removeLearned(today, 0)
    expect((await db.dayPlans.get(today))?.learned).toEqual(['two'])
  })

  it('lists recent days newest first', async () => {
    const y = toDateKey(new Date(Date.now() - 86_400_000))
    await addLearned('older', y)
    await addLearned('newer')
    const r = await recentLearned()
    expect(r.map((d) => d.items[0])).toEqual(['newer', 'older'])
  })

  it('the day’s board keeps what was learned, the notes and the day’s notebook', async () => {
    const { getDayBoard } = await import('../../db/repo')
    await db.dayPlans.put({ date: '2026-12-24', priorityTaskIds: ['t'], notes: 'n', docId: 'nb', learned: ['one'], updatedAt: '' })
    const b = await getDayBoard('2026-12-24')
    expect(await db.dayPlans.get('2026-12-24')).toMatchObject({ priorityTaskIds: ['t'], notes: 'n', docId: 'nb', learned: ['one'], boardId: b.id })
  })

  it('two lines added at once are both kept', async () => {
    await Promise.all([addLearned('a', '2026-12-23'), addLearned('b', '2026-12-23')])
    expect((await db.dayPlans.get('2026-12-23'))?.learned).toEqual(['a', 'b'])
  })
})
