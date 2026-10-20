import { describe, expect, it } from 'vitest'
import { elapsed, endsAt, initialTimer, isFinished, nextMode, pause, remaining, reset, resume, start } from './timer'

const MIN = 60_000

describe('timer', () => {
  it('counts down from absolute timestamps, not ticks', () => {
    let s = initialTimer('focus', 25 * MIN)
    s = start(s, 1_000, 'a')
    expect(remaining(s, 1_000)).toBe(25 * MIN)
    // 10 minutes later, regardless of how many intervals fired
    expect(remaining(s, 1_000 + 10 * MIN)).toBe(15 * MIN)
    expect(endsAt(s)).toBe(1_000 + 25 * MIN)
  })

  it('pause freezes elapsed time and resume continues', () => {
    let s = start(initialTimer('focus', 25 * MIN), 0, 'a')
    s = pause(s, 5 * MIN)
    expect(remaining(s, 60 * MIN)).toBe(20 * MIN) // time passing while paused doesn't count
    s = resume(s, 60 * MIN)
    expect(remaining(s, 62 * MIN)).toBe(18 * MIN)
    expect(elapsed(s, 62 * MIN)).toBe(7 * MIN)
  })

  it('survives a serialize/deserialize round-trip (page refresh)', () => {
    const s = start(initialTimer('focus', 25 * MIN), 0, 'a')
    const restored = JSON.parse(JSON.stringify(s))
    expect(remaining(restored, 3 * MIN)).toBe(22 * MIN)
  })

  it('finishes only when time is actually up', () => {
    const s = start(initialTimer('focus', 1 * MIN), 0, 'a')
    expect(isFinished(s, 59_999)).toBe(false)
    expect(isFinished(s, 60_000)).toBe(true)
    expect(isFinished(pause(s, 30_000), 10 * MIN)).toBe(false)
  })

  it('double start does not reset a running session', () => {
    const s = start(initialTimer('focus', 25 * MIN), 0, 'a')
    expect(start(s, 5 * MIN, 'b')).toBe(s)
  })

  it('reset returns to idle', () => {
    const s = reset(start(initialTimer('focus', 25 * MIN), 0, 'a'))
    expect(s.status).toBe('idle')
    expect(remaining(s, 99 * MIN)).toBe(25 * MIN)
  })

  it('cycles to a long break after N focus sessions', () => {
    let s = initialTimer('focus', 1)
    s = { ...s, focusCount: 3 }
    expect(nextMode(s, 4)).toEqual({ mode: 'long_break', focusCount: 4 })
    expect(nextMode({ ...s, focusCount: 0 }, 4)).toEqual({ mode: 'short_break', focusCount: 1 })
    expect(nextMode({ ...s, mode: 'long_break', focusCount: 4 }, 4)).toEqual({ mode: 'focus', focusCount: 0 })
  })
})
