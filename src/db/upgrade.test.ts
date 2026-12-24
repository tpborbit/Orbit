// A database made by any earlier Orbit opens in this one with everything still in it.
import 'fake-indexeddb/auto'
import Dexie from 'dexie'
import { afterEach, describe, expect, it } from 'vitest'
import { OrbitDB } from './db'

const V1 = {
  workspaces: 'id, name',
  boards: 'id, workspaceId, projectId, plannerDate, updatedAt',
  canvasObjects: 'id, ownerId, type, [ownerId+type]',
  documents: 'id, workspaceId, projectId, linkedDate, updatedAt',
  files: 'id',
  thumbs: 'key',
  tasks: 'id, status, dueDate, projectId, completedAt, scheduledStart, updatedAt',
  projects: 'id, status',
  goals: 'id',
  events: 'id, start, end',
  habits: 'id',
  habitLogs: 'id, habitId, date',
  dayPlans: 'date',
  focusSessions: 'id, date, taskId, projectId, startedAt',
  notes: 'id, workspaceId, projectId, updatedAt',
  videoCategories: 'id',
  videos: 'id, videoId, categoryId, createdAt',
  playlists: 'id',
  settings: 'id',
}
/** what each later version added (as shipped: never changed) */
const STEPS: Record<number, Record<string, string>> = {
  2: { documents: 'id, workspaceId, projectId, linkedDate, updatedAt, folderId', folders: 'id, parentId, name' },
  3: { recordings: 'id, ownerKey, createdAt' },
  4: { stickers: 'id, createdAt' },
  5: { syncOutbox: '&k, at', syncMeta: 'key' },
  6: { trash: 'id, kind, itemId, deletedAt' },
  7: { versions: 'id, docId, at' },
  8: { cards: 'id, deck, due' },
  9: { handwritings: 'id, updatedAt' },
}
const NAME = 'orbit-upgrade-test'

/** the database as Orbit at version `v` left it, with something in every table */
async function madeBy(v: number) {
  const old = new Dexie(NAME)
  old.version(1).stores(V1)
  for (let k = 2; k <= v; k++) old.version(k).stores(STEPS[k])
  await old.open()
  for (const t of old.tables) {
    const key = t.schema.primKey.keyPath as string
    const extra = t.name === 'documents' ? (v === 1 ? { folder: 'Pharmacology' } : { folderId: 'f1' }) : {}
    await t.add({ [key]: 'one', title: `kept ${t.name}`, ...extra })
  }
  const names = old.tables.map((t) => t.name)
  old.close()
  return names
}

describe('opening a database from an earlier Orbit', () => {
  afterEach(() => Dexie.delete(NAME))

  for (let v = 1; v <= 9; v++)
    it(`version ${v}: nothing lost, every table there`, async () => {
      const names = await madeBy(v)
      const db = new OrbitDB(NAME)
      await db.open()
      expect(db.verno).toBe(9)
      for (const n of names) expect(await db.table(n).get('one'), n).toMatchObject({ title: `kept ${n}` })
      // each table the app knows is a real one: read inside one transaction over all of them
      await db.transaction('r', db.tables, async () => {
        for (const t of db.tables) await t.count()
      })
      if (v === 1) {
        const d = await db.documents.get('one')
        expect((await db.folders.get(d!.folderId!))?.name).toBe('Pharmacology')
      }
      db.close()
    })
})
