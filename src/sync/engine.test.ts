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
vi.mock('./backend', () => ({
  OfflineError: class extends Error {},
  isOffline: () => false,
  getBackend: () => ({
    user: async () => ({ id: 'u', email: null }),
    push: async (rows: RemoteRow[]) => void pushed.push(...rows),
    pull: () => onPull(),
    uploadFile: async () => {},
    downloadFile: async () => new Blob(),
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
