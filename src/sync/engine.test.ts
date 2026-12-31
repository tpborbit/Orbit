// Sync: a change made while a download is being applied is never overwritten by the older version it brings.
import 'fake-indexeddb/auto'
import { expect, it, vi } from 'vitest'
import type { RemoteRow } from './backend'

const store = new Map<string, string>()
vi.stubGlobal('localStorage', { getItem: (k: string) => store.get(k) ?? null, setItem: (k: string, v: string) => void store.set(k, v), removeItem: (k: string) => void store.delete(k) })
const target = new EventTarget()
vi.stubGlobal('addEventListener', target.addEventListener.bind(target))
vi.stubGlobal('dispatchEvent', target.dispatchEvent.bind(target))
vi.stubGlobal('window', globalThis)
vi.stubGlobal('document', { visibilityState: 'visible', addEventListener: () => {} })
Object.defineProperty(navigator, 'onLine', { value: true, configurable: true })
vi.mock('../native', () => ({ backgroundSyncPreferred: () => false, finishInBackground: async () => {}, isAndroidApp: false, isNativeApp: false, keepSyncingInBackground: () => {} }))

let onPull: () => Promise<RemoteRow[]> = async () => []
const pushed: RemoteRow[] = []
const removed: string[] = []
const got: string[] = []
let wait: (id: string) => Promise<void> = async () => {}
let room: { used: number; cap: number } | null = null
let uid = 'u'
const once = (rows: RemoteRow[]) => {
  let sent = false
  onPull = async () => (sent ? [] : ((sent = true), rows))
}
vi.mock('./backend', () => ({
  OfflineError: class extends Error {},
  isOffline: () => false,
  getBackend: () => ({
    user: async () => ({ id: uid, email: null }),
    push: async (rows: RemoteRow[]) => void pushed.push(...rows),
    pull: () => onPull(),
    space: async () => room,
    uploadFile: async (id: string) => {
      if (id === 'bad') throw new Error('The object could not be read')
    },
    downloadFile: async (id: string) => (got.push(id), await wait(id), new Blob(['x'])),
    removeFiles: async (ids: string[]) => void removed.push(...ids),
  }),
}))
const { db } = await import('../db/db')
const { startSync, stopSync, syncNow } = await import('./engine')

it('keeps a change whose note is still being written when the download is applied', async () => {
  await startSync()
  const T = '2026-12-25T00:00:00.000Z'
  await db.notes.add({ id: 'n', title: 'Old', createdAt: T, updatedAt: T } as never)
  await syncNow()
  // the note about the change takes a moment to be stored (a busy database)
  const put = db.syncOutbox.bulkPut.bind(db.syncOutbox)
  vi.spyOn(db.syncOutbox, 'bulkPut').mockImplementation((async (rows: never[]) => {
    await new Promise((r) => setTimeout(r, 120))
    return put(rows)
  }) as never)
  let sent = false
  onPull = async () => {
    if (sent) return []
    sent = true
    await db.notes.update('n', { title: 'Typed just now' })
    await new Promise((r) => setTimeout(r, 30))
    return [{ tbl: 'notes', key: 'n', data: { id: 'n', title: 'Old', createdAt: T, updatedAt: T }, deleted: false, rev: 5 } as RemoteRow]
  }
  await syncNow()
  expect((await db.notes.get('n'))?.title).toBe('Typed just now')
  await vi.waitFor(async () => {
    await syncNow()
    expect(pushed.filter((r) => r.key === 'n').at(-1)?.data).toMatchObject({ title: 'Typed just now' })
  })
  stopSync()
})

it('pages added on two devices while both were offline are all kept', async () => {
  onPull = async () => []
  await startSync()
  const T = '2026-12-25T00:00:00.000Z'
  const pg = (id: string) => ({ id, source: { kind: 'template', template: 'ruled' }, width: 595, height: 842, rotation: 0 })
  const base = { id: 'nb', title: 'L9', kind: 'notebook', favorite: false, paper: 'white', isPlanner: false, createdAt: T, updatedAt: T }
  await db.documents.add({ ...base, pages: [pg('a'), pg('b'), pg('c')] } as never)
  // here: a page after a, and b taken out
  await db.documents.update('nb', { pages: [pg('a'), pg('mine'), pg('c')] as never, updatedAt: '2026-12-25T01:00:00.000Z' })
  await syncNow()
  expect((await db.documents.get('nb'))?.gonePages).toEqual(['b'])
  // the other device only knew a, b, c: it took out c and added one at the end, and uploaded last
  let sent = false
  onPull = async () => {
    if (sent) return []
    sent = true
    return [
      {
        tbl: 'documents',
        key: 'nb',
        data: { ...base, title: 'Renamed', pages: [pg('a'), pg('b'), pg('theirs')], gonePages: ['c'], updatedAt: '2026-12-25T02:00:00.000Z' },
        deleted: false,
        rev: 9,
      } as RemoteRow,
    ]
  }
  await syncNow()
  const d = await db.documents.get('nb')
  expect(d?.title).toBe('Renamed')
  expect(d?.pages.map((p) => p.id)).toEqual(['a', 'mine', 'b', 'theirs'])
  // and the other device hears about it
  await syncNow()
  expect((pushed.filter((r) => r.key === 'nb').at(-1)?.data as { pages: { id: string }[] }).pages.map((p) => p.id)).toEqual(['a', 'mine', 'b', 'theirs'])
  stopSync()
})

