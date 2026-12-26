import { describe, expect, it, vi } from 'vitest'
import { adminFlag } from './adminFlag'

const settle = () => new Promise((r) => setTimeout(r))

describe('adminFlag', () => {
  it('yes only for the admin account, asked once', async () => {
    const ask = vi.fn().mockResolvedValue(true)
    const changed = vi.fn()
    const is = adminFlag(ask, changed)
    expect(is(undefined)).toBe(false)
    expect(is('a')).toBe(false)
    await settle()
    expect(is('a')).toBe(true)
    expect(changed).toHaveBeenCalledOnce()
    expect(ask).toHaveBeenCalledOnce()
    ask.mockResolvedValue(false)
    expect(is('b')).toBe(false)
    await settle()
    expect(is('b')).toBe(false)
  })
  it('asks again after a failure', async () => {
    const ask = vi.fn().mockRejectedValueOnce(new Error('offline')).mockResolvedValue(true)
    const is = adminFlag(ask, () => {})
    is('a')
    await settle()
    is('a')
    await settle()
    expect(is('a')).toBe(true)
  })
})
