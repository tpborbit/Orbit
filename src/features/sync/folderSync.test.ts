// Sync folders (iPad): nothing made or deleted here is forgotten, and the folder never writes over newer work.
import 'fake-indexeddb/auto'
import { afterEach, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest'

const files = new Map<string, string>()
let onRead: ((path: string) => Promise<void> | void) | undefined
let onWrite: ((path: string) => Promise<void> | void) | undefined
let unreadable = ''
let others: Record<string, string[]> = {}
let refuse = ''
let up = 0
let folderOn = true
let lost = false
const copiedIn: string[] = []
vi.stubGlobal('window', globalThis)
vi.mock('../../pdf/nativePdf', () => ({ copyPictureToNative: async () => '', ensureCopied: async () => {} }))
vi.mock('../../native', () => ({
  isIosApp: true,
  isAndroidApp: false,
  isNativeApp: true,
  trail: () => {},
  OrbitNative: {
    syncSlots: async () => ({ slots: [], on: folderOn && !lost ? ['other'] : [], wanted: folderOn ? ['other'] : [] }),
    syncSet: async ({ on }: { on: boolean }) => ({ on: (folderOn = on) }),
    syncRead: async ({ path }: { path: string }) => {
      await onRead?.(path)
      if (unreadable === path) return { exists: true, pending: true }
      return files.has(path) ? { exists: true, text: files.get(path), ...(others[path] ? { others: others[path], at: 5 } : {}) } : { exists: false }
    },
    syncWrite: async ({ path, text, settled }: { path: string; text: string; settled?: number }) => {
      await onWrite?.(path)
      if (refuse === path) return { ok: false }
      if (settled) delete others[path]
      files.set(path, text)
      return { ok: true }
    },
    syncList: async ({ dir }: { dir?: string }) => ({ names: [...files.keys()].filter((k) => k.startsWith(`${dir}/`)).map((k) => k.slice(dir!.length + 1)) }),
    syncCopy: async ({ path, toFolder }: { path: string; toFolder: boolean }) => (toFolder ? (files.set(path, 'bytes'), { ok: true }) : (copiedIn.push(path), { ok: false })),
    syncStat: async ({ paths }: { paths: string[] }) => ({ at: Object.fromEntries(paths.map((p) => [p, files.get(p)?.length ?? 0])) }),
    beginBackground: async () => ({ id: 1 }),
    endBackground: async () => {},
    syncHealth: async () => ({ full: false, uploading: up }),
  },
}))

const { db } = await import('../../db/db')
const { checkFolders, chooseFolder, fillFolders, foldersOff, startFolderSync, syncLibrary, syncNotebook, useFolders } = await import('./folderSync')
const { purgeTrash, trashDocument } = await import('../../db/trash')

const ink = (id: string, owner: string, updatedAt = at(1)) => ({ id, ownerId: `${owner}:p1`, type: 'stroke', x: 1, y: 0, width: 1, height: 1, rotation: 0, z: 1, locked: false, data: {}, createdAt: at(0), updatedAt }) as never
const rejections: string[] = []
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms))
const at = (min: number) => new Date(Date.parse('2026-12-24T08:00:00Z') + min * 60_000).toISOString()
const doc = (id: string, updatedAt: string, title = id) => ({ id, title, kind: 'notebook', pages: [], favorite: false, paper: 'white', isPlanner: false, createdAt: at(0), updatedAt }) as never
const library = () => JSON.parse(files.get('library.json') ?? '{}')
const kept = async (key: string) => ((await db.syncMeta.get(key))?.value ?? {}) as Record<string, Record<string, string>>

