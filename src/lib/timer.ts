/**
 * Pure Pomodoro timer logic based on absolute timestamps.
 * The remaining time is always *computed* from wall-clock time, never decremented,
 * so it stays correct across inactive tabs, navigation and page reloads.
 */
import type { FocusMode } from '../db/types'

export interface TimerState {
  mode: FocusMode
  status: 'idle' | 'running' | 'paused'
  plannedMs: number
  /** Active time accumulated before the current running segment */
  accumulatedMs: number
  /** Epoch ms when the current running segment began (only while running) */
  segmentStartedAt: number | null
  /** Epoch ms when the session was first started */
  startedAt: number | null
  sessionId: string | null
  /** Focus sessions completed since the last long break */
  focusCount: number
  taskId?: string
  projectId?: string
  subject?: string
  /** what the user said they will do (café mode "I will…") */
  note?: string
}

export const initialTimer = (mode: FocusMode, plannedMs: number): TimerState => ({
  mode,
  status: 'idle',
  plannedMs,
  accumulatedMs: 0,
  segmentStartedAt: null,
  startedAt: null,
  sessionId: null,
  focusCount: 0,
})

export function elapsed(s: TimerState, now: number) {
  return s.accumulatedMs + (s.status === 'running' && s.segmentStartedAt !== null ? Math.max(0, now - s.segmentStartedAt) : 0)
}

export function remaining(s: TimerState, now: number) {
  return Math.max(0, s.plannedMs - elapsed(s, now))
}

/** Wall-clock instant at which a running timer reaches zero. */
export function endsAt(s: TimerState) {
  if (s.status !== 'running' || s.segmentStartedAt === null) return null
  return s.segmentStartedAt + (s.plannedMs - s.accumulatedMs)
}

export function start(s: TimerState, now: number, sessionId: string): TimerState {
  if (s.status === 'running') return s
  if (s.status === 'paused') return resume(s, now)
  return { ...s, status: 'running', accumulatedMs: 0, segmentStartedAt: now, startedAt: now, sessionId }
}

export function pause(s: TimerState, now: number): TimerState {
  if (s.status !== 'running') return s
  return { ...s, status: 'paused', accumulatedMs: elapsed(s, now), segmentStartedAt: null }
}

export function resume(s: TimerState, now: number): TimerState {
  if (s.status !== 'paused') return s
  return { ...s, status: 'running', segmentStartedAt: now }
}

export function isFinished(s: TimerState, now: number) {
  return s.status === 'running' && remaining(s, now) <= 0
}

/** Returns to idle for the same mode, keeping preferences and cycle count. */
export function reset(s: TimerState, plannedMs = s.plannedMs): TimerState {
  return { ...s, status: 'idle', plannedMs, accumulatedMs: 0, segmentStartedAt: null, startedAt: null, sessionId: null }
}

/** Which mode follows a completed session. */
export function nextMode(s: TimerState, sessionsBeforeLong: number): { mode: FocusMode; focusCount: number } {
  if (s.mode !== 'focus') return { mode: 'focus', focusCount: s.mode === 'long_break' ? 0 : s.focusCount }
  const count = s.focusCount + 1
  return count >= Math.max(1, sessionsBeforeLong) ? { mode: 'long_break', focusCount: count } : { mode: 'short_break', focusCount: count }
}
