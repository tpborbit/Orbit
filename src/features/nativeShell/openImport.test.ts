// A file imported as a notebook: blank at once, then its pages; nothing left behind when it fails.
import 'fake-indexeddb/auto'
import { beforeEach, expect, it, vi } from 'vitest'
const kept = new Map<string, string>()
vi.stubGlobal('localStorage', { getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => void kept.set(k, v), removeItem: (k: string) => void kept.delete(k) })
vi.stubGlobal('window', globalThis)
const heard: { type: string; detail: Record<string, unknown> }[] = []
vi.stubGlobal('dispatchEvent', (e: CustomEvent) => (heard.push({ type: e.type, detail: e.detail }), true))
vi.mock('../nativeEditor/nativeEditor', () => ({ forgetWarm: () => {} }))
const T = '2026-12-29T00:00:00.000Z'
let make: (say?: (w: string, p?: number) => void) => Promise<unknown>
vi.mock('../../pdf/ImportDialog', () => ({ importAnyFile: (_f: File, _folder: string, o: { onProgress?: (w: string, p?: number) => void }) => make(o.onProgress) }))
const { db } = await import('../../db/db')
const { importOpened, opensFirst, clearLeftImports } = await import('./openImport')
const { importingNow } = await import('../nativeEditor/importState')

const pdf = () =>
  (make = async (say) => {
    say?.('Page 2 of 2', 0.9)
    const d = { id: 'tmp', title: 'Kidney lecture', kind: 'pdf', fileId: 'file', pages: [1, 2].map((n) => ({ id: `p${n}`, source: { kind: 'pdf', index: n - 1 }, width: 700, height: 500, rotation: 0 })), favorite: false, paper: 'white', isPlanner: false, createdAt: T, updatedAt: T }
    await db.documents.add(d as never)
    await db.canvasObjects.add({ id: 's', ownerId: 'tmp:p2', type: 'stroke', x: 1, y: 1, width: 1, height: 1, rotation: 0, z: 1, locked: false, data: {}, createdAt: T, updatedAt: T } as never)
    return { doc: d, board: null }
  })
beforeEach(async () => {
  await Promise.all([db.documents.clear(), db.canvasObjects.clear()])
  kept.clear()
  heard.length = 0
})
const file = async () => new File(['x'], 'Lecture 5.pdf')

it('opens blank, then has the file’s pages, name and writing', async () => {
  pdf()
  let seen = ''
  const d = await importOpened('Lecture 5.pdf', file, { folderId: 'f' }, async (id) => {
    const b = (await db.documents.get(id))!
    seen = `${b.title} ${b.pages.length} ${importingNow(id)?.words}`
  })
  expect(seen).toBe('Lecture 5 1 Getting the file…')
  expect(d).toMatchObject({ title: 'Kidney lecture', kind: 'pdf', fileId: 'file', folderId: 'f' })
  expect(d.pages.map((p) => p.id)).toEqual(['p1', 'p2'])
  expect((await db.canvasObjects.get('s'))!.ownerId).toBe(`${d.id}:p2`)
  expect(await db.documents.count()).toBe(1)
  expect(importingNow(d.id)).toBeUndefined()
  expect(heard.at(-1)).toMatchObject({ type: 'orbit:doc-pages', detail: { docId: d.id, focus: 'p1', all: true } })
})

it('keeps the name you gave it and the page you wrote on meanwhile', async () => {
  pdf()
  const d = await importOpened('Lecture 5.pdf', file, {}, async (id) => {
    const b = (await db.documents.get(id))!
    await db.documents.update(id, { title: 'Mine' })
    await db.canvasObjects.add({ id: 'w', ownerId: `${id}:${b.pages[0].id}`, type: 'stroke', data: {}, createdAt: T, updatedAt: T } as never)
  })
  expect(d.title).toBe('Mine')
  expect(d.pages).toHaveLength(3)
})

it('a file that can’t be read leaves no blank notebook, and says why', async () => {
  make = async () => {
    throw new Error('This PDF has no pages.')
  }
  let id = ''
  await expect(importOpened('Bad.pdf', file, {}, async (x) => void (id = x))).rejects.toThrow('no pages')
  expect(await db.documents.count()).toBe(0)
  expect(importingNow(id)?.failed).toBe('This PDF has no pages.')
  expect(kept.get('samut-importing')).toBe('[]')
})

it('a blank one left by an app that was ended goes at the next start; one with writing stays', async () => {
  const blank = (id: string) => ({ id, title: id, kind: 'notebook', pages: [{ id: 'p', source: { kind: 'template', template: 'blank' }, width: 1, height: 1, rotation: 0 }], createdAt: T, updatedAt: T }) as never
  await db.documents.bulkAdd([blank('a'), blank('b'), blank('c')])
  await db.canvasObjects.add({ id: 'w', ownerId: 'b:p', type: 'stroke', data: {}, createdAt: T, updatedAt: T } as never)
  kept.set('samut-importing', '["a","b"]')
  await clearLeftImports()
  expect((await db.documents.toArray()).map((d) => d.id)).toEqual(['b', 'c'])
})

it('only files that become a notebook', () => {
  expect(opensFirst('a.pdf', {})).toBe(true)
  expect(opensFirst('a.docx', { as: 'planner' })).toBe(true)
  for (const n of ['a.apkg', 'a.zip', 'a.orbit']) expect(opensFirst(n, {})).toBe(false)
  expect(opensFirst('a.pdf', { as: 'into' })).toBe(false)
  expect(opensFirst('a.pdf', { as: 'board' })).toBe(false)
})