it('a file that can’t be uploaded doesn’t hold up the rest', async () => {
  onPull = async () => []
  await startSync()
  const T = '2026-12-25T00:00:00.000Z'
  await db.files.add({ id: 'bad', name: 'x.pdf', type: 'application/pdf', size: 1, blob: new Blob(['x']), createdAt: T } as never)
  await db.files.add({ id: 'good', name: 'y.pdf', type: 'application/pdf', size: 1, blob: new Blob(['y']), createdAt: T } as never)
  await db.notes.add({ id: 'after', title: 'After it', createdAt: T, updatedAt: T } as never)
  await syncNow()
  const keys = pushed.map((r) => r.key)
  expect(keys).toContain('after')
  expect(keys).toContain('good')
  expect(keys).not.toContain('bad')
  // still waiting to be sent, not forgotten
  expect(await db.syncOutbox.get('files:bad')).toBeTruthy()
  expect(await db.syncOutbox.count()).toBe(1)
  stopSync()
})

it('notebooks in your own storage stay out of Samut’s cloud, and nothing is forgotten', async () => {
  const { setNotebooksInCloud } = await import('./held')
  onPull = async () => []
  await startSync()
  setNotebooksInCloud(false)
  const T = '2026-12-26T00:00:00.000Z'
  await db.documents.add({ id: 'own', title: 'Mine', kind: 'notebook', pages: [], favorite: false, paper: 'white', isPlanner: false, createdAt: T, updatedAt: T } as never)
  await db.tasks.add({ id: 'task', title: 'Read', createdAt: T, updatedAt: T } as never)
  await vi.waitFor(async () => {
    await syncNow()
    expect(pushed.some((r) => r.key === 'task')).toBe(true)
  })
  expect(pushed.some((r) => r.key === 'own')).toBe(false)
  // back to Orbit's cloud: it goes now
  setNotebooksInCloud(true)
  await syncNow()
  expect(pushed.some((r) => r.key === 'own')).toBe(true)
  stopSync()
})

it('kept out of the cloud for long: newer work from another device isn’t replaced by the old copy here', async () => {
  const { setNotebooksInCloud } = await import('./held')
  onPull = async () => []
  await startSync()
  setNotebooksInCloud(false)
  const T = '2026-12-20T00:00:00.000Z'
  await db.documents.add({ id: 'held', title: 'Here, old', kind: 'notebook', pages: [], createdAt: T, updatedAt: T } as never)
  await new Promise((r) => setTimeout(r, 50))
  await syncNow()
  once([{ tbl: 'documents', key: 'held', data: { id: 'held', title: 'There, newer', kind: 'notebook', pages: [], createdAt: T, updatedAt: '2026-12-25T00:00:00.000Z' }, deleted: false, rev: 30 }])
  await syncNow()
  expect((await db.documents.get('held'))?.title).toBe('There, newer')
  setNotebooksInCloud(true)
  await syncNow()
  expect(pushed.filter((r) => r.key === 'held').some((r) => (r.data as { title?: string })?.title === 'Here, old')).toBe(false)
  stopSync()
})

it('a PDF deleted for good elsewhere stays while a copy of the notebook here uses it, and goes back up', async () => {
  onPull = async () => []
  await startSync()
  const T = '2026-12-20T00:00:00.000Z'
  await db.files.bulkAdd([{ id: 'pdf', name: 'x', type: 'application/pdf', size: 1, blob: new Blob(['x']), createdAt: T }, { id: 'alone', name: 'y', type: 'application/pdf', size: 1, blob: new Blob(['y']), createdAt: T }] as never)
  await db.documents.add({ id: 'copy', title: 'Copy', kind: 'pdf', fileId: 'pdf', pages: [], createdAt: T, updatedAt: T } as never)
  await new Promise((r) => setTimeout(r, 50))
  await syncNow()
  pushed.length = 0
  once([{ tbl: 'files', key: 'pdf', data: null, deleted: true, rev: 40 }, { tbl: 'files', key: 'alone', data: null, deleted: true, rev: 41 }])
  await syncNow()
  await syncNow()
  expect(await db.files.get('pdf')).toBeTruthy()
  expect(await db.files.get('alone')).toBeUndefined()
  expect(pushed.some((r) => r.key === 'pdf' && !r.deleted)).toBe(true)
  // deleted for good here: its bytes leave the cloud
  await db.files.delete('pdf')
  await vi.waitFor(async () => {
    await syncNow()
    expect(removed).toContain('pdf')
  })
  stopSync()
})

