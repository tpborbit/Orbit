// Full backup → restore gives back everything, byte for byte (files and notebook versions included).
import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it } from 'vitest'
import { db } from '../db/db'
import { addFromBackup, exportBackup, importBackup } from './backup'

const now = '2026-12-21T00:00:00.000Z'
const bytes = (n: number, seed: number) => Uint8Array.from({ length: n }, (_, i) => (i * 31 + seed) % 256)
const blobBytes = async (b: Blob) => Array.from(new Uint8Array(await b.arrayBuffer()))

async function seed() {
  await db.documents.add({ id: 'd1', title: 'Pharmacology', kind: 'notebook', pages: [{ id: 'p1', source: { kind: 'pdf', index: 0, fileId: 'f1' }, width: 960, height: 540, rotation: 0 }], favorite: true, paper: 'white', isPlanner: false, folderId: 'fo1', createdAt: now, updatedAt: now })
  await db.folders.add({ id: 'fo1', name: 'Year 2', parentId: null, createdAt: now, updatedAt: now } as never)
  await db.canvasObjects.bulkAdd([
    { id: 'o1', ownerId: 'd1:p1', type: 'stroke', x: 1, y: 2, width: 3, height: 4, rotation: 0, z: 1, locked: false, data: { tool: 'ballpoint', color: '#123456', size: 2, opacity: 1, pressure: true, points: [0, 0, 0.5, 3, 4, 0.7] }, createdAt: now, updatedAt: now },
    { id: 'o2', ownerId: 'd1:p1', type: 'text', x: 10, y: 20, width: 100, height: 30, rotation: 0, z: 2, locked: false, data: { variant: 'text', text: 'ภาวะพึ่งพาอาศัย 🐤', fontSize: 14, color: '#000', fill: '', align: 'left', bold: false }, createdAt: now, updatedAt: now },
  ] as never)
  await db.tasks.add({ id: 't1', title: 'Read L8', status: 'todo', createdAt: now, updatedAt: now } as never)
  await db.files.add({ id: 'f1', name: 'L8.pdf', type: 'application/pdf', size: 5000, createdAt: now, blob: new Blob([bytes(5000, 7)], { type: 'application/pdf' }) })
  await db.recordings.add({ id: 'r1', ownerKey: 'd1', fileId: 'f1', title: 'Lecture', startedAt: 1, durationMs: 60000, createdAt: now, updatedAt: now } as never)
  await db.versions.add({ id: 'v1', docId: 'd1', at: 1000, title: 'Pharmacology', pages: 1, changed: 2, gz: true, blob: new Blob([bytes(300, 3)], { type: 'application/gzip' }) })
}

describe('backup', () => {
  beforeEach(async () => {
    await db.delete()
    await db.open()
  })

  it('restores every record, file and notebook version exactly', async () => {
    await seed()
    const before = {
      documents: await db.documents.toArray(),
      objects: await db.canvasObjects.toArray(),
      tasks: await db.tasks.toArray(),
      folders: await db.folders.toArray(),
      recordings: await db.recordings.toArray(),
    }
    const backup = await exportBackup()
    // everything changes or goes after the backup
    await db.documents.update('d1', { title: 'Changed' })
    await db.canvasObjects.delete('o1')
    await db.files.clear()
    await db.versions.clear()
    await db.tasks.add({ id: 't2', title: 'Later', status: 'todo', createdAt: now, updatedAt: now } as never)

    await importBackup(new File([backup], 'orbit-backup.zip'))
    expect(await db.documents.toArray()).toEqual(before.documents)
    expect(await db.canvasObjects.toArray()).toEqual(before.objects)
    expect(await db.tasks.toArray()).toEqual(before.tasks)
    expect(await db.folders.toArray()).toEqual(before.folders)
    expect(await db.recordings.toArray()).toEqual(before.recordings)
    const f = (await db.files.get('f1'))!
    expect(f.name).toBe('L8.pdf')
    expect(await blobBytes(f.blob)).toEqual(Array.from(bytes(5000, 7)))
    const v = (await db.versions.get('v1'))!
    expect(v.changed).toBe(2)
    expect(await blobBytes(v.blob)).toEqual(Array.from(bytes(300, 3)))
  })

  it('a broken backup changes nothing', async () => {
    await seed()
    await expect(importBackup(new File([new Uint8Array([1, 2, 3])], 'bad.zip'))).rejects.toThrow()
    expect(await db.documents.count()).toBe(1)
    expect(await db.files.count()).toBe(1)
  })

  it('adding a kept backup brings back only what is missing and changes nothing here', async () => {
    await seed()
    const kept = await exportBackup()
    // another account takes over: the device is emptied, then has its own notebook and an edited task
    for (const t of ['documents', 'canvasObjects', 'tasks', 'files', 'folders', 'recordings'] as const) await db.table(t).clear()
    await db.documents.add({ id: 'd2', title: 'New account', kind: 'notebook', pages: [], favorite: false, paper: 'white', isPlanner: false, createdAt: now, updatedAt: now })
    await db.tasks.add({ id: 't1', title: 'Edited here', status: 'done', createdAt: now, updatedAt: now } as never)
    const n = await addFromBackup(kept)
    expect((await db.documents.toArray()).map((d) => d.id).sort()).toEqual(['d1', 'd2'])
    expect((await db.tasks.get('t1'))?.title).toBe('Edited here')
    expect(await db.canvasObjects.count()).toBe(2)
    expect(await blobBytes((await db.files.get('f1'))!.blob)).toEqual(Array.from(bytes(5000, 7)))
    expect(n).toBeGreaterThanOrEqual(5)
    // twice: nothing more to add
    expect(await addFromBackup(kept)).toBe(0)
  })
})
