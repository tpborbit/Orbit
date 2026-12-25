// Backup folders: iCloud out of reach is noticed and made up for, though "On this iPad" took its copy.
import 'fake-indexeddb/auto'
import { expect, it, vi } from 'vitest'
const store = new Map<string, string>()
vi.stubGlobal('localStorage', { getItem: (k: string) => store.get(k) ?? null, setItem: (k: string, v: string) => void store.set(k, v), removeItem: (k: string) => void store.delete(k) })
let missed: string[] = ['icloud']
const backupWrite = vi.fn(async (_o: { name: string; only?: string[] }) => ({ written: 1, missed }))
vi.mock('../../native', () => ({ isNativeApp: true, isIosApp: true, isAndroidApp: false, OrbitNative: { backupTargets: async () => ({ on: true }), backupWrite } }))
vi.mock('../../import/orbitFile', () => ({ exportOrbitPdf: async () => new Blob(['pdf']) }))
vi.mock('../nativeEditor/snapshots', () => ({ canvasData: async () => ({}) }))
const { db } = await import('../../db/db')
const { backupChanged, backupLong, backupMissed } = await import('./folderBackup')

it('the folder that missed the copy gets it next time, and only that one', async () => {
  await db.documents.add({ id: 'd', title: 'L8', createdAt: '1', updatedAt: '1', pages: [] } as never)
  expect(await backupChanged()).toBe(1)
  expect(backupMissed()).toBe(1)
  missed = []
  expect(await backupChanged()).toBe(1)
  expect(backupWrite.mock.lastCall?.[0].only).toEqual(['icloud'])
  expect(backupMissed()).toBe(0)
  expect(await backupChanged()).toBe(0)
  expect(backupWrite).toHaveBeenCalledTimes(2)
})

it('a notebook too long to back up is named, not passed over in silence', async () => {
  await db.documents.add({ id: 'big', title: 'Textbook', createdAt: '2', updatedAt: '2', pages: Array.from({ length: 401 }, (_, i) => ({ id: String(i) })) } as never)
  await backupChanged(true)
  expect(backupLong()).toEqual(['Textbook'])
})
