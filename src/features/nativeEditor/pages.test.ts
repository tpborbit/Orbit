// The iPad editor's saves and page commands: nothing is lost when they come quickly after one another.
import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import type { NativeEditorMock } from './nativeEditor'

const store = new Map<string, string>()
const target = new EventTarget()
let editor!: NativeEditorMock
let close!: (r: { reason: string }) => void
let save!: (json: string) => void
let up: () => void = () => {}
const ready = () => new Promise<void>((r) => (up = r))
vi.stubGlobal('localStorage', { getItem: (k: string) => store.get(k) ?? null, setItem: (k: string, v: string) => void store.set(k, v), removeItem: (k: string) => void store.delete(k) })
vi.stubGlobal('addEventListener', target.addEventListener.bind(target))
vi.stubGlobal('removeEventListener', target.removeEventListener.bind(target))
vi.stubGlobal('dispatchEvent', target.dispatchEvent.bind(target))
vi.stubGlobal('cancelAnimationFrame', () => {})
vi.stubGlobal('window', globalThis)
vi.stubGlobal('matchMedia', () => ({ matches: false, addEventListener: () => {}, removeEventListener: () => {} }))
vi.stubGlobal('getComputedStyle', () => ({ getPropertyValue: () => '' }))
vi.stubGlobal('document', {
  documentElement: { classList: { contains: () => false }, dataset: {}, style: {} },
  addEventListener: () => {},
  createElement: () => ({ getContext: () => null, style: {} }),
})
vi.mock('./flags', () => ({ nativeEditorAvailable: () => true, nativeEditorEnabled: () => true, setNativeEditorEnabled: () => {}, nativeEditorCanOpen: () => true, mock: () => editor }))
vi.mock('../nativeShell/nativeShell', () => ({ themeTokens: () => ({ paperSet: {} }) }))
vi.mock('./snapshots', () => ({ NATIVE_TYPES: new Set(['stroke', 'text']), canvasData: async () => ({}), renderSnapshots: async () => {} }))
vi.mock('./iconPng', () => ({ toolIconPngs: async () => ({}) }))
vi.mock('../stickers/StickerPanel', () => ({ addToMyStickers: async () => [], builtinFile: async () => '' }))
vi.mock('../stickers/packs', () => ({ PACKS: [], stickerPng: async () => new Blob() }))
vi.mock('./cafeArt', () => ({}))
vi.mock('./petArt', () => ({ knownPet: () => false, petFrames: async () => ({}) }))
vi.mock('../../pdf/export', () => ({}))
vi.mock('../../pdf/pdf', () => ({ pageFileId: () => undefined, pageLinks: async () => [] }))
vi.mock('../../pdf/search', () => ({ searchPdf: async () => [] }))

const { db } = await import('../../db/db')
const { applyNativeSave, openNativeEditor } = await import('./nativeEditor')

const T = '2026-12-24T08:00:00.000Z'
const page = (id: string) => ({ id, source: { kind: 'template' as const, template: 'lined' as const }, width: 595, height: 842, rotation: 0 })
const doc = () => ({ id: 'd', title: 'Notes', kind: 'notebook' as const, pages: [page('p1'), page('p2')], favorite: false, paper: 'white' as const, isPlanner: false, createdAt: T, updatedAt: T })
const stroke = (id: string, x: number, p = 'p1') => ({ id, ownerId: `d:${p}`, type: 'stroke', x, y: 10, width: 5, height: 5, rotation: 0, z: 1, locked: false, data: {}, createdAt: T, updatedAt: T })

