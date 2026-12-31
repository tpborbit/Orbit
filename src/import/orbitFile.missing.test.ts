// An Orbit file (a share, a folder backup) is never written without a picture that is still on its way here.
import 'fake-indexeddb/auto'
import { expect, it } from 'vitest'
import { db } from '../db/db'
import { exportOrbitFile } from './orbitFile'

it('refuses while a picture of the notebook is still downloading', async () => {
  const T = '2026-12-25T00:00:00.000Z'
  const doc = { id: 'd', title: 'L1', kind: 'notebook', pages: [{ id: 'p', source: { kind: 'template', template: 'blank' }, width: 595, height: 842, rotation: 0 }], createdAt: T, updatedAt: T } as never
  await db.canvasObjects.add({ id: 'o', ownerId: 'd:p', type: 'image', data: { fileId: 'pic' }, createdAt: T, updatedAt: T } as never)
  await db.syncMeta.put({ key: 'missingFiles', value: { pic: { id: 'pic' } } })
  await expect(exportOrbitFile(doc)).rejects.toThrow(/downloading/)
})
