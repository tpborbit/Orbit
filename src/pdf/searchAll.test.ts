// Search in every notebook: typed text, and words typed in My handwriting (kept with their ink), each found once.
import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it } from 'vitest'
import { db } from '../db/db'
import type { CanvasObject, OrbitDocument } from '../db/types'
import { searchEverything } from './searchAll'

const page = { id: 'p1', width: 595, height: 842, source: { kind: 'blank' } }
const at = '2026-12-24T00:00:00.000Z'
const obj = (id: string, type: string, data: unknown, groupId?: string) =>
  ({ id, ownerId: 'd1:p1', type, x: 0, y: 0, width: 10, height: 10, rotation: 0, z: 1, locked: false, data, groupId, createdAt: at, updatedAt: at }) as unknown as CanvasObject

describe('searchEverything', () => {
  beforeEach(async () => {
    await db.documents.clear()
    await db.canvasObjects.clear()
    await db.documents.put({ id: 'd1', title: 'Pharm', pages: [page], createdAt: at, updatedAt: at } as unknown as OrbitDocument)
  })
  it('finds words typed in My handwriting once, though several strokes carry them', async () => {
    const typed = { d: { text: 'กินยา after meals' } }
    await db.canvasObjects.bulkPut([
      obj('a', 'stroke', { points: [], typed }, 'g'),
      obj('b', 'stroke', { points: [], typed }, 'g'),
      obj('c', 'stroke', { points: [] }, 'g'),
      obj('t', 'text', { text: 'before meals' }),
    ])
    const hits = await searchEverything('meals', () => {}, () => false)
    expect(hits?.map((h) => [h.kind, h.snippet])).toEqual(expect.arrayContaining([['text', 'กินยา after meals'], ['text', 'before meals']]))
    expect(hits).toHaveLength(2)
    expect(await searchEverything('กินยา', () => {}, () => false)).toHaveLength(1)
  })
})