describe('native editor: saves and page commands', () => {
  beforeEach(async () => {
    await Promise.all(db.tables.map((t) => t.clear()))
    await db.documents.add(doc() as never)
    editor = { open: (_c, s, c) => ((save = s), (close = c), up()) }
  })

  const session = async (work: () => Promise<void> | void, until: () => Promise<void>) => {
    const open = ready()
    const done = openNativeEditor(doc() as never)
    await open
    await work()
    await vi.waitFor(until)
    close({ reason: 'back' })
    await done
  }

  it('＋ page tapped three times quickly: three new pages', () =>
    session(
      () => {
        for (let i = 0; i < 3; i++) editor.command!(JSON.stringify({ cmd: 'page-add', pageId: 'p1', template: 'lined' }))
      },
      async () => expect((await db.documents.get('d'))!.pages).toHaveLength(5),
    ))

  it('writing still on its way when the page is turned is turned with it', () =>
    session(
      () => {
        save(JSON.stringify({ put: [stroke('s', 100)], del: [] }))
        editor.command!(JSON.stringify({ cmd: 'page-rotate', pageId: 'p1' }))
      },
      async () => expect(await db.canvasObjects.get('s')).toMatchObject({ x: 842 - 10, y: 100, rotation: 90 }),
    ))

  it('writing still on its way when its page is deleted comes back with Undo', () =>
    session(
      async () => {
        save(JSON.stringify({ put: [stroke('s', 100)], del: [] }))
        let token = ''
        editor.snapshots = (json) => (token = (JSON.parse(json) as { removed?: { token: string } }).removed?.token ?? token)
        editor.command!(JSON.stringify({ cmd: 'page-delete', pageId: 'p1' }))
        await vi.waitFor(() => expect(token).not.toBe(''))
        expect(await db.canvasObjects.get('s')).toBeUndefined()
        editor.command!(JSON.stringify({ cmd: 'pages-restore', token }))
      },
      async () => {
        expect((await db.documents.get('d'))!.pages.map((p) => p.id)).toEqual(['p1', 'p2'])
        expect(await db.canvasObjects.get('s')).toBeTruthy()
      },
    ))

  it('pages brought in from another app arrive with what is on them', () => {
    const got: Array<{ pages?: Array<{ id: string }>; objects?: Array<{ id: string }> }> = []
    return session(
      async () => {
        editor.snapshots = (json) => got.push(JSON.parse(json))
        await db.canvasObjects.add({ ...stroke('new', 5, 'p3') } as never)
        await db.documents.update('d', { pages: [page('p1'), page('p3'), page('p2')] as never })
        window.dispatchEvent(new CustomEvent('orbit:doc-pages', { detail: { docId: 'd', focus: 'p3' } }))
      },
      async () => {
        const m = got.find((x) => x.pages)
        expect(m?.pages?.map((p) => p.id)).toEqual(['p1', 'p3', 'p2'])
        expect(m?.objects?.map((o) => o.id)).toEqual(['new'])
      },
    )
  })

  it('a removed page comes back with Undo after the notebook was closed and opened again', async () => {
    await db.canvasObjects.add(stroke('s', 100) as never)
    let token = ''
    await session(
      () => {
        editor.snapshots = (json) => (token = (JSON.parse(json) as { removed?: { token: string } }).removed?.token ?? token)
        editor.command!(JSON.stringify({ cmd: 'page-delete', pageId: 'p1' }))
      },
      async () => expect(token).not.toBe(''),
    )
    expect(await db.canvasObjects.get('s')).toBeUndefined()
    await session(
      () => editor.command!(JSON.stringify({ cmd: 'pages-restore', token })),
      async () => {
        expect((await db.documents.get('d'))!.pages.map((p) => p.id)).toEqual(['p1', 'p2'])
        expect(await db.canvasObjects.get('s')).toBeTruthy()
        // newer than when it was removed: it wins on other devices too
        expect((await db.canvasObjects.get('s'))!.updatedAt > T).toBe(true)
      },
    )
  })

  it('a turned PDF page remembers which page it was, and the PDFs’ names are sent', async () => {
    const { PDFDocument } = await import('pdf-lib')
    const pdf = await PDFDocument.create()
    for (let i = 0; i < 3; i++) pdf.addPage([400, 300]).drawSquare({ size: 5 })
    const bytes = await pdf.save()
    await db.files.add({ id: 'f', name: 'Lecture 4.pdf', type: 'application/pdf', size: bytes.length, blob: new Blob([bytes as BlobPart]), createdAt: T } as never)
    await db.documents.update('d', { pages: [{ ...page('p1'), source: { kind: 'pdf', index: 2, fileId: 'f' } }, page('p2')] } as never)
    const sent: { pages?: Array<{ from?: unknown }>; pdfNames?: unknown }[] = []
    editor.snapshots = (json) => void sent.push(JSON.parse(json))
    const pages = async () => (await db.documents.get('d'))!.pages
    await session(
      async () => {
        for (let i = 0; i < 2; i++) editor.command!(JSON.stringify({ cmd: 'page-rotate', pageId: 'p1' }))
        editor.command!(JSON.stringify({ cmd: 'pdf-names', ids: ['f', 'gone'] }))
      },
      async () => {
        expect((await pages())[0]).toMatchObject({ rotation: 180, source: { index: 0, from: { fileId: 'f', index: 2 } } })
        expect(sent.find((e) => e.pdfNames)?.pdfNames).toEqual({ f: 'Lecture 4' })
        expect(sent.filter((e) => e.pages).at(-1)?.pages?.[0].from).toEqual({ fileId: 'f', index: 2 })
      },
    )
  })

  it('erasing counts as changing the notebook', async () => {
    await db.documents.add({ ...doc(), id: 'e' } as never)
    await db.canvasObjects.add({ ...stroke('gone', 1), ownerId: 'e:p1' } as never)
    await applyNativeSave(JSON.stringify({ put: [], del: ['gone'] }))
    await vi.waitFor(async () => expect((await db.documents.get('e'))!.updatedAt > T).toBe(true))
  })
})
