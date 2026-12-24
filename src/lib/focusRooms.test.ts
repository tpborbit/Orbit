import { describe, expect, it } from 'vitest'
import type { FocusPrefs } from '../db/types'
import { breakNow, cupFor, patchFocusPrefs, presetOf } from './focusRooms'

const prefs: FocusPrefs = { focusMin: 25, shortBreakMin: 5, longBreakMin: 15, sessionsBeforeLong: 4, autoStartNext: false, autoStartBreak: true, sound: true, notifications: false, preset: '25/5' }

describe('focus rooms', () => {
  it('names the presets', () => {
    expect(presetOf(25, 5)).toBe('25/5')
    expect(presetOf(50, 10)).toBe('50/10')
    expect(presetOf(25, 10)).toBe('custom')
  })

  it('keeps every other setting, the preset in step and the numbers in range', () => {
    const p = patchFocusPrefs({ ...prefs, sound: false }, { focusMin: 50, shortBreakMin: 10 })
    expect(p).toMatchObject({ focusMin: 50, shortBreakMin: 10, preset: '50/10', sound: false, longBreakMin: 15 })
    expect(patchFocusPrefs(prefs, { focusMin: 0 }).focusMin).toBe(1)
    expect(patchFocusPrefs(prefs, { focusMin: NaN }).focusMin).toBe(25)
    expect(patchFocusPrefs(prefs, { keepAwake: false }).keepAwake).toBe(false)
  })

  it('pours a cup by length', () => {
    expect([25, 45, 60].map((m) => cupFor(m))).toEqual(['tall', 'grande', 'venti'])
    expect(cupFor(25, true)).toBe('unlimited')
  })

  it('offers the long break when it is due', () => {
    expect(breakNow(0, 4)).toBe('short_break')
    expect(breakNow(4, 4)).toBe('long_break')
  })
})
