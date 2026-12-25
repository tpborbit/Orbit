// A notebook file added into an open notebook brings everything along: pages, writing and voice recordings.
import 'fake-indexeddb/auto'
import { expect, it, vi } from 'vitest'
vi.stubGlobal('localStorage', { getItem: () => null, setItem: () => {}, removeItem: () => {} })
vi.stubGlobal('window', globalThis)
vi.stubGlobal('addEventListener', () => {})
vi.stubGlobal('matchMedia', () => ({ matches: false, addEventListener: () => {}, removeEventListener: () => {} }))
vi.mock('../components/glass', () => ({}))
vi.mock('../features/folders/folders', () => ({}))
vi.mock('./pdf', () => ({ PdfError: class extends Error {}, MAX_PDF_BYTES: 5e8 }))
const { db } = await import('../db/db')
const { exportOrbitFile } = await import('../import/orbitFile')
const { importIntoDoc } = await import('./ImportDialog')

const T = '2026-12-25T00:00:00.000Z'
const page = (id: string) => ({ id, source: { kind: 'template', template: 'lined' }, width: 595, height: 842, rotation: 0 })
const doc = (id: string) => ({ id, title: id, kind: 'notebook', pages: [page(`${id}p`)], favorite: false, paper: 'white', isPlanner: false, createdAt: T, updatedAt: T }) as never

it('its recordings play in the notebook it was added to', async () => {
  await db.documents.bulkAdd([doc('mine'), doc('friend')])
  await db.canvasObjects.add({ id: 's', ownerId: 'friend:friendp', type: 'stroke', x: 1, y: 1, width: 1, height: 1, rotation: 0, z: 1, locked: false, data: {}, createdAt: T, updatedAt: T } as never)
  await db.files.add({ id: 'a', name: 'a.m4a', type: 'audio/mp4', size: 3, blob: new Blob([new Uint8Array([1, 2, 3])]), createdAt: T })
  await db.recordings.add({ id: 'r', ownerKey: 'friend', fileId: 'a', title: 'Lecture', startedAt: 1, durationMs: 5, createdAt: T, updatedAt: T } as never)
  const file = await exportOrbitFile((await db.documents.get('friend'))!)
  await importIntoDoc(file, 'mine', 'minep', 'after')
  const mine = (await db.documents.get('mine'))!
  expect(mine.pages).toHaveLength(2)
  expect(await db.canvasObjects.where('ownerId').equals(`mine:${mine.pages[1].id}`).count()).toBe(1)
  expect((await db.recordings.where('ownerKey').equals('mine').toArray()).map((r) => r.title)).toEqual(['Lecture'])
  expect(await db.documents.count()).toBe(2)
})
