// The iPad editor's kept saves are stored at the next start, without ever stepping an item back.
import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it, vi } from 'vitest'

const kept: { json: string } = { json: '[]' }
const acked: number[] = []
vi.mock('../../native', () => ({
  OrbitNative: {
    editorJournal: async () => kept,
    editorJournalAck: async ({ seq }: { seq: number }) => void acked.push(seq),
  },
  isIosApp: false,
  isAndroidApp: false,
  isNativeApp: false,
}))
vi.mock('./nativeEditor', async () => {
  const { db } = await import('../../db/db')
  return {
    applyNativeSave: async (json: string) => {
      const { put, del } = JSON.parse(json)
      if (put.length) await db.canvasObjects.bulkPut(put)
      if (del.length) await db.canvasObjects.bulkDelete(del)
      return put
    },
  }
})

const { db } = await import('../../db/db')
const { replayEditorJournal } = await import('./journal')

const stroke = (id: string, updatedAt: string, x = 0) =>
  ({ id, ownerId: 'd1:p1', type: 'stroke', x, y: 0, width: 1, height: 1, rotation: 0, z: 1, locked: false, data: {}, createdAt: updatedAt, updatedAt }) as never

describe('editor journal', () => {
  beforeEach(async () => {
    await db.delete()
    await db.open()
    acked.length = 0
  })

  it('stores writing that was never stored, and confirms every kept save', async () => {
    await db.canvasObjects.add(stroke('newer', '2026-12-21T05:00:00.000Z', 5))
    await db.canvasObjects.add(stroke('gone', '2026-12-21T01:00:00.000Z'))
    await db.canvasObjects.add(stroke('redrawn', '2026-12-21T06:00:00.000Z'))
    kept.json = JSON.stringify([
      { seq: 3, at: Date.parse('2026-12-21T02:00:00Z'), save: { put: [stroke('lost', '2026-12-21T02:00:00.000Z'), stroke('newer', '2026-12-21T02:00:00.000Z', 1)], del: ['gone'] } },
      { seq: 4, at: Date.parse('2026-12-21T03:00:00Z'), save: { put: [], del: ['redrawn'] } },
    ])
    const n = await replayEditorJournal()
    // the lost stroke comes back; the newer one keeps its place; the deletion made after "gone" applies,
    // the one older than "redrawn"'s last change doesn't
    expect(await db.canvasObjects.get('lost')).toBeTruthy()
    expect((await db.canvasObjects.get('newer'))?.x).toBe(5)
    expect(await db.canvasObjects.get('gone')).toBeUndefined()
    expect(await db.canvasObjects.get('redrawn')).toBeTruthy()
    expect(n).toBe(2)
    expect(acked).toEqual([3, 4])
  })

  it('nothing kept: nothing loaded or stored', async () => {
    kept.json = '[]'
    expect(await replayEditorJournal()).toBe(0)
  })
})
