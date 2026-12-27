// Two iPads and one fake "Orbit Sync" folder (the bugs found on 27 Dec 2026, and what held then). A "boot" is a fresh app process over one device's storage.
import 'fake-indexeddb/auto'
import { IDBFactory } from 'fake-indexeddb'
import Dexie from 'dexie'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

const folder = new Map<string, string>()
let others: Record<string, string[]> = {}
const kept = new Map<string, string>()
let pending = new Set<string>()
let copyOutFails = false
let folderOn = true
/** the native side's own copies of files, per device */
let native = new Map<string, string>()
vi.stubGlobal('window', globalThis)
vi.stubGlobal('document', { visibilityState: 'hidden' })
vi.stubGlobal('localStorage', { getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => void kept.set(k, v), removeItem: (k: string) => void kept.delete(k) })
vi.stubGlobal('dispatchEvent', () => true)
vi.stubGlobal('fetch', async () => ({ ok: true, blob: async () => new Blob(['x']) }))
const fake = {
  isIosApp: true,
  isAndroidApp: false,
  isNativeApp: true,
  trail: () => {},
  OrbitNative: {
    syncSlots: async () => ({ slots: [], on: folderOn ? ['icloud'] : [], wanted: folderOn ? ['icloud'] : [] }),
    syncSet: async ({ on }: { on: boolean }) => ({ on: (folderOn = on) }),
    syncRead: async ({ path }: { path: string }) =>
      pending.has(path) ? { exists: true, pending: true } : folder.has(path) ? { exists: true, text: folder.get(path), ...(others[path] ? { others: others[path], at: 1 } : {}) } : { exists: false },
    syncWrite: async ({ path, text, settled }: { path: string; text: string; settled?: number }) => {
      if (pending.has(path)) return { ok: false }
      if (settled) delete others[path]
      folder.set(path, text)
      return { ok: true }
    },
    syncList: async ({ dir }: { dir: string }) => ({ names: [...folder.keys()].filter((k) => k.startsWith(`${dir}/`)).map((k) => k.slice(dir.length + 1)) }),
    // as OrbitNativePlugin+Backup.swift syncCopy: needs the iPad's own copy to exist
    syncCopy: async ({ path, fileId, toFolder }: { path: string; fileId: string; toFolder: boolean }) => {
      if (toFolder) {
        if (copyOutFails || !native.has(fileId)) return { ok: false }
        folder.set(path, native.get(fileId)!)
        return { ok: true }
      }
      if (!folder.has(path)) return { ok: false }
      native.set(fileId, folder.get(path)!)
      return { ok: true, path: `/local/${fileId}` }
    },
    syncStat: async ({ paths }: { paths: string[] }) => ({ at: Object.fromEntries(paths.map((p) => [p, folder.get(p)?.length ?? 0])) }),
    beginBackground: async () => ({ id: 1 }),
    endBackground: async () => {},
    syncHealth: async () => ({ full: false, uploading: 0 }),
    pdfStatus: async ({ fileId }: { fileId: string }) => ({ size: native.get(fileId)?.length ?? 0 }),
    pdfWrite: async ({ fileId, data, first }: { fileId: string; data: string; first: boolean }) => void native.set(fileId, (first ? '' : native.get(fileId)) + atob(data)),
  },
}
vi.mock('../../native', () => fake)

type Device = { idb: IDBFactory; native: Map<string, string> }
const device = (): Device => ({ idb: new IDBFactory(), native: new Map() })
let live: { close: () => void } | undefined
async function boot(d: Device, start = true) {
  live?.close()
  vi.resetModules()
  Dexie.dependencies.indexedDB = d.idb as never
  native = d.native
  const { db } = await import('../../db/db')
  const sync = await import('./folderSync')
  const trash = await import('../../db/trash')
  const backup = await import('../../lib/backup')
  live = db
  await db.open()
  if (start) await sync.startFolderSync()
  return { db, ...sync, ...trash, ...backup }
}
const wait = (ms = 700) => new Promise((r) => setTimeout(r, ms))
const at = (min: number) => new Date(Date.parse('2026-12-24T08:00:00Z') + min * 60_000).toISOString()
const doc = (id: string, updatedAt = at(1), title = id) => ({ id, title, kind: 'notebook', pages: [{ id: 'p1', source: { kind: 'template', template: 'lined' } }], favorite: false, paper: 'white', isPlanner: false, createdAt: at(0), updatedAt }) as never
const ink = (id: string, owner: string, updatedAt = at(1)) => ({ id, ownerId: `${owner}:p1`, type: 'stroke', x: 1, y: 0, width: 1, height: 1, rotation: 0, z: 1, locked: false, data: {}, createdAt: at(0), updatedAt }) as never
const task = (id: string, updatedAt = at(1)) => ({ id, title: id, createdAt: at(0), updatedAt }) as never
const json = (p: string) => JSON.parse(folder.get(p) ?? '{}')