it('a bin emptied elsewhere takes the handwriting only where the notebook is gone too', async () => {
  onPull = async () => []
  await startSync()
  const T = '2026-12-20T00:00:00.000Z'
  const ink = (id: string, owner: string) => ({ id, ownerId: `${owner}:p`, type: 'stroke', data: {}, createdAt: T, updatedAt: T }) as never
  await db.documents.add({ id: 'back', title: 'Taken out of the bin', kind: 'notebook', pages: [], createdAt: T, updatedAt: T } as never)
  await db.canvasObjects.bulkAdd([ink('keep', 'back'), ink('go', 'nowhere')])
  await new Promise((r) => setTimeout(r, 50))
  await syncNow()
  once(['keep', 'go'].map((key, i) => ({ tbl: 'canvasObjects', key, data: { purged: true }, deleted: true, rev: 50 + i })))
  await syncNow()
  expect(await db.canvasObjects.get('keep')).toBeTruthy()
  expect(await db.canvasObjects.get('go')).toBeUndefined()
  stopSync()
})

it('signed out, changed, signed in again: newer work from another device isn’t replaced', async () => {
  onPull = async () => []
  await startSync()
  const T = '2026-12-20T00:00:00.000Z'
  stopSync()
  await db.documents.add({ id: 'out', title: 'Here, old', kind: 'notebook', pages: [], createdAt: T, updatedAt: T } as never)
  await new Promise((r) => setTimeout(r, 50))
  pushed.length = 0
  once([{ tbl: 'documents', key: 'out', data: { id: 'out', title: 'There, newer', kind: 'notebook', pages: [], createdAt: T, updatedAt: '2026-12-25T00:00:00.000Z' }, deleted: false, rev: 60 }])
  await startSync()
  await syncNow()
  expect((await db.documents.get('out'))?.title).toBe('There, newer')
  expect(pushed.some((r) => (r.data as { title?: string } | null)?.title === 'Here, old')).toBe(false)
  stopSync()
})

it('a PDF removed from the bin elsewhere together with its notebook doesn’t come back', async () => {
  onPull = async () => []
  await startSync()
  const T = '2026-12-20T00:00:00.000Z'
  await db.files.add({ id: 'binpdf', name: 'x', type: 'application/pdf', size: 1, blob: new Blob(['x']), createdAt: T } as never)
  await db.trash.add({ id: 'tr', type: 'document', itemId: 'gonedoc', title: 'x', deletedAt: T, payload: { document: { id: 'gonedoc', fileId: 'binpdf', pages: [] } } } as never)
  await new Promise((r) => setTimeout(r, 50))
  await syncNow()
  pushed.length = 0
  once([{ tbl: 'files', key: 'binpdf', data: null, deleted: true, rev: 70 }, { tbl: 'trash', key: 'tr', data: null, deleted: true, rev: 71 }])
  await syncNow()
  await syncNow()
  expect(await db.files.get('binpdf')).toBeUndefined()
  expect(pushed.some((r) => r.key === 'binpdf')).toBe(false)
  stopSync()
})

it('a full cloud: the file waits on this device, small things still go, and it goes once there is room', async () => {
  onPull = async () => []
  room = { used: 100, cap: 100 }
  const { useSync } = await import('./engine')
  const T = '2026-12-30T00:00:00.000Z'
  await startSync()
  await db.files.add({ id: 'late', name: 'z.pdf', type: 'application/pdf', size: 1, blob: new Blob(['z']), createdAt: T } as never)
  await db.tasks.add({ id: 'small', title: 'Read', createdAt: T, updatedAt: T } as never)
  await vi.waitFor(async () => {
    await syncNow()
    expect(pushed.some((r) => r.key === 'small')).toBe(true)
    expect(useSync.getState().noRoom).toBe(1)
  })
  expect(pushed.some((r) => r.key === 'late')).toBe(false)
  expect(await db.syncOutbox.get('files:late')).toBeTruthy()
  expect(await db.files.get('late')).toBeTruthy()
  expect(useSync.getState().notice).toContain('full')
  room = { used: 10, cap: 100 }
  await syncNow()
  expect(pushed.some((r) => r.key === 'late')).toBe(true)
  expect(useSync.getState().noRoom).toBe(0)
  stopSync()
})

