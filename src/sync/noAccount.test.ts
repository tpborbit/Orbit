import { beforeEach, expect, test, vi } from 'vitest'
import { setNoAccount, startsWithoutAccount } from './noAccount'

const kept = new Map<string, string>()
vi.stubGlobal('localStorage', { getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => void kept.set(k, v), removeItem: (k: string) => void kept.delete(k) })
beforeEach(() => kept.clear())

test('a new app opens without an account; the website asks to sign in', () => {
  expect(startsWithoutAccount(true)).toBe(true)
  expect(startsWithoutAccount(false)).toBe(false)
})
test('a sign-in that ran out asks again', () => {
  localStorage.setItem('orbit-last-user', '{"id":"a"}')
  expect(startsWithoutAccount(true)).toBe(false)
})
test('signing out, or asking to sign in, shows the sign-in screen', () => {
  setNoAccount(false)
  expect(startsWithoutAccount(true)).toBe(false)
  setNoAccount(true)
  expect(startsWithoutAccount(false)).toBe(true)
})
