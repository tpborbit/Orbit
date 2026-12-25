import { create } from 'zustand'
import { createJSONStorage, persist } from 'zustand/middleware'
import { db } from '../db/db'
import { getSettings } from '../db/repo'
import type { FocusMode, FocusPrefs, FocusSession } from '../db/types'
import * as T from '../lib/timer'
import { newId, toDateKey } from '../lib/util'
import { breakNow, cupFor } from '../lib/focusRooms'
import { toast } from '../components/glass/toast'
import { petCheer } from '../features/pets/cheer'
import { waitingForWidgets } from './widgetsFirst'

export const modeMinutes = (mode: FocusMode, p: FocusPrefs) => (mode === 'focus' ? p.focusMin : mode === 'short_break' ? p.shortBreakMin : p.longBreakMin)

export const MODE_LABEL: Record<FocusMode, string> = {
  focus: 'Focus',
  short_break: 'Short break',
  long_break: 'Long break',
}

export type DrinkId = 'americano' | 'matcha' | 'cappuccino' | 'latte' | 'mocha' | 'blacktea' | 'thaitea' | 'cocoa' | 'bluepea' | 'strawberry' | 'lemontea'
export type CupSize = 'tall' | 'grande' | 'venti' | 'unlimited'
export const CUP_MINUTES: Record<CupSize, number> = { tall: 25, grande: 45, venti: 60, unlimited: 0 }
/** "Unlimited" cups run until you finish them (capped so a forgotten session can't run for days). */
export const UNLIMITED_MS = 4 * 60 * 60_000

export interface CafeOrder {
  drink: DrinkId
  size: CupSize
  name: string
  intent: string
  taskId?: string
  orderNo: number
  /** focus session this order belongs to */
  sessionId: string
}

interface FocusStore {
  /** Café mode: the current/last order */
  cafe: CafeOrder | null
  /** sessions whose "good job" screen was already shown */
  cafeAcked: string | null
  startCafe: (o: Omit<CafeOrder, 'sessionId' | 'orderNo'>) => void
  /**
   * The iPad's Start, One more and Start break (the same in every focus room): the wanted mode starts, a break
   * that is still running is ended first, a running session of that mode carries on.
   */
  begin: (o: { mode?: FocusMode | 'break'; noLimit?: boolean; note?: string; cafe?: { drink: DrinkId; name: string } }) => Promise<void>
  /** finish the current session now, counting it as completed */
  finishNow: () => void
  ackCafe: (sessionId: string) => void
  /** the Home Screen widget's buttons, each pressed at its own moment (maybe hours ago), oldest first */
  pressed: (list: Array<{ what: string; at: number; minutes: number }>) => Promise<void>
  timer: T.TimerState
  now: number
  /** Study With Me video (StudyVideo.id) docked alongside the session */
  videoId: string | null
  videoOpen: boolean
  /** the person asked for the video since Orbit was opened, so a player may start it by itself. Not stored: the
   * video that was left open last time waits, paused, until play is tapped */
  videoAuto: boolean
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
  setLink: (link: { taskId?: string; projectId?: string; subject?: string; note?: string }) => void
  applyPrefs: (p: FocusPrefs) => void
  openVideo: (id: string | null, queue?: string[]) => void
  nextVideo: () => void
  /** previous video in the playlist */
  prevVideo: () => void
  setVideoCollapsed: (c: boolean) => void
  setVideoSize: (s: 's' | 'm' | 'l') => void
  setVideoPos: (p: { x: number; y: number } | null) => void
}

let completing: string | null = null
let holding = 0

/** the store saves itself on every change, each tick of the clock too: what is already stored isn't written again
 * (the timer's text only changes when it starts, pauses or ends, but the disk was written four times a second) */