it('a new iPad: notebooks are listed before their files, and the one opened comes first', async () => {
  const { bringFile } = await import('./bring')
  const T = '2026-12-25T00:00:00.000Z'
  got.length = 0
  let open: () => void = () => {}
  const held = new Promise<void>((r) => (open = r))
  wait = async (id) => void (id === 'f1' && (await held))
  once([
    ...['f1', 'f2', 'f3'].map((k, i) => ({ tbl: 'files', key: k, data: { id: k, name: k, type: 'application/pdf', size: 1, createdAt: T }, deleted: false, rev: 900 + i })),
    { tbl: 'documents', key: 'dl', data: { id: 'dl', title: 'L1', kind: 'pdf', fileId: 'f3', pages: [], createdAt: T, updatedAt: T }, deleted: false, rev: 910 },
  ] as RemoteRow[])
  await startSyncQuiet()
  // f1 is still on its way: the notebook is there, and the one opened now doesn't wait for it
  await vi.waitFor(async () => expect(got).toContain('f1'))
  expect(await db.documents.get('dl')).toBeTruthy()
  expect(await bringFile('f3', 5000, 20)).toBe(true)
  expect(await db.files.get('f3')).toBeTruthy()
  expect(got).toEqual(['f1', 'f3'])
  open()
  await vi.waitFor(async () => expect(await db.files.get('f2')).toBeTruthy(), 5000)
  expect(got).toEqual(['f1', 'f3', 'f2'])
  wait = async () => {}
  stopSync()
})
async function startSyncQuiet() {
  void startSync()
}

const T0 = '2026-12-25T00:00:00.000Z'
const fileRow = (k: string, rev: number) => ({ tbl: 'files', key: k, data: { id: k, name: k, type: 'application/pdf', size: 1, createdAt: T0 }, deleted: false, rev }) as RemoteRow
const held = () => {
  let open: () => void = () => {}
  const p = new Promise<void>((r) => (open = r))
  return { p, open: () => open() }
}

it('waiting for a file the cloud doesn’t list yet doesn’t stop the other downloads', async () => {
  const { bringFile } = await import('./bring')
  got.length = 0
  const h = held()
  wait = async (id) => void (id === 'g1' && (await h.p))
  once([fileRow('g1', 1000), fileRow('g2', 1001)])
  await startSyncQuiet()
  await vi.waitFor(() => expect(got).toContain('g1'))
  const waiting = bringFile('not-uploaded-yet', 3000, 20)
  h.open()
  await vi.waitFor(async () => expect(await db.files.get('g2')).toBeTruthy(), 1500)
  expect(await waiting).toBe(false)
  wait = async () => {}
  stopSync()
})

it('a file that keeps failing doesn’t keep the ones after it from coming', async () => {
  got.length = 0
  let later = 0
  const now = Date.now.bind(Date)
  const clock = vi.spyOn(Date, 'now').mockImplementation(() => now() + later)
  wait = async (id) => {
    if (id !== 'slowbad') return
    later += 30_000
    await new Promise((r) => setTimeout(r, 5))
    throw new Error('download failed')
  }
  // (something that can't go up yet: there is always something waiting to upload)
  await db.files.put({ id: 'bad', name: 'bad', type: 'application/pdf', size: 1, blob: new Blob(['x']), createdAt: T0 } as never)
  once([fileRow('slowbad', 1100), fileRow('after', 1101)])
  await startSyncQuiet()
  await vi.waitFor(async () => expect(await db.files.get('after')).toBeTruthy(), 2000)
  stopSync()
  wait = async () => {}
  clock.mockRestore()
  await new Promise((r) => setTimeout(r, 100))
})

it('another account: the files the last one was still getting don’t land in it', async () => {
  got.length = 0
  const h = held()
  wait = async (id) => void (id === 'a1' && (await h.p))
  once([fileRow('a1', 1200), fileRow('a2', 1201)])
  await startSyncQuiet()
  await vi.waitFor(() => expect(got).toContain('a1'))
  stopSync()
  uid = 'b'
  onPull = async () => []
  void startSync('upload')
  await new Promise((r) => setTimeout(r, 100))
  h.open()
  await new Promise((r) => setTimeout(r, 200))
  expect(await db.files.get('a1')).toBeUndefined()
  expect(await db.files.get('a2')).toBeUndefined()
  expect(Object.keys(((await db.syncMeta.get('missingFiles'))?.value ?? {}) as object)).not.toContain('a2')
  expect(pushed.filter((r) => r.key === 'a1')).toEqual([])
  wait = async () => {}
  stopSync()
  uid = 'u'
})