beforeEach(() => {
  folder.clear()
  kept.clear()
  others = {}
  pending = new Set()
  copyOutFails = false
  folderOn = true
})
afterEach(() => {
  vi.useRealTimers()
})

describe('state stays "waiting"', () => {
  it('BUG1 a notebook with no ink, closed while iCloud had not brought its file, is never tried again', async () => {
    const a = await boot(device())
    await a.db.documents.add(doc('empty'))
    await wait()
    pending.add('notebooks/empty.json')
    await a.syncNotebook('empty', true) // closing it
    pending.clear()
    await a.fillFolders() // "Check now"
    await a.fillFolders()
    expect(a.useFolders.getState()).toMatchObject({ phase: 'done', out: 0 })
  })

  it('BUG2 a file whose copy failed (no room) is listed in files.json: the other iPad waits for ever', async () => {
    const A = device(), B = device()
    let d = await boot(A)
    await d.db.files.add({ id: 'f1', name: 'a.pdf', type: 'application/pdf', size: 1, createdAt: at(0), blob: new Blob(['x']) })
    copyOutFails = true
    await d.fillFolders()
    expect(Object.keys(json('files.json'))).not.toContain('f1')
    expect(folder.has('files/f1')).toBe(false)
    d = await boot(B)
    await d.fillFolders()
    expect(d.useFolders.getState()).toMatchObject({ phase: 'done', in: 0 })
  })

  it('BUG3 a folder file that does not read whole (empty) is never repaired', async () => {
    const a = await boot(device())
    await a.db.documents.add(doc('n'))
    await a.db.canvasObjects.add(ink('i', 'n'))
    await wait()
    folder.set('notebooks/n.json', '')
    await a.fillFolders()
    vi.useFakeTimers({ toFake: ['Date'], now: Date.now() + 11 * 60_000 })
    await a.fillFolders()
    await a.fillFolders()
    expect(a.useFolders.getState().phase).toBe('done')
    expect(Object.keys(json('notebooks/n.json').items)).toEqual(['i'])
  })

  it('BUG4 erased on one iPad while the other had it (iCloud conflict): "1 still to come here" for ever', async () => {
    const a = await boot(device())
    await a.db.documents.add(doc('n'))
    await wait()
    folder.set('notebooks/n.json', JSON.stringify({ v: 1, at: at(3), items: { x: ink('x', 'n') }, deleted: {} }))
    others = { 'notebooks/n.json': [JSON.stringify({ v: 1, at: at(4), items: {}, deleted: { x: at(2) } })] }
    await a.fillFolders()
    await a.fillFolders()
    expect(a.useFolders.getState()).toMatchObject({ phase: 'done', in: 0 })
  })

  it('BUG5 a PDF file of 0 bytes can never be handed to the iPad: "1 still to go" for ever', async () => {
    const a = await boot(device())
    await a.db.files.add({ id: 'z', name: 'z.pdf', type: 'application/pdf', size: 0, createdAt: at(0), blob: new Blob([]) })
    await a.fillFolders()
    await a.fillFolders()
    expect(a.useFolders.getState()).toMatchObject({ phase: 'done', out: 0 })
  })

  it('BUG6 the clock was a day ahead and is put right: what was noted then stays "to go" for a day', async () => {
    const a = await boot(device())
    vi.useFakeTimers({ toFake: ['Date'] })
    vi.setSystemTime(new Date('2026-12-28T10:00:00Z'))
    await a.db.tasks.add(task('t'))
    await wait()
    vi.setSystemTime(new Date('2026-12-27T10:00:00Z'))
    await a.fillFolders()
    await a.fillFolders()
    expect(a.useFolders.getState()).toMatchObject({ phase: 'done', out: 0 })
  })
})