export function writtenOnce(to: Pick<Storage, 'getItem' | 'setItem' | 'removeItem'>) {
  return {
    getItem: (k: string) => to.getItem(k),
    // (compared with what is there now: another Orbit window may have written since)
    setItem: (k: string, v: string) => {
      if (to.getItem(k) !== v) to.setItem(k, v)
    },
    removeItem: (k: string) => to.removeItem(k),
  }
}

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
    note: t.note,
    cafe: (() => {
      const c = useFocus.getState().cafe
      return c && c.sessionId === t.sessionId ? { drink: c.drink, size: c.size } : undefined
    })(),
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
      videoAuto: false,
      videoCollapsed: false,
      videoSize: 'm',
      videoPos: null,
      queue: [],
      cafe: null,
      cafeAcked: null,

      startCafe: (o) => {
        const now = Date.now()
        const id = newId()
        const planned = CUP_MINUTES[o.size] ? CUP_MINUTES[o.size] * 60_000 : UNLIMITED_MS
        const prev = get().cafe
        set((s) => ({
          cafe: { ...o, sessionId: id, orderNo: ((prev?.orderNo ?? 400) % 999) + 1 },
          timer: T.start({ ...T.reset(s.timer, planned), mode: 'focus', taskId: o.taskId, projectId: undefined, subject: undefined, note: o.intent.trim() || undefined }, now, id),
          now,
        }))
      },
      begin: async (o) => {
        const prefs = (await getSettings()).focus
        const was = get().timer
        const mode = o.mode === 'break' ? (was.mode === 'focus' ? breakNow(was.focusCount, prefs.sessionsBeforeLong) : was.mode) : (o.mode ?? 'focus')
        const note = o.note ?? was.note
        if (was.mode !== mode) await get().setMode(mode)
        const now = Date.now()
        const t = get().timer
        if (t.status !== 'idle') {
          set({ timer: T.start(t, now, newId()), now })
          return
        }
        const id = newId()
        const focus = mode === 'focus'
        const planned = focus && o.noLimit ? UNLIMITED_MS : modeMinutes(mode, prefs) * 60_000
        const prev = get().cafe
        set({
          ...(focus && o.cafe
            ? { cafe: { ...o.cafe, size: cupFor(prefs.focusMin, o.noLimit), intent: note ?? '', taskId: t.taskId, sessionId: id, orderNo: ((prev?.orderNo ?? 400) % 999) + 1 } }
            : {}),
          timer: T.start({ ...T.reset(t, planned), note: focus ? note : undefined }, now, id),
          now,
        })
      },
      finishNow: () => {
        const now = Date.now()
        set((s) => {
          const t = s.timer.status === 'paused' ? T.resume(s.timer, now) : s.timer
          if (t.status !== 'running') return {}
          // ends the session on the next tick through the normal completion path
          return { timer: { ...t, plannedMs: Math.max(1000, T.elapsed(t, now)) } }
        })
        get().tick(Date.now())
      },
      ackCafe: (id) => set({ cafeAcked: id }),

      pressed: async (list) => {
        // (meanwhile the clock doesn't end a session by itself: a pause may still be coming)
        holding++
        try {
          for (const { what, at, minutes } of list) {
            // (a clock set back: never in the future)
            const then = Math.min(at, Date.now())
            await settleUntil(then)
            const t = get().timer
            if (what === 'start') {
              if (t.mode === 'focus' && t.status !== 'idle') continue
              // a break still going on ends here
              if (t.mode !== 'focus') await get().setMode('focus')
              const planned = Math.max(1, Math.min(600, minutes || 25)) * 60_000
              set((s) => ({ timer: T.start({ ...T.reset(s.timer, planned), note: undefined }, then, newId()), now: Date.now() }))
            } else if (what === 'pause') set({ timer: T.pause(t, then) })
            else if (what === 'resume') set({ timer: T.resume(t, then) })
            else if (what === 'finish' && t.status !== 'idle') {
              const going = t.status === 'paused' ? T.resume(t, then) : t
              set({ timer: { ...going, plannedMs: Math.max(1000, T.elapsed(going, then)) } })
              await settleUntil(then)
            }
          }
          await settleUntil(Date.now())
        } finally {
          holding--
        }
      },

      tick: (now) => {
        const t = get().timer
        // nothing counts down: `now` moves on once a minute (the pages' greeting and day), not four times a second
        const since = now - get().now
        if (t.status !== 'running' && since >= 0 && since < 60_000) return
        set({ now })
        // (one that ran out while you were away may have been paused on a widget)
        if (waitingForWidgets() && now - (T.endsAt(t) ?? now) > 5000) return
        if (!holding && T.isFinished(t, now) && t.sessionId && completing !== t.sessionId) {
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
        // back to the normal duration (a café cup may have had its own length)
        const prefs = (await getSettings()).focus
        set((s) => ({ timer: { ...T.reset(s.timer, modeMinutes(s.timer.mode, prefs) * 60_000), note: undefined } }))
      },

      setMode: async (mode) => {
        const t = get().timer
        if (t.status !== 'idle') await recordSession(t, 'interrupted', Date.now())
        const prefs = (await getSettings()).focus
        set((s) => ({ timer: { ...T.reset(s.timer, modeMinutes(mode, prefs) * 60_000), mode, note: undefined } }))
      },

      setLink: (link) => set((s) => ({ timer: { ...s.timer, ...link } })),

      applyPrefs: (p) => {
        const t = get().timer
        if (t.status === 'idle') set({ timer: { ...t, plannedMs: modeMinutes(t.mode, p) * 60_000 } })
      },

      openVideo: (id, queue) => set({ videoId: id, videoOpen: !!id, videoAuto: !!id, videoCollapsed: false, queue: queue ?? [] }),
      nextVideo: () => {
        const { queue, videoId } = get()
        const i = queue.indexOf(videoId ?? '')
        // wraps around: after the last comes the first
        if (i >= 0 && queue.length > 1) set({ videoId: queue[(i + 1) % queue.length], videoAuto: true })
      },
      prevVideo: () => {
        const { queue, videoId } = get()
        const i = queue.indexOf(videoId ?? '')
        // wraps around: before the first comes the last
        if (i >= 0 && queue.length > 1) set({ videoId: queue[(i - 1 + queue.length) % queue.length], videoAuto: true })
      },
      setVideoCollapsed: (c) => set({ videoCollapsed: c }),
      setVideoSize: (videoSize) => set({ videoSize }),
      setVideoPos: (videoPos) => set({ videoPos }),
    }),
    {
      name: 'orbit-focus',
      version: 1,
      storage: createJSONStorage(() => writtenOnce(localStorage)),
      partialize: (s) => ({
        cafe: s.cafe,
        cafeAcked: s.cafeAcked,
        timer: s.timer,
        videoId: s.videoId,
        videoOpen: s.videoOpen,
        videoCollapsed: s.videoCollapsed,
        videoSize: s.videoSize,
        videoPos: s.videoPos,
        queue: s.queue,
      }),
    },
  ),
)

