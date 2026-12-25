import 'fake-indexeddb/auto'
import { describe, expect, it } from 'vitest'
import { goneAfter, withPagesOf } from './pagesMerge'
import { db } from './db'

const pg = (ids: string) => [...ids].map((id) => ({ id })) as never[]
const ids = (d: { pages: Array<{ id: string }> }) => d.pages.map((p) => p.id).join('')

describe('pages of two copies', () => {
  it('puts back what the newest never knew, in its place, and not what was taken out', () => {
    expect(ids(withPagesOf({ pages: pg('abd'), gonePages: ['c'] }, { pages: pg('abxcyd'), gonePages: [] }))).toBe('abxyd')
    expect(ids(withPagesOf({ pages: pg('bc'), gonePages: [] }, { pages: pg('xbc'), gonePages: [] }))).toBe('xbc')
  })
  it('both devices end with the same pages', () => {
    const a = { pages: pg('a1bc'), gonePages: [] as string[] }
    const b = { pages: pg('ab2'), gonePages: ['c'] }
    const one = withPagesOf(b, a)
    const two = withPagesOf(one, b)
    expect(ids(one)).toBe('a1b2')
    expect(two).toBe(one)
  })
  it('is the same object when nothing is missing, or when the copy can’t say what was taken out', () => {
    const d = { pages: pg('ab'), gonePages: ['c'] }
    expect(withPagesOf(d, { pages: pg('abc') })).toBe(d)
    const old = { pages: pg('ab') }
    expect(withPagesOf(old, { pages: pg('abc') })).toBe(old)
  })
  it('a page brought back with Undo is no longer taken out', () => {
    const gone = goneAfter(pg('abc'), pg('ac'))
    expect(gone).toEqual(['b'])
    expect(goneAfter(pg('ac'), pg('abc'), gone)).toEqual([])
  })
  it('is kept by every change, also of a notebook from before', async () => {
    await db.documents.add({ id: 'd', title: 'x', pages: pg('abc') } as never)
    expect((await db.documents.get('d'))?.gonePages).toEqual([])
    await db.documents.update('d', { pages: pg('ac') })
    await db.documents.update('d', { title: 'y' })
    expect((await db.documents.get('d'))?.gonePages).toEqual(['b'])
    const d = (await db.documents.get('d'))!
    await db.documents.put({ id: 'd', title: 'z', pages: pg('a') } as never)
    expect((await db.documents.get('d'))?.gonePages).toEqual(['b', 'c'])
    expect(d.title).toBe('y')
  })
})
