// Backup folders: two notebooks with the same title never take each other's place.
import 'fake-indexeddb/auto'
import { expect, it, vi } from 'vitest'
const store = new Map<string, string>()
vi.stubGlobal('localStorage', { getItem: (k: string) => store.get(k) ?? null, setItem: (k: string, v: string) => void store.set(k, v) })
vi.mock('../../native', () => ({ isNativeApp: false, OrbitNative: {} }))
const { db } = await import('../../db/db')
const { backupName } = await import('./folderBackup')

it('same title in two folders: two files, and the first keeps its plain name', async () => {
  const doc = (id: string, title: string, createdAt: string) => ({ id, title, createdAt, updatedAt: createdAt, pages: [] }) as never
  const a = doc('aaaaaaaa1', 'Lecture 1', '2026-01-01'),
    b = doc('bbbbbbbb2', 'lecture 1', '2026-02-01'),
    c = doc('cccccccc3', 'Lecture 2', '2026-02-01')
  await db.documents.bulkAdd([a, b, c])
  expect(await backupName(a)).toBe('Lecture 1')
  expect(await backupName(b)).toBe('lecture 1 (bbbbbb)')
  expect(await backupName(c)).toBe('Lecture 2')
})
