import { create } from 'zustand'
import { db } from '../../db/db'
import type { Recording } from '../../db/types'
import { toast } from '../../components/glass'
import { newId, nowIso } from '../../lib/util'

/* Audio recording while writing (Notability-style), and synced playback.
   Ink created during a recording is matched by its createdAt time, so playback can
   show what you wrote at each moment and tapping ink can jump to that moment. */

interface RecorderState {
  status: 'idle' | 'starting' | 'recording'
  ownerKey: string | null
  ownerTitle: string
  startedAt: number
  start: (ownerKey: string, ownerTitle: string) => Promise<void>
  stop: () => Promise<Recording | null>
}

let media: MediaRecorder | null = null
let stream: MediaStream | null = null
let chunks: Blob[] = []
/** Stop tapped while the microphone was still starting: it must not begin afterwards */
let cancelled = false
/** a stop under way (closing the notebook right after tapping Stop shares it) */
let stopping: Promise<Recording | null> | null = null
/** the recorder normally answers at once; if it never does, what was recorded so far (a piece every second) is saved */
const STOP_WAIT = 4000

function pickMime() {
  const types = ['audio/mp4', 'audio/webm;codecs=opus', 'audio/webm', 'audio/ogg']
  for (const t of types) if (typeof MediaRecorder !== 'undefined' && MediaRecorder.isTypeSupported?.(t)) return t
  return ''
}

export const useRecorder = create<RecorderState>((set, get) => ({
  status: 'idle',
  ownerKey: null,
  ownerTitle: '',
  startedAt: 0,

  start: async (ownerKey, ownerTitle) => {
    if (get().status !== 'idle') return
    if (typeof MediaRecorder === 'undefined' || !navigator.mediaDevices?.getUserMedia) {
      toast('Recording isn’t supported in this browser.', 'error')
      return
    }
    cancelled = false
    set({ status: 'starting' })
    try {
      stream = await navigator.mediaDevices.getUserMedia({
        audio: { echoCancellation: true, noiseSuppression: true },
      })
    } catch {
      set({ status: 'idle' })
      toast('Microphone access was not allowed. You can enable it for this site in Settings → Safari → Microphone.', 'error', { duration: 8000 })
      return
    }
    if (cancelled) {
      stream.getTracks().forEach((t) => t.stop())
      stream = null
      set({ status: 'idle' })
      return
    }
    const mime = pickMime()
    media = new MediaRecorder(stream, mime ? { mimeType: mime } : undefined)
    chunks = []
    media.ondataavailable = (e) => e.data.size && chunks.push(e.data)
    media.start(1000) // a chunk every second, so little is lost if the page is closed
    set({ status: 'recording', ownerKey, ownerTitle, startedAt: Date.now() })
  },

  stop: () => {
    if (get().status === 'starting') {
      cancelled = true
      return Promise.resolve(null)
    }
    stopping ??= finish().finally(() => (stopping = null))
    return stopping
  },
}))

async function finish(): Promise<Recording | null> {
  const get = useRecorder.getState
  const set = useRecorder.setState
  const { status, ownerKey, ownerTitle, startedAt } = get()
  if (status !== 'recording' || !media || !ownerKey) return null
  const rec = media
  // already ended by the system (a phone call, the microphone unplugged): nothing more will come
  if (rec.state !== 'inactive') {
    await new Promise<void>((res) => {
      const t = setTimeout(res, STOP_WAIT)
      rec.onstop = () => {
        clearTimeout(t)
        res()
      }
      try {
        rec.stop()
      } catch {
        clearTimeout(t)
        res()
      }
    })
  }
  stream?.getTracks().forEach((t) => t.stop())
  stream = null
  media = null
  set({ status: 'idle', ownerKey: null })
  const type = rec.mimeType || chunks[0]?.type || 'audio/webm'
  const blob = new Blob(chunks, { type })
  chunks = []
  const durationMs = Date.now() - startedAt
  if (!blob.size || durationMs < 800) {
    toast('Recording was too short to save.', 'info')
    return null
  }
  const now = nowIso()
  const fileId = newId()
  const r: Recording = {
    id: newId(),
    ownerKey,
    fileId,
    title: `${ownerTitle || 'Recording'} · ${new Date(startedAt).toLocaleString(undefined, { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' })}`,
    startedAt,
    durationMs,
    createdAt: now,
    updatedAt: now,
  }
  await db.transaction('rw', db.files, db.recordings, async () => {
    await db.files.add({
      id: fileId,
      name: 'recording',
      type,
      size: blob.size,
      blob,
      createdAt: now,
    })
    await db.recordings.add(r)
  })
  toast(`Recording saved (${formatTime(durationMs)})`, 'success')
  return r
}

