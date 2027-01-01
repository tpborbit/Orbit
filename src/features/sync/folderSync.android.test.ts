// Android has the one sync folder too: the same files as the iPad writes (folderSync.ts), off until a folder is chosen.
import 'fake-indexeddb/auto'
import { describe, expect, it, vi } from 'vitest'

const files = new Map<string, string>()
let on = false
vi.mock('../../native', () => ({
  isNativeApp: true,
  isIosApp: false,
  isAndroidApp: true,
  trail: () => {},
  OrbitNative: {
    syncSlots: async () => ({ slots: [], on: on ? ['other'] : [], wanted: on ? ['other'] : [] }),
    syncSet: async (o: { on: boolean }) => ({ on: (on = o.on) }),
    syncRead: async ({ path }: { path: string }) => (files.has(path) ? { exists: true, text: files.get(path) } : { exists: false }),
    syncWrite: async ({ path, text }: { path: string; text: string }) => (files.set(path, text), { ok: true }),
    syncList: async ({ dir }: { dir: string }) => ({ names: [...files.keys()].filter((k) => k.startsWith(`${dir}/`)).map((k) => k.slice(dir.length + 1)) }),
    syncStat: async () => ({ at: {} }),
    syncCopy: async () => ({ ok: true }),
    syncHealth: async () => ({ full: false, uploading: 0 }),
  },
}))

const { db } = await import('../../db/db')
const { chooseFolder, startFolderSync, syncLibrary, useFolders } = await import('./folderSync')

describe('the sync folder on Android', () => {
  it('writes nothing until a folder is chosen, then the iPad’s layout', async () => {
    await startFolderSync()
    await db.documents.add({ id: 'd1', title: 'Heart', kind: 'notebook', pages: [], favorite: false, paper: 'white', isPlanner: false, createdAt: '2026-12-01T00:00:00Z', updatedAt: '2026-12-01T00:00:00Z' } as never)
    await syncLibrary(true)
    expect(files.size).toBe(0)
    await chooseFolder('other', true)
    await vi.waitFor(() => expect(useFolders.getState().phase).toBe('done'), { timeout: 10_000 })
    expect(JSON.parse(files.get('library.json')!).tables.documents.d1.title).toBe('Heart')
  })
})
