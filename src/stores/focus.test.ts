import { afterAll, beforeAll, describe, expect, it, vi } from 'vitest'

// the focus clock: what it writes to the disk and how often it wakes the iPad
let writes = 0
const kept = new Map<string, string>()
const local = {
  getItem: (k: string) => kept.get(k) ?? null,
  setItem: (k: string, v: string) => {
    writes++
    kept.set(k, v)
  },
  removeItem: (k: string) => void kept.delete(k),
}
type Mod = typeof import('./focus')
let m: Mod

beforeAll(async () => {
  vi.useFakeTimers()
  vi.setSystemTime(new Date('2026-12-25T09:00:00'))
  vi.stubGlobal('localStorage', local)
  vi.stubGlobal('window', { localStorage: local })
  vi.stubGlobal('document', { addEventListener: () => {} })
  m = await import('./focus')
  m.startFocusTicker()
})
afterAll(() => {
  vi.useRealTimers()
  vi.unstubAllGlobals()
})

describe('the focus clock', () => {
  it('rests while no timer runs', () => {
    vi.advanceTimersByTime(1000)
    let changes = 0
    const un = m.useFocus.subscribe(() => changes++)
    writes = 0
    vi.advanceTimersByTime(60_000)
    un()
    // before: 240 changes and 240 writes a minute
    expect(changes).toBeLessThanOrEqual(1)
    expect(writes).toBeLessThanOrEqual(1)
  })

  it('counts four times a second while it runs, and is stored once', () => {
    writes = 0
    m.useFocus.getState().start()
    const stored = JSON.parse(kept.get('orbit-focus')!) as { state: { timer: { status: string } } }
    expect(stored.state.timer.status).toBe('running')
    expect(writes).toBe(1)
    const at = m.useFocus.getState().now
    vi.advanceTimersByTime(10_000)
    expect(m.useFocus.getState().now - at).toBe(10_000)
    expect(writes).toBe(1)
  })

  it('stores every change of the timer', () => {
    m.useFocus.getState().pause()
    const paused = JSON.parse(kept.get('orbit-focus')!) as { state: { timer: { status: string; accumulatedMs: number } } }
    expect(paused.state.timer).toMatchObject({ status: 'paused', accumulatedMs: 10_000 })
    vi.advanceTimersByTime(5 * 60_000)
    m.useFocus.getState().resume()
    vi.advanceTimersByTime(1000)
    const t = m.useFocus.getState()
    expect(t.timer.status).toBe('running')
    // the pause didn't count
    expect(t.now - t.timer.segmentStartedAt!).toBe(1000)
  })
})

describe('writtenOnce', () => {
  it('writes the same text once, and again after it was removed', () => {
    const s = m.writtenOnce(local)
    writes = 0
    s.setItem('a', '1')
    s.setItem('a', '1')
    s.setItem('a', '2')
    expect(writes).toBe(2)
    s.removeItem('a')
    s.setItem('a', '2')
    expect(kept.get('a')).toBe('2')
  })
})
