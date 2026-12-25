// Recycle Bin, Duplicate and deleting: nothing the owner can still reach is ever erased.
import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it } from 'vitest'
import { db } from './db'
import { deleteDocument, duplicateDocument } from './repo'
import { purgeExpired, purgeTrash, restoreTrash, trashDocument, trashRecording } from './trash'
import type { CanvasObject, OrbitDocument } from './types'

const now = '2026-12-21T00:00:00.000Z'
const doc = (id: string, fileId = 'pdf1'): OrbitDocument => ({
  id,
  title: 'Notes ' + id,
  kind: 'pdf',
  fileId,
  pages: [
    { id: `${id}p1`, source: { kind: 'pdf', index: 0 }, width: 600, height: 800, rotation: 0 },
    { id: `${id}p2`, source: { kind: 'pdf', index: 1 }, width: 600, height: 800, rotation: 0 },
  ],
  favorite: false,
  paper: 'white',
  isPlanner: false,
  createdAt: now,
  updatedAt: now,
})
const item = (id: string, ownerId: string, extra: Partial<CanvasObject> = {}): CanvasObject =>
  ({ id, ownerId, type: 'stroke', x: 0, y: 0, width: 1, height: 1, rotation: 0, z: 1, locked: false, data: { tool: 'ballpoint', color: '#000', size: 2, opacity: 1, pressure: false, points: [0, 0, 0.5] }, createdAt: now, updatedAt: now, ...extra }) as CanvasObject
const pdf = () => db.files.add({ id: 'pdf1', name: 'L8.pdf', type: 'application/pdf', size: 3, blob: new Blob([new Uint8Array([1, 2, 3])]), createdAt: now })

describe('deleting and the Recycle Bin', () => {
  beforeEach(async () => {
    await db.delete()
    await db.open()
  })

  it('a notebook in the bin comes back with its ink and PDF', async () => {
    await pdf()
    const a = doc('a')
    await db.documents.add(a)
    await db.canvasObjects.add(item('i1', 'ap1'.replace('ap1', 'a:ap1')))
    await trashDocument(a)
    expect(await db.documents.get('a')).toBeUndefined()
    await restoreTrash((await db.trash.toArray())[0])
    expect(await db.documents.get('a')).toBeTruthy()
    expect(await db.canvasObjects.count()).toBe(1)
    expect(await db.files.get('pdf1')).toBeTruthy()
  })

  it('a notebook deleted here but written in on another device keeps its ink when the bin is emptied', async () => {
    await pdf()
    await db.documents.add(doc('a'))
    await db.canvasObjects.add(item('i1', 'a:ap1'))
    await trashDocument(doc('a'))
    // sync brings the other device's newer notebook back: it's in the library and in the bin
    await db.documents.add({ ...doc('a'), title: 'Written in since' })
    const t = (await db.trash.toArray())[0]
    await purgeExpired(Date.now() + 40 * 864e5)
    expect(await db.trash.get(t.id)).toBeUndefined()
    expect(await db.canvasObjects.get('i1')).toBeTruthy()
    // and Restore never puts the older copy over it
    await db.trash.add(t)
    await restoreTrash(t)
    expect((await db.documents.get('a'))?.title).toBe('Written in since')
  })

  it('in the bin twice (deleted on two devices): erasing one entry leaves the other whole', async () => {
    await pdf()
    await db.documents.add(doc('a'))
    await db.canvasObjects.add(item('i1', 'a:ap1'))
    await trashDocument(doc('a'))
    const [t] = await db.trash.toArray()
    await db.trash.add({ ...t, id: 'other' })
    await purgeTrash(t)
    expect(await db.canvasObjects.get('i1')).toBeTruthy()
    await purgeTrash((await db.trash.get('other'))!)
    expect(await db.canvasObjects.count()).toBe(0)
  })

  it('deleting keeps the pages added since the list was read', async () => {
    const old = doc('a')
    await db.documents.add({ ...old, pages: [...old.pages, { id: 'ap3', source: { kind: 'template', template: 'lined' }, width: 600, height: 800, rotation: 0 }] })
    await trashDocument(old)
    await restoreTrash((await db.trash.toArray())[0])
    expect((await db.documents.get('a'))?.pages).toHaveLength(3)
  })

  it('erasing one notebook keeps a PDF that a notebook in the bin still uses', async () => {
    await pdf()
    const a = doc('a')
    const b = doc('b')
    await db.documents.bulkAdd([a, b])
    await trashDocument(b)
    await deleteDocument(a)
    expect(await db.files.get('pdf1')).toBeTruthy()
    await restoreTrash((await db.trash.toArray())[0])
    expect((await db.documents.get('b'))?.fileId).toBe('pdf1')
  })

  it('emptying the bin after 30 days keeps files other notebooks use, and only then', async () => {
    await pdf()
    const a = doc('a')
    const b = doc('b')
    await db.documents.bulkAdd([a, b])
    await trashDocument(a)
    await purgeExpired(Date.now() + 31 * 86_400_000)
    expect(await db.trash.count()).toBe(0)
    expect(await db.files.get('pdf1')).toBeTruthy()
    await trashDocument(b)
    await purgeExpired(Date.now() + 5 * 86_400_000)
    expect(await db.trash.count()).toBe(1)
    await purgeTrash((await db.trash.toArray())[0])
    expect(await db.files.get('pdf1')).toBeUndefined()
  })

  it('a duplicated notebook keeps its connectors, page links, groups and recordings working', async () => {
    await pdf()
    const a = doc('a')
    await db.documents.add(a)
    await db.canvasObjects.bulkAdd([
      item('s1', 'a:ap1', { groupId: 'g1' }),
      item('s2', 'a:ap1', { groupId: 'g1' }),
      item('c1', 'a:ap1', { type: 'connector', data: { fromId: 's1', toId: 's2', color: '#000', arrow: true } } as Partial<CanvasObject>),
      item('l1', 'a:ap2', { link: { pageId: 'ap1' } }),
    ])
    await db.files.add({ id: 'aud1', name: 'r.m4a', type: 'audio/mp4', size: 1, blob: new Blob([new Uint8Array([9])]), createdAt: now })
    await db.recordings.add({ id: 'r1', ownerKey: 'a', fileId: 'aud1', title: 'Lecture', startedAt: 0, durationMs: 1000, createdAt: now, updatedAt: now } as never)
    const copy = await duplicateDocument(a)
    const items = await db.canvasObjects.where('ownerId').startsWith(`${copy.id}:`).toArray()
    expect(items).toHaveLength(4)
    const byOld = (pred: (o: CanvasObject) => boolean) => items.find(pred)!
    const conn = byOld((o) => o.type === 'connector')
    const strokes = items.filter((o) => o.type === 'stroke' && o.groupId)
    expect(strokes.map((o) => o.id).sort()).toEqual([(conn.data as { fromId: string }).fromId, (conn.data as { toId: string }).toId].sort())
    expect(strokes[0].groupId).toBe(strokes[1].groupId)
    expect(strokes[0].groupId).not.toBe('g1')
    expect(byOld((o) => !!o.link).link?.pageId).toBe(copy.pages[0].id)
    const recs = await db.recordings.where('ownerKey').equals(copy.id).toArray()
    expect(recs).toHaveLength(1)
    // removing the copy's recording for good keeps the original's audio
    await trashRecording(recs[0])
    await purgeTrash((await db.trash.toArray())[0])
    expect(await db.files.get('aud1')).toBeTruthy()
  })
})
