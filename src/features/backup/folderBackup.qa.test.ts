// What the backup folders keep.
import 'fake-indexeddb/auto'
import { expect, it, vi } from 'vitest'
const store = new Map<string, string>()
vi.stubGlobal('localStorage', { getItem: (k: string) => store.get(k) ?? null, setItem: (k: string, v: string) => void store.set(k, v), removeItem: (k: string) => void store.delete(k) })
const backupWrite = vi.fn(async (_o: { name: string }) => ({ written: 1, missed: [] as string[] }))
vi.mock('../../native', () => ({ isNativeApp: true, isIosApp: true, isAndroidApp: false, OrbitNative: { backupTargets: async () => ({ on: true }), backupWrite } }))
vi.mock('../../import/orbitFile', () => ({ exportOrbitPdf: async () => new Blob(['pdf']) }))
vi.mock('../nativeEditor/snapshots', () => ({ canvasData: async () => ({}) }))
const { db } = await import('../../db/db')
const { backupChanged, backupName } = await import('./folderBackup')
const doc = (id: string, title: string, createdAt: string) => ({ id, title, createdAt, updatedAt: createdAt, pages: [] }) as never

it('BUG11 the second "Anatomy" takes over the first one’s file once the first is deleted', async () => {
  const a = doc('aaaaaaaa1', 'Anatomy', '1'), b = doc('bbbbbbbb2', 'Anatomy', '2')
  await db.documents.bulkAdd([a, b])
  const before = await backupName(b)
  await db.documents.delete('aaaaaaaa1') // to the bin
  expect(await backupName(b)).toBe(before)
})

it('BUG12 whiteboards are never backed up', async () => {
  await db.documents.clear()
  await db.boards.add({ id: 'w', name: 'Board', background: { color: 'white', pattern: 'none' }, createdAt: '1', updatedAt: '1' } as never)
  backupWrite.mockClear()
  await backupChanged(true)
  expect(backupWrite).toHaveBeenCalled()
})
