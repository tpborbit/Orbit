import { create } from 'zustand'
import { persist } from 'zustand/middleware'
import { db } from '../db/db'
import { getSettings } from '../db/repo'
import type { FocusMode, FocusPrefs, FocusSession } from '../db/types'
import * as T from '../lib/timer'
import { newId, toDateKey } from '../lib/util'
import { toast } from '../components/glass/toast'

export const modeMinutes = (mode: FocusMode, p: FocusPrefs) =>
  mode === 'focus' ? p.focusMin : mode === 'short_break' ? p.shortBreakMin : p.longBreakMin

export const MODE_LABEL: Record<FocusMode, string> = {
  focus: 'Focus',
  short_break: 'Short break',
  long_break: 'Long break',
}

interface FocusStore {
  timer: T.TimerState
  now: number
  /** Study With Me video (StudyVideo.id) docked alongside the session */
  videoId: string | null
  videoOpen: boolean
  videoCollapsed: boolean
  videoSize: 's' | 'm' | 'l'
  /** where the user dragged the floating player (top-left, px); null = default corner */
  videoPos: { x: number; y: number } | null
  /** Playlist queue (StudyVideo ids) */
  queue: string[]
  tick: (now: number) => void
  start: () => void
  pause: () => void
  resume: () => void
  /** Stop early. Records the partial session if any focus time was spent. */
  reset: () => Promise<void>
  setMode: (mode: FocusMode) => Promise<void>
  setLink: (link: { taskId?: string; projectId?: string; subject?: string }) => void
  applyPrefs: (p: FocusPrefs) => void
  openVideo: (id: string | null, queue?: string[]) => void
  nextVideo: () => void
  setVideoCollapsed: (c: boolean) => void
  setVideoSize: (s: 's' | 'm' | 'l') => void
  setVideoPos: (p: { x: number; y: number } | null) => void
}

let completing: string | null = null

async function recordSession(t: T.TimerState, status: FocusSession['status'], endedAt: number) {
  if (!t.sessionId || t.startedAt === null) return
  const el = Math.min(T.elapsed(t, endedAt), t.plannedMs)
  if (status === 'interrupted' && el < 30_000) return // ignore accidental starts
  const s: FocusSession = {
    id: t.sessionId,
    mode: t.mode,
    taskId: t.taskId,
    projectId: t.projectId,
    subject: t.subject,
    plannedMs: t.plannedMs,
    startedAt: t.startedAt,
    endedAt,
    elapsedMs: el,
    status,
    date: toDateKey(t.startedAt),
  }
  // put() by id: idempotent, so a duplicate completion can never double count
  await db.focusSessions.put(s)
}

function chime() {
  try {
    const Ctx = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext
    const ctx = new Ctx()
    const notes = [880, 1174.66, 1567.98]
    notes.forEach((f, i) => {
      const o = ctx.createOscillator()
      const g = ctx.createGain()
      o.type = 'sine'
      o.frequency.value = f
      const t0 = ctx.currentTime + i * 0.18
      g.gain.setValueAtTime(0.0001, t0)
      g.gain.exponentialRampToValueAtTime(0.25, t0 + 0.02)
      g.gain.exponentialRampToValueAtTime(0.0001, t0 + 0.6)
      o.connect(g).connect(ctx.destination)
      o.start(t0)
      o.stop(t0 + 0.65)
    })
    setTimeout(() => ctx.close(), 1500)
  } catch {
    /* audio unavailable — ignore */
  }
}

export const useFocus = create<FocusStore>()(
  persist(
    (set, get) => ({
      timer: T.initialTimer('focus', 25 * 60_000),
      now: Date.now(),
      videoId: null,
      videoOpen: false,
      videoCollapsed: false,
      videoSize: 'm',
      videoPos: null,
      queue: [],

      tick: (now) => {
        set({ now })
        const t = get().timer
        if (T.isFinished(t, now) && t.sessionId && completing !== t.sessionId) {
          completing = t.sessionId
          void complete(t)
        }
      },

      start: () => {
        set((s) => ({ timer: T.start(s.timer, Date.now(), newId()), now: Date.now() }))
      },
      pause: () => set((s) => ({ timer: T.pause(s.timer, Date.now()) })),
      resume: () => set((s) => ({ timer: T.resume(s.timer, Date.now()) })),

      reset: async () => {
        const t = get().timer
        if (t.status !== 'idle') await recordSession(t, 'interrupted', Date.now())
        set((s) => ({ timer: T.reset(s.timer) }))
      },

      setMode: async (mode) => {
        const t = get().timer
        if (t.status !== 'idle') await recordSession(t, 'interrupted', Date.now())
        const prefs = (await getSettings()).focus
        set((s) => ({ timer: { ...T.reset(s.timer, modeMinutes(mode, prefs) * 60_000), mode } }))
      },

      setLink: (link) => set((s) => ({ timer: { ...s.timer, ...link } })),

      applyPrefs: (p) => {
        const t = get().timer
        if (t.status === 'idle') set({ timer: { ...t, plannedMs: modeMinutes(t.mode, p) * 60_000 } })
      },

      openVideo: (id, queue) => set({ videoId: id, videoOpen: !!id, videoCollapsed: false, queue: queue ?? [] }),
      nextVideo: () => {
        const { queue, videoId } = get()
        const i = queue.indexOf(videoId ?? '')
        if (i >= 0 && i < queue.length - 1) set({ videoId: queue[i + 1] })
      },
      setVideoCollapsed: (c) => set({ videoCollapsed: c }),
      setVideoSize: (videoSize) => set({ videoSize }),
      setVideoPos: (videoPos) => set({ videoPos }),
    }),
    {
      name: 'orbit-focus',
      version: 1,
      partialize: (s) => ({ timer: s.timer, videoId: s.videoId, videoOpen: s.videoOpen, videoCollapsed: s.videoCollapsed, videoSize: s.videoSize, videoPos: s.videoPos, queue: s.queue }),
    },
  ),
)

async function complete(t: T.TimerState) {
  // The session ended exactly when its time ran out — even if the app was closed then.
  const end = T.endsAt(t) ?? Date.now()
  const away = Date.now() - end > 5_000
  await recordSession(t, 'completed', end)
  const prefs = (await getSettings()).focus
  const { mode, focusCount } = T.nextMode(t, prefs.sessionsBeforeLong)
  const next: T.TimerState = {
    ...T.reset(t, modeMinutes(mode, prefs) * 60_000),
    mode,
    focusCount,
  }
  const autostart = prefs.autoStartNext && !away
  useFocus.setState({ timer: autostart ? T.start(next, Date.now(), newId()) : next })

  const msg =
    t.mode === 'focus'
      ? `Focus session complete${away ? ' (finished while you were away)' : ''}. Time for a ${MODE_LABEL[mode].toLowerCase()}.`
      : 'Break over — ready to focus?'
  toast(msg, 'success', { duration: 6000 })
  if (prefs.sound && !away) chime()
  if (prefs.notifications && 'Notification' in window && Notification.permission === 'granted' && !away) {
    try {
      new Notification('Orbit', { body: msg, silent: !prefs.sound })
    } catch {
      /* some browsers (iPad Safari outside a home-screen app) don't allow page notifications */
    }
  }
}

let started = false
/** Single global ticker (guarded so it can never be started twice). */
export function startFocusTicker() {
  if (started) return
  started = true
  const run = () => useFocus.getState().tick(Date.now())
  setInterval(run, 250)
  document.addEventListener('visibilitychange', run)
  run()
}
