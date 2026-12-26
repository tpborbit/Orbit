import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it } from 'vitest'
import { db } from '../../db/db'
import type { OrbitDocument } from '../../db/types'
import { restoreVersion, snapshotDoc, versionList } from './versions'

const v = (id: string, docId: string, at: number) => ({ id, docId, at, title: 'T', pages: 2, changed: 3, blob: new Blob(['x']), gz: false })

describe('versionList', () => {
  beforeEach(async () => {
    await db.versions.clear()
  })
  it('only this notebook, newest first, without the packed copies', async () => {
    await db.versions.bulkAdd([v('a', 'one', 1), v('b', 'two', 2), v('c', 'one', 3)])
    expect(await versionList('one')).toEqual([
      { id: 'c', at: 3, pages: 2, changed: 3 },
      { id: 'a', at: 1, pages: 2, changed: 3 },
    ])
    expect(await versionList('none')).toEqual([])
  })
})

describe('a copy of a version', () => {
  it('is locked when the notebook has been locked since', async () => {
    await db.versions.clear()
    const doc = { id: 'locked-later', title: 'T', pages: [{ id: 'p' }], createdAt: '2026-01-01', updatedAt: '2026-01-01' } as unknown as OrbitDocument
    await db.documents.put(doc)
    await snapshotDoc(doc.id, true)
    await db.documents.update(doc.id, { locked: true })
    const [v] = await versionList(doc.id)
    const id = await restoreVersion(v.id, true)
    expect((await db.documents.get(id!))?.locked).toBe(true)
  })
})