/** sessions (and the breaks after them) that had ended by then, one after the other */
async function settleUntil(at: number) {
  for (let i = 0; i < 50; i++) {
    const t = useFocus.getState().timer
    if (!T.isFinished(t, at) || !t.sessionId) return
    if (completing === t.sessionId) {
      // the clock's own tick is storing it
      await new Promise((r) => setTimeout(r, 20))
      continue
    }
    completing = t.sessionId
    await complete(t)
  }
}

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
    note: undefined,
  }
  // after focus the break carries on by itself (from the moment focus ended, also if you were away);
  // after a break the next focus starts only with "Start the next session automatically"
  const breakNext = t.mode === 'focus' && prefs.autoStartBreak !== false
  const autostart = breakNext || (prefs.autoStartNext && !away)
  useFocus.setState({ timer: autostart ? T.start(next, breakNext ? end : Date.now(), newId()) : next })

  const msg =
    t.mode === 'focus'
      ? `Focus session complete${away ? ' (finished while you were away)' : ''}. ${breakNext ? `${MODE_LABEL[mode]} started.` : `Time for a ${MODE_LABEL[mode].toLowerCase()}.`}`
      : 'Break over — ready to focus?'
  toast(msg, 'success', { duration: 6000 })
  if (!away) petCheer(t.mode === 'focus' ? 'focus-done' : 'break-done')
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
/** Single global ticker (guarded so it can never be started twice): four times a second while the timer runs,
 * else once a minute (it used to wake the iPad four times a second all day, timer or not). */
export function startFocusTicker() {
  if (started) return
  started = true
  const run = () => useFocus.getState().tick(Date.now())
  let fast: ReturnType<typeof setInterval> | undefined
  const pace = () => {
    const running = useFocus.getState().timer.status === 'running'
    if (running && !fast) fast = setInterval(run, 250)
    if (!running && fast) {
      clearInterval(fast)
      fast = undefined
    }
  }
  useFocus.subscribe(pace)
  setInterval(run, 60_000)
  document.addEventListener('visibilitychange', run)
  run()
  pace()
}
