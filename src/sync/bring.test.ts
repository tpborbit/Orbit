// The file you wait for comes first, and a file that can't be had doesn't keep you waiting.
import 'fake-indexeddb/auto'
import { expect, it } from 'vitest'
import { db } from '../db/db'
import { bringFile, bringFrom } from './bring'

const put = (id: string) => db.files.put({ id, name: id, type: 'application/pdf', size: 1, blob: new Blob(['x']), createdAt: '2026-12-31T00:00:00.000Z' } as never)

it('asks again until its record is known, then gets it', async () => {
  let asked = 0
  const stop = bringFrom(async (id) => (++asked < 3 ? null : (await put(id), true)))
  expect(await bringFile('a', 5000, 10)).toBe(true)
  expect(asked).toBe(3)
  stop()
})
it('says no at once when nobody has it', async () => {
  const stop = bringFrom(async () => false)
  const t = Date.now()
  expect(await bringFile('b', 5000, 10)).toBe(false)
  expect(Date.now() - t).toBeLessThan(500)
  stop()
})
it('gives up after a while', async () => {
  const stop = bringFrom(async () => null)
  expect(await bringFile('c', 80, 10)).toBe(false)
  stop()
})
