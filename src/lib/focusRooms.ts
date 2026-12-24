/** Small rules shared by the three focus rooms (Timer, Cookie oven, Café). */
import type { FocusMode, FocusPrefs } from '../db/types'
import type { CupSize } from '../stores/focus'

/** the named preset a pair of lengths is ("custom" for anything else), so every device shows the same choice */
export function presetOf(focusMin: number, shortBreakMin: number): FocusPrefs['preset'] {
  return focusMin === 25 && shortBreakMin === 5 ? '25/5' : focusMin === 50 && shortBreakMin === 10 ? '50/10' : 'custom'
}

/** what a change of the timer's settings gives: numbers kept in range, the preset's name in step */
export function patchFocusPrefs(p: FocusPrefs, patch: Partial<FocusPrefs>): FocusPrefs {
  const next = { ...p, ...patch }
  const within = (v: number, lo: number, hi: number, was: number) => (Number.isFinite(v) ? Math.max(lo, Math.min(hi, Math.round(v))) : was)
  next.focusMin = within(next.focusMin, 1, 240, p.focusMin)
  next.shortBreakMin = within(next.shortBreakMin, 1, 120, p.shortBreakMin)
  next.longBreakMin = within(next.longBreakMin, 1, 120, p.longBreakMin)
  next.sessionsBeforeLong = within(next.sessionsBeforeLong, 1, 12, p.sessionsBeforeLong)
  next.preset = presetOf(next.focusMin, next.shortBreakMin)
  return next
}

/** the cup a session's length comes in (café sessions keep their cup in the focus log) */
export function cupFor(minutes: number, noLimit = false): CupSize {
  return noLimit ? 'unlimited' : minutes <= 30 ? 'tall' : minutes <= 50 ? 'grande' : 'venti'
}

/** which break "take a break now" starts: the long one when it is due */
export function breakNow(focusCount: number, sessionsBeforeLong: number): FocusMode {
  return focusCount > 0 && focusCount >= Math.max(1, sessionsBeforeLong) ? 'long_break' : 'short_break'
}
