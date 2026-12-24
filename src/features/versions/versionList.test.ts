import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it } from 'vitest'
import { db } from '../../db/db'
import { versionList } from './versions'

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
