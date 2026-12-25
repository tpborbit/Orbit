import 'fake-indexeddb/auto'
import { beforeAll, describe, expect, it, vi } from 'vitest'
import type { OrbitDocument } from '../../db/types'

vi.mock('react-konva', () => ({ Layer: 'layer', Stage: 'stage' }))
vi.mock('../../canvas/nodes', () => ({ ObjectNode: 'node' }))
vi.mock('../../canvas/text', () => ({ loadTextFonts: async () => {} }))
vi.mock('react-dom/client', () => ({ createRoot: () => ({}) }))
import { db } from '../../db/db'
import { canvasData, listsFor } from './snapshots'

const doc = { id: 'd0', title: 'A', kind: 'notebook', pages: [], paper: 'white', favorite: false, createdAt: '', updatedAt: '' } as unknown as OrbitDocument

describe('canvasData: only the lists the items need', () => {
  beforeAll(async () => {
    const base = { createdAt: '2026-12-25T00:00:00.000Z', updatedAt: '2026-12-25T00:00:00.000Z' }
    await db.tasks.add({ id: 't1', title: 'Read L8', status: 'todo', projectId: 'p1', subtasks: [], tags: [], ...base } as never)
    await db.projects.add({ id: 'p1', name: 'Pharmacology', ...base } as never)
    await db.notes.add({ id: 'n1', title: 'Note', body: 'x', ...base } as never)
    await db.documents.add(doc)
  })

  it('reads nothing for ink, text and pictures', async () => {
    const read = vi.spyOn(db.documents, 'toArray')
    const d = await canvasData(doc, [{ type: 'stroke' }, { type: 'text' }, { type: 'image' }])
    expect([d.tasks.size, d.projects.size, d.notes.size, d.documents.size]).toEqual([0, 0, 0, 0])
    expect(read).not.toHaveBeenCalled()
    read.mockRestore()
  })

  it('a task card gets its task and its project', async () => {
    const d = await canvasData(doc, [{ type: 'stroke' }, { type: 'task' }])
    expect(d.tasks.get('t1')?.title).toBe('Read L8')
    expect(d.projects.get('p1')?.name).toBe('Pharmacology')
    expect(d.allTasks).toHaveLength(1)
    expect(d.notes.size).toBe(0)
  })

  it('everything without a list of items, for a page on a board, and for a kind it doesn’t know', async () => {
    const d = await canvasData(doc)
    expect([d.tasks.size, d.projects.size, d.notes.size, d.documents.size]).toEqual([1, 1, 1, 1])
    expect(listsFor([{ type: 'pdfPage' }])).toEqual(listsFor())
    expect(listsFor([{ type: 'something new' }])).toEqual(listsFor())
  })
})
