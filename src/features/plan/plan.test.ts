import { expect, test, vi } from 'vitest'
vi.mock('../../db/db', () => ({ db: { documents: { update: vi.fn() } } }))
vi.mock('../../native', () => ({ isIosApp: false, OrbitNative: {} }))
import { isTester, keepPages } from './plan'
import type { OrbitDocument } from '../../db/types'

test('accounts made by 26 December are the testers', () => {
  expect(isTester({ since: '2026-12-15T04:00:00Z' })).toBe(true)
  expect(isTester({ since: '2026-12-26T16:59:00Z' })).toBe(true)
  expect(isTester({ since: '2026-12-26T17:01:00Z' })).toBe(false)
  expect(isTester({})).toBe(false)
  expect(isTester(null)).toBe(false)
})
test('a Free import keeps its first pages', async () => {
  const d = { id: 'a', pages: Array.from({ length: 130 }, (_, i) => ({ id: String(i) })) } as unknown as OrbitDocument
  await keepPages(d, 0)
  expect(d.pages.length).toBe(130)
  await keepPages(d, 100)
  expect(d.pages.map((p) => p.id).slice(-1)).toEqual(['99'])
})