describe('sync folders', () => {
  beforeAll(async () => {
    process.on('unhandledRejection', (e) => rejections.push(String(e)))
    await db.open()
    // changes made while the folders are still being asked for: they count too
    const started = startFolderSync()
    await db.documents.add(doc('early', at(1)))
    await db.documents.add(doc('gone', at(1)))
    await trashDocument((await db.documents.get('gone'))!)
    await started
  })
  beforeEach(async () => {
    await syncLibrary(false)
  })
  afterEach(() => {
    onRead = onWrite = undefined
    unreadable = refuse = ''
    up = 0
    others = {}
  })

  it('notes made inside the app’s own transactions are kept (no “object store was not found”)', async () => {
    await wait(700)
    expect(rejections).toEqual([])
    expect((await kept('folderSyncNew')).documents).toHaveProperty('early')
    expect((await kept('folderSyncDeleted')).documents).toHaveProperty('gone')
    await syncLibrary(true)
    expect(library().tables.documents).toHaveProperty('early')
    expect(library().deleted.documents).toHaveProperty('gone')
    // the Recycle Bin goes along: another iPad can bring it back
    expect(Object.keys(library().tables.trash)).toHaveLength(1)
  })

  it('pages added here and on another iPad are both kept', async () => {
    const pages = (ids: string) => [...ids].map((id) => ({ id })) as never[]
    await db.documents.add({ ...(doc('two', at(1)) as object), pages: pages('ab') } as never)
    await syncLibrary(true)
    const lib = library()
    lib.tables.documents.two = { ...lib.tables.documents.two, pages: pages('abT'), gonePages: [], updatedAt: at(20) }
    files.set('library.json', JSON.stringify(lib))
    await db.documents.update('two', { pages: pages('aMb'), updatedAt: at(10) })
    await syncLibrary(true)
    const ids = (d: { pages: Array<{ id: string }> }) => d.pages.map((p) => p.id).join('')
    expect(ids((await db.documents.get('two'))!)).toBe('aMbT')
    expect(ids(library().tables.documents.two)).toBe('aMbT')
  })

  it('something deleted while the folder is being written is told to it next time', async () => {
    await db.documents.add(doc('later', at(1)))
    await syncLibrary(true)
    let done = false
    onWrite = async () => {
      if (done) return
      done = true
      await wait(5)
      await db.documents.delete('later')
      await wait(5)
    }
    await syncLibrary(true)
    onWrite = undefined
    await syncLibrary(true)
    expect(await db.documents.get('later')).toBeUndefined()
    expect(library().deleted.documents).toHaveProperty('later')
  })

  it('each day keeps its own plan, and an older one never replaces a newer one', async () => {
    await db.dayPlans.put({ date: '2026-12-24', priorityTaskIds: [], notes: 'new', learned: ['one'], updatedAt: at(10) })
    await db.dayPlans.put({ date: '2026-12-25', priorityTaskIds: [], notes: 'tomorrow', updatedAt: at(10) })
    await syncLibrary(true)
    expect(Object.keys(library().tables.dayPlans).sort()).toEqual(['2026-12-24', '2026-12-25'])
    const lib = library()
    // what an older Orbit wrote: every day under the same name
    lib.tables.dayPlans = { undefined: { date: '2026-12-24', priorityTaskIds: [], notes: 'old', updatedAt: at(5) } }
    files.set('library.json', JSON.stringify(lib))
    await syncLibrary(false)
    expect((await db.dayPlans.get('2026-12-24'))?.notes).toBe('new')
    expect((await db.dayPlans.get('2026-12-24'))?.learned).toEqual(['one'])
  })

  it('newer work from the folder comes in; a folder that can’t be read is never written over', async () => {
    const lib = library()
    lib.tables.documents.other = doc('other', at(20), 'From the other iPad')
    files.set('library.json', JSON.stringify(lib))
    const before = files.get('library.json')
    unreadable = 'library.json'
    await syncLibrary(true)
    expect(files.get('library.json')).toBe(before)
    unreadable = ''
    await syncLibrary(false)
    expect((await db.documents.get('other'))?.title).toBe('From the other iPad')
  })

  it('a notebook’s items: newest wins, and an open notebook hears what arrived', async () => {
    const item = (id: string, updatedAt: string, x: number) =>
      ({ id, ownerId: 'nb:p1', type: 'stroke', x, y: 0, width: 1, height: 1, rotation: 0, z: 1, locked: false, data: {}, createdAt: at(0), updatedAt }) as never
    await db.canvasObjects.bulkPut([item('mine', at(9), 1), item('both', at(9), 1)])
    files.set('notebooks/nb.json', JSON.stringify({ v: 1, at: at(8), items: { both: item('both', at(5), 2), theirs: item('theirs', at(8), 3) }, deleted: {} }))
    const heard: string[] = []
    vi.stubGlobal('dispatchEvent', (e: CustomEvent) => heard.push(...e.detail.changed.map((o: { id: string }) => o.id)))
    expect(await syncNotebook('nb', false)).toBe(1)
    expect((await db.canvasObjects.get('both'))?.x).toBe(1)
    expect((await db.canvasObjects.get('theirs'))?.x).toBe(3)
    expect(heard).toEqual(['theirs'])
    await syncNotebook('nb', true)
    expect(Object.keys(JSON.parse(files.get('notebooks/nb.json')!).items).sort()).toEqual(['both', 'mine', 'theirs'])
  })

  it('notebooks made before the folder was chosen all go into it, and those only it has come here', async () => {
    const item = (id: string, owner: string) => ({ id, ownerId: `${owner}:p1`, type: 'stroke', x: 1, y: 0, width: 1, height: 1, rotation: 0, z: 1, locked: false, data: {}, createdAt: at(0), updatedAt: at(1) }) as never
    await db.documents.bulkPut([doc('never-opened', at(1)), doc('theirs', at(1))])
    await db.canvasObjects.put(item('ink1', 'never-opened'))
    files.set('notebooks/theirs.json', JSON.stringify({ v: 1, at: at(8), items: { ink2: item('ink2', 'theirs') }, deleted: {} }))
    await db.recordings.put({ id: 'rec', ownerKey: 'never-opened', fileId: 'audio', title: 'Lecture', startedAt: 0, durationMs: 1, createdAt: at(0), updatedAt: at(1) } as never)
    await db.files.put({ id: 'audio', name: 'a.m4a', type: 'audio/mp4', size: 1, createdAt: at(0), blob: new Blob(['x']) })
    await fillFolders()
    expect(Object.keys(JSON.parse(files.get('notebooks/never-opened.json')!).items)).toEqual(['ink1'])
    expect(await db.canvasObjects.get('ink2')).toBeTruthy()
    expect(library().tables.recordings).toHaveProperty('rec')
    expect(files.has('files/audio')).toBe(true)
    expect(useFolders.getState()).toMatchObject({ phase: 'done', out: 0, in: 0, problem: '' })
  })

  it('says so when something isn’t there yet', async () => {
    unreadable = 'files.json'
    expect((await checkFolders()).phase).toBe('waiting')
  })

  it('a file deleted for good isn’t brought back by the folder; one still used is', async () => {
    await db.files.put({ id: 'old.pdf', name: 'o', type: 'application/pdf', size: 1, createdAt: at(0), blob: new Blob(['x']) })
    await syncLibrary(true)
    await db.files.delete('old.pdf')
    await wait(600)
    copiedIn.length = 0
    await syncLibrary(true)
    await syncLibrary(true)
    expect(copiedIn).not.toContain('files/old.pdf')
    expect(JSON.parse(files.get('files.json')!)).not.toHaveProperty('old.pdf')
    // another iPad deleted the audio, but the recording is still here
    files.set('files-deleted.json', JSON.stringify({ audio: at(500) }))
    await syncLibrary(true)
    expect(JSON.parse(files.get('files-deleted.json')!)).not.toHaveProperty('audio')
    expect(JSON.parse(files.get('files.json')!)).toHaveProperty('audio')
  })

  it('the bin emptied here doesn’t erase the handwriting of a notebook another iPad took out of it', async () => {
    await db.documents.put({ ...(doc('binned', at(1)) as object), pages: [{ id: 'p1', source: { kind: 'template', template: 'lined' } }] } as never)
    await db.canvasObjects.put(ink('b1', 'binned'))
    await syncNotebook('binned', true)
    await trashDocument((await db.documents.get('binned'))!)
    for (const t of await db.trash.filter((x) => x.itemId === 'binned').toArray()) await purgeTrash(t)
    await wait(600)
    expect(await db.canvasObjects.get('b1')).toBeUndefined()
    await syncLibrary(true)
    // the other iPad brings it back
    const lib = library()
    lib.tables.documents.binned = doc('binned', new Date(Date.now() + 60_000).toISOString())
    files.set('library.json', JSON.stringify(lib))
    await syncLibrary(false)
    await syncNotebook('binned', true)
    expect(await db.canvasObjects.get('b1')).toBeTruthy()
    expect(JSON.parse(files.get('notebooks/binned.json')!).items).toHaveProperty('b1')
  })

  it('written while the folder was off: it goes when the folder is on again, and only then is it “done”', async () => {
    await db.documents.put(doc('off', at(1)))
    await db.canvasObjects.put(ink('o1', 'off'))
    await fillFolders()
    await chooseFolder('other', false)
    await db.canvasObjects.put(ink('o2', 'off', at(9)))
    await wait(400)
    await chooseFolder('other', true)
    await fillFolders()
    expect(Object.keys(JSON.parse(files.get('notebooks/off.json')!).items).sort()).toEqual(['o1', 'o2'])
    expect(useFolders.getState().phase).toBe('done')
  })

  it('isn’t “done” while the library couldn’t be written, or iCloud is still taking files up', async () => {
    refuse = 'library.json'
    await db.tasks.put({ id: 't9', title: 'x', createdAt: at(0), updatedAt: at(9) } as never)
    await wait(400)
    await fillFolders()
    expect(useFolders.getState().phase).toBe('waiting')
    refuse = ''
    up = 3
    await fillFolders()
    expect(useFolders.getState()).toMatchObject({ phase: 'waiting', up: 3 })
    up = 0
    await fillFolders()
    expect(useFolders.getState().phase).toBe('done')
  })

  it('a notebook in the bin goes into the folder with its handwriting', async () => {
    await db.documents.put(doc('inbin', at(1)))
    await db.canvasObjects.put(ink('i1', 'inbin'))
    await trashDocument((await db.documents.get('inbin'))!)
    files.delete('notebooks/inbin.json')
    await fillFolders()
    expect(JSON.parse(files.get('notebooks/inbin.json')!).items).toHaveProperty('i1')
  })

  it('both iPads wrote while offline: iCloud’s second version is joined in, and then settled', async () => {
    await db.documents.put(doc('two-sides', at(1)))
    await db.canvasObjects.put(ink('here', 'two-sides'))
    files.set('notebooks/two-sides.json', JSON.stringify({ v: 1, at: at(1), items: { shown: ink('shown', 'two-sides') }, deleted: {} }))
    others = { 'notebooks/two-sides.json': [JSON.stringify({ v: 1, at: at(1), items: { hidden: ink('hidden', 'two-sides') }, deleted: {} })] }
    await syncNotebook('two-sides', true)
    expect(Object.keys(JSON.parse(files.get('notebooks/two-sides.json')!).items).sort()).toEqual(['here', 'hidden', 'shown'])
    expect(await db.canvasObjects.get('hidden')).toBeTruthy()
    expect(others).toEqual({})
  })

  it('a restored backup stays, whatever was deleted in the folder before', async () => {
    await db.documents.put(doc('restored', at(2)))
    await foldersOff(true)
    const lib = library()
    delete lib.tables.documents.restored
    lib.deleted.documents = { ...lib.deleted.documents, restored: at(600) }
    files.set('library.json', JSON.stringify(lib))
    await chooseFolder('other', true)
    await fillFolders()
    expect(await db.documents.get('restored')).toBeTruthy()
    expect(library().tables.documents).toHaveProperty('restored')
  })

  const book = (id: string) => JSON.parse(files.get(`notebooks/${id}.json`)!)

  it('a notebook that couldn’t be written after the folder went on again isn’t forgotten', async () => {
    await db.documents.put(doc('failed', at(1)))
    await db.canvasObjects.put(ink('f1', 'failed'))
    await fillFolders()
    await chooseFolder('other', false)
    await db.canvasObjects.put(ink('f2', 'failed', at(9)))
    refuse = 'notebooks/failed.json'
    await chooseFolder('other', true)
    await wait(50)
    await fillFolders()
    expect(useFolders.getState().phase).toBe('waiting')
    refuse = ''
    await fillFolders()
    expect(book('failed').items).toHaveProperty('f2')
    expect(useFolders.getState().phase).toBe('done')
  })

  it('restored handwriting stays, though its notebook in the folder came down late and says it was deleted', async () => {
    await db.documents.put(doc('late', at(1)))
    await db.canvasObjects.put(ink('l1', 'late'))
    await fillFolders()
    await chooseFolder('other', false)
    await foldersOff(true) // restored while no folder was on
    const f = book('late')
    delete f.items.l1
    f.deleted.l1 = at(600)
    files.set('notebooks/late.json', JSON.stringify(f))
    unreadable = 'notebooks/late.json'
    await chooseFolder('other', true)
    await wait(50)
    await fillFolders()
    expect(useFolders.getState().phase).toBe('waiting')
    unreadable = ''
    await syncNotebook('late', false)
    expect(await db.canvasObjects.get('l1')).toBeTruthy()
    await fillFolders()
    expect(book('late').items).toHaveProperty('l1')
    expect(useFolders.getState().phase).toBe('done')
  })

  it('written while the folder couldn’t be found: it goes there once it’s back', async () => {
    await db.documents.put(doc('away', at(1)))
    await db.canvasObjects.put(ink('w1', 'away'))
    await fillFolders()
    lost = true
    await fillFolders()
    expect(useFolders.getState()).toMatchObject({ phase: 'waiting', problem: 'folder', on: ['other'] })
    await db.canvasObjects.put(ink('w2', 'away', at(9)))
    await wait(400)
    lost = false
    await fillFolders()
    expect(book('away').items).toHaveProperty('w2')
  })
})