/** to the Recycle Bin (restore it from there within 30 days) */
export async function deleteRecording(r: Recording) {
  if (usePlayback.getState().rec?.id === r.id) usePlayback.getState().close()
  const { trashRecording } = await import('../../db/trash')
  await trashRecording(r)
}

export const formatTime = (ms: number) => {
  const s = Math.max(0, Math.floor(ms / 1000))
  const h = Math.floor(s / 3600)
  const m = Math.floor((s % 3600) / 60)
  const ss = String(s % 60).padStart(2, '0')
  return h ? `${h}:${String(m).padStart(2, '0')}:${ss}` : `${m}:${ss}`
}

/** Which editor is on screen (its recording key), so the floating pill can hide there. */
export const useActiveRecordKey = create<{ key: string | null }>(() => ({
  key: null,
}))

/* -------------------------------- Playback -------------------------------- */

interface PlaybackState {
  rec: Recording | null
  playing: boolean
  /** current position in ms */
  at: number
  rate: number
  open: (r: Recording, startAt?: number) => Promise<void>
  toggle: () => void
  seek: (ms: number) => void
  setRate: (r: number) => void
  close: () => void
}

let audio: HTMLAudioElement | null = null
let url: string | null = null
let raf = 0

export const usePlayback = create<PlaybackState>((set, get) => ({
  rec: null,
  playing: false,
  at: 0,
  rate: 1,

  open: async (r, startAt = 0) => {
    get().close()
    const f = await db.files.get(r.fileId)
    if (!f) {
      toast('This recording’s audio is missing.', 'error')
      return
    }
    url = URL.createObjectURL(f.blob)
    audio = new Audio(url)
    audio.preload = 'auto'
    audio.playbackRate = get().rate
    const tick = () => {
      if (audio) set({ at: audio.currentTime * 1000 })
      raf = requestAnimationFrame(tick)
    }
    audio.onplay = () => {
      set({ playing: true })
      cancelAnimationFrame(raf)
      raf = requestAnimationFrame(tick)
    }
    audio.onpause = () => {
      set({ playing: false })
      cancelAnimationFrame(raf)
      if (audio) set({ at: audio.currentTime * 1000 })
    }
    audio.onended = () => set({ playing: false, at: r.durationMs })
    audio.currentTime = startAt / 1000
    set({ rec: r, at: startAt, playing: false })
  },
  toggle: () => {
    if (!audio) return
    if (audio.paused) void audio.play().catch(() => toast('Couldn’t play this recording.', 'error'))
    else audio.pause()
  },
  seek: (ms) => {
    const r = get().rec
    if (!audio || !r) return
    const t = Math.max(0, Math.min(r.durationMs, ms))
    audio.currentTime = t / 1000
    set({ at: t })
  },
  setRate: (rate) => {
    if (audio) audio.playbackRate = rate
    set({ rate })
  },
  close: () => {
    cancelAnimationFrame(raf)
    audio?.pause()
    audio = null
    if (url) URL.revokeObjectURL(url)
    url = null
    set({ rec: null, playing: false, at: 0 })
  },
}))