describe('notes lost or brought back', () => {
  it('BUG7 deleted while the folder was switched off: comes back when it is on again', async () => {
    const a = await boot(device())
    await a.db.tasks.add(task('t'))
    await wait()
    await a.fillFolders()
    await a.chooseFolder('icloud', false)
    await a.db.tasks.delete('t')
    await wait()
    await a.chooseFolder('icloud', true)
    await a.fillFolders()
    expect(await a.db.tasks.get('t')).toBeUndefined()
  })

  it('BUG8 renamed on iPad A, then drawn in on iPad B before it restarted: the new name is lost on both', async () => {
    const A = device(), B = device()
    let d = await boot(A)
    await d.db.documents.add(doc('n', at(1), 'Old name'))
    await wait()
    await d.fillFolders()
    d = await boot(B)
    await d.fillFolders()
    d = await boot(A)
    await d.db.documents.update('n', { title: 'Anatomy', updatedAt: at(10) })
    await wait()
    await d.fillFolders()
    d = await boot(B, false) // B still has Orbit open from before
    await d.db.documents.update('n', { updatedAt: at(20) }) // what applyNativeSave does while writing
    await d.startFolderSync()
    await d.fillFolders()
    expect((await d.db.documents.get('n'))!.title).toBe('Anatomy')
  })

  it('BUG9 "Delete all data" with the folder on: everything is back at the next start', async () => {
    const A = device()
    let d = await boot(A)
    await d.db.tasks.add(task('secret'))
    await wait()
    await d.fillFolders()
    await d.deleteAllData()
    d = await boot(A)
    expect(await d.db.tasks.get('secret')).toBeUndefined()
  })

  it('BUG10 app ended just after a delete: the deleted task returns', async () => {
    const A = device()
    let d = await boot(A)
    await d.db.tasks.add(task('t'))
    await wait()
    await d.fillFolders()
    await d.db.tasks.delete('t')
    await wait(50)
    d = await boot(A)
    expect(await d.db.tasks.get('t')).toBeUndefined()
  })
})

describe('two iPads: what holds', () => {
  it('a task goes to the folder a few seconds later, without opening or closing anything', async () => {
    const a = await boot(device())
    await a.fillFolders()
    await a.db.tasks.add(task('t'))
    await wait(8000)
    expect(json('library.json').tables.tasks).toHaveProperty('t')
  }, 20_000)

  it('what another iPad writes comes in when the folder is looked at', async () => {
    const A = device(), B = device()
    let d = await boot(A)
    await d.db.documents.add(doc('n'))
    await d.db.tasks.add(task('t'))
    await wait()
    await d.fillFolders()
    d = await boot(B)
    await d.fillFolders()
    d.setOpenNotebook('n')
    await d.pull()
    const lib = json('library.json')
    lib.tables.tasks.t = { ...lib.tables.tasks.t, title: 'done there', updatedAt: at(30) }
    folder.set('library.json', JSON.stringify(lib))
    folder.set('notebooks/n.json', JSON.stringify({ v: 1, at: at(30), items: { b: ink('b', 'n', at(30)) }, deleted: {} }))
    await d.pull()
    expect((await d.db.tasks.get('t'))!.title).toBe('done there')
    expect(await d.db.canvasObjects.get('b')).toBeTruthy()
  })

  it('OK: second iPad, offline ink on the same notebook on both, and a restore from the bin', async () => {
    const A = device(), B = device()
    let d = await boot(A)
    await d.db.documents.add(doc('n'))
    await d.db.canvasObjects.add(ink('a1', 'n'))
    await wait()
    await d.fillFolders()
    d = await boot(B)
    await d.fillFolders()
    await d.db.canvasObjects.add(ink('b1', 'n', at(5)))
    await wait()
    await d.syncNotebook('n', true)
    d = await boot(A)
    await d.db.canvasObjects.add(ink('a2', 'n', at(6)))
    await wait()
    await d.syncNotebook('n', true)
    expect(Object.keys(json('notebooks/n.json').items).sort()).toEqual(['a1', 'a2', 'b1'])
    await d.trashDocument((await d.db.documents.get('n'))!)
    await wait()
    await d.syncLibrary(true)
    d = await boot(B)
    expect(await d.db.documents.get('n')).toBeUndefined()
    await d.restoreTrash((await d.db.trash.toArray())[0])
    await wait()
    await d.syncLibrary(true)
    d = await boot(A)
    expect(await d.db.documents.get('n')).toBeTruthy()
    expect(await d.db.trash.count()).toBe(0)
  })

  it('OK: an evicted (not downloaded) library is not written over', async () => {
    const a = await boot(device())
    folder.set('library.json', '{"v":1,"tables":{},"deleted":{}}')
    pending.add('library.json')
    await a.db.tasks.add(task('t'))
    await wait()
    await a.fillFolders()
    expect(folder.get('library.json')).toBe('{"v":1,"tables":{},"deleted":{}}')
    pending.clear()
    await a.fillFolders()
    expect(a.useFolders.getState().phase).toBe('done')
  })

  it('OK: 200 notebooks, app ended part way through the first copy, finished at the next start', async () => {
    const A = device()
    folderOn = false
    let d = await boot(A)
    for (let i = 0; i < 200; i++) await d.db.documents.add(doc(`n${i}`))
    await d.db.canvasObjects.bulkAdd(Array.from({ length: 200 }, (_, i) => ink(`i${i}`, `n${i}`)))
    await d.chooseFolder('icloud', true)
    await wait(1500)
    d = await boot(A)
    await d.fillFolders()
    expect([...folder.keys()].filter((k) => k.startsWith('notebooks/'))).toHaveLength(200)
    expect(d.useFolders.getState().phase).toBe('done')
  }, 60_000)
})
