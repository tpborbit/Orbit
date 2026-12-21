// Opening an Orbit file: everything inside comes back, under new ids, with connectors and links intact.
import 'fake-indexeddb/auto'
import { describe, expect, it } from 'vitest'
import { db } from '../db/db'
import { importOrbitBundle } from './orbitFile'
import type { CanvasObject } from '../db/types'

const now = '2026-12-21T00:00:00.000Z'
const b64 = (a: number[]) => btoa(String.fromCharCode(...a))

describe('Orbit file', () => {
  it('brings back pages, items, files and recordings', async () => {
    const objects = [
      { id: 's1', ownerId: 'd:p1', type: 'image', x: 0, y: 0, width: 10, height: 10, rotation: 0, z: 1, locked: false, data: { fileId: 'img', naturalWidth: 10, naturalHeight: 10 }, createdAt: now, updatedAt: now },
      { id: 's2', ownerId: 'd:p2', type: 'stroke', x: 0, y: 0, width: 1, height: 1, rotation: 0, z: 2, locked: false, link: { pageId: 'p1' }, data: { tool: 'ballpoint', color: '#000', size: 2, opacity: 1, pressure: false, points: [0, 0, 0.5] }, createdAt: now, updatedAt: now },
      { id: 'c', ownerId: 'd:p1', type: 'connector', x: 0, y: 0, width: 1, height: 1, rotation: 0, z: 3, locked: false, data: { fromId: 's1', toId: 's2', color: '#000', arrow: false }, createdAt: now, updatedAt: now },
    ] as unknown as CanvasObject[]
    const doc = await importOrbitBundle({
      orbit: 1,
      doc: { id: 'd', title: 'Bundle', kind: 'pdf', fileId: 'pdf', pages: [{ id: 'p1', source: { kind: 'pdf', index: 0 }, width: 600, height: 800, rotation: 0 }, { id: 'p2', source: { kind: 'template', template: 'lined' }, width: 600, height: 800, rotation: 0 }], favorite: false, paper: 'white', isPlanner: false, createdAt: now, updatedAt: now },
      objects,
      recordings: [{ id: 'r', ownerKey: 'd', fileId: 'aud', title: 'Talk', startedAt: 0, durationMs: 5, createdAt: now, updatedAt: now }],
      files: [
        { id: 'pdf', name: 'a.pdf', type: 'application/pdf', b64: b64([37, 80, 68, 70]) },
        { id: 'img', name: 'a.png', type: 'image/png', b64: b64([1, 2]) },
        { id: 'aud', name: 'a.m4a', type: 'audio/mp4', b64: b64([3]) },
      ],
    })
    expect(doc.id).not.toBe('d')
    expect(doc.pages.map((p) => p.id)).not.toContain('p1')
    const pdf = await db.files.get(doc.fileId!)
    expect(Array.from(new Uint8Array(await pdf!.blob.arrayBuffer()))).toEqual([37, 80, 68, 70])
    const items = await db.canvasObjects.where('ownerId').startsWith(`${doc.id}:`).toArray()
    expect(items).toHaveLength(3)
    const img = items.find((o) => o.type === 'image')!
    expect(await db.files.get((img.data as { fileId: string }).fileId)).toBeTruthy()
    const conn = items.find((o) => o.type === 'connector')!.data as { fromId: string; toId: string }
    expect(conn.fromId).toBe(img.id)
    expect(conn.toId).toBe(items.find((o) => o.type === 'stroke')!.id)
    expect(items.find((o) => o.type === 'stroke')!.link?.pageId).toBe(doc.pages[0].id)
    const recs = await db.recordings.where('ownerKey').equals(doc.id).toArray()
    expect(recs).toHaveLength(1)
    expect(await db.files.get(recs[0].fileId)).toBeTruthy()
  })
})

describe('Orbit file (.orbit, for sharing)', () => {
  it('packs a notebook as "<title>.orbit" and opens it back, also renamed by a chat app', async () => {
    const { exportOrbitFile, readOrbitBundle, mayBeOrbitFile } = await import('./orbitFile')
    const d = { id: 'share-d', title: 'Seagrass / quiz', kind: 'notebook', pages: [{ id: 'sp1', source: { kind: 'template', template: 'lined' }, width: 600, height: 800, rotation: 0 }], favorite: false, paper: 'white', isPlanner: false, createdAt: now, updatedAt: now } as never
    await db.documents.put(d)
    await db.canvasObjects.put({ id: 'ss1', ownerId: 'share-d:sp1', type: 'stroke', x: 0, y: 0, width: 1, height: 1, rotation: 0, z: 1, locked: false, data: { tool: 'ballpoint', color: '#000', size: 2, opacity: 1, pressure: false, points: [0, 0, 0.5, 5, 5, 0.5] }, createdAt: now, updatedAt: now } as unknown as CanvasObject)
    const f = await exportOrbitFile(d)
    expect(f.name).toBe('Seagrass quiz.orbit.zip')
    // not a PDF: chat apps can't redraw it
    expect(new TextDecoder().decode(new Uint8Array(await f.slice(0, 5).arrayBuffer()))).not.toBe('%PDF-')
    const b = await readOrbitBundle(f)
    expect(b?.doc.title).toBe('Seagrass / quiz')
    expect(b?.objects).toHaveLength(1)
    // LINE may save it as "file_1.zip": still recognised by its first bytes
    const renamed = new File([await f.arrayBuffer()], 'file_1.zip', { type: 'application/zip' })
    expect(await mayBeOrbitFile(renamed)).toBe(true)
    expect((await readOrbitBundle(renamed))?.doc.id).toBe('share-d')
    expect(await mayBeOrbitFile(new File([new Uint8Array([1, 2, 3])], 'other.bin'))).toBe(false)
    // an ordinary zip (a backup, photos) isn't taken for an Orbit file
    const { zipSync } = await import('fflate')
    expect(await mayBeOrbitFile(new File([zipSync({ 'a.txt': new Uint8Array([1]) })], 'photos.zip'))).toBe(false)
  })
})
