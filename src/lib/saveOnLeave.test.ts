// Saves waiting on a timer run at once when Orbit is left, and a merged save keeps every field typed.
import { describe, expect, it, vi } from 'vitest'
import { debounce, debounceMerge, flushPendingSaves, saveOnLeave } from './util'

describe('saving when Orbit is left', () => {
  it('a waiting debounced save runs on leaving, once', () => {
    vi.useFakeTimers()
    const fn = vi.fn()
    const d = debounce(fn, 400)
    d('a')
    d('b')
    flushPendingSaves()
    expect(fn).toHaveBeenCalledTimes(1)
    expect(fn).toHaveBeenLastCalledWith('b')
    vi.advanceTimersByTime(1000)
    expect(fn).toHaveBeenCalledTimes(1)
    vi.useRealTimers()
  })

  it('a save that already ran is not run again on leaving', () => {
    vi.useFakeTimers()
    const fn = vi.fn()
    const d = debounce(fn, 400)
    d(1)
    vi.advanceTimersByTime(500)
    flushPendingSaves()
    expect(fn).toHaveBeenCalledTimes(1)
    vi.useRealTimers()
  })

  it('a cancelled save stays cancelled', () => {
    const fn = vi.fn()
    const d = debounce(fn, 400)
    d(1)
    d.cancel()
    flushPendingSaves()
    expect(fn).not.toHaveBeenCalled()
  })

  it('saveOnLeave: done() before leaving means it never runs', () => {
    const f = vi.fn()
    const done = saveOnLeave(f)
    done()
    flushPendingSaves()
    expect(f).not.toHaveBeenCalled()
    const g = vi.fn()
    saveOnLeave(g)
    flushPendingSaves()
    flushPendingSaves()
    expect(g).toHaveBeenCalledTimes(1)
  })

  it('debounceMerge keeps the title and the body typed within the delay', () => {
    vi.useFakeTimers()
    const fn = vi.fn()
    const m = debounceMerge<{ title?: string; body?: string }>(fn, 400)
    m({ title: 'Lecture 8' })
    m({ body: 'β-blockers' })
    m({ body: 'β-blockers: propranolol' })
    vi.advanceTimersByTime(500)
    expect(fn).toHaveBeenCalledTimes(1)
    expect(fn).toHaveBeenCalledWith({ title: 'Lecture 8', body: 'β-blockers: propranolol' })
    m({ title: 'L8' })
    flushPendingSaves()
    expect(fn).toHaveBeenLastCalledWith({ title: 'L8' })
    vi.useRealTimers()
  })
})
