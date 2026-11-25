import { useEffect, useRef, useState } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { Mic, Pause, Play, Square, Trash2, X } from 'lucide-react'
import { db } from '../../db/db'
import { GlassButton, GlassPopover, confirmDialog } from '../../components/glass'
import { cx } from '../../lib/util'
import { CustomIcon } from '../icons/customIcons'
import { deleteRecording, formatTime, usePlayback, useRecorder } from './recorder'

/** Ticks once a second while mounted (for the elapsed-time label). */
function useNow(active: boolean) {
  const [now, setNow] = useState(Date.now())
  useEffect(() => {
    if (!active) return
    const i = setInterval(() => setNow(Date.now()), 500)
    return () => clearInterval(i)
  }, [active])
  return now
}

/**
 * Toolbar button: tap to see recordings / start one; while recording it turns red
 * with the elapsed time — tap to stop.
 */
export function RecordButton({ recordKey, recordTitle }: { recordKey: string; recordTitle: string }) {
  const rec = useRecorder()
  const ref = useRef<HTMLButtonElement>(null)
  const [open, setOpen] = useState(false)
  const recordings = useLiveQuery(() => db.recordings.where('ownerKey').equals(recordKey).reverse().sortBy('createdAt'), [recordKey]) ?? []
  const here = rec.status === 'recording' && rec.ownerKey === recordKey
  const elsewhere = rec.status === 'recording' && rec.ownerKey !== recordKey
  const now = useNow(here)
  const playback = usePlayback()

  if (here)
    return (
      <button
        key="record"
        onClick={() => void rec.stop()}
        aria-label="Stop recording"
        data-testid="record-stop"
        className="flex h-11 shrink-0 items-center gap-1.5 rounded-[12px] bg-[#ff3b30] px-3 text-[13px] font-semibold text-white tabular-nums"
      >
        <span className="h-2.5 w-2.5 animate-pulse rounded-full bg-white" />
        {formatTime(now - rec.startedAt)}
        <Square size={13} fill="currentColor" />
      </button>
    )

  return (
    <>
      <GlassButton
        key="record"
        ref={ref}
        iconOnly
        size="md"
        aria-label="Audio recordings"
        title="Record audio"
        icon={<CustomIcon k="tool:record" size={20} fallback={<Mic size={20} />} />}
        active={open || !!(playback.rec && playback.rec.ownerKey === recordKey)}
        onClick={() => setOpen((o) => !o)}
        data-testid="record-button"
      />
      {recordings.length > 0 && (
        <span className="pointer-events-none -ml-3 -translate-y-3 rounded-full bg-[#ff3b30] px-1.5 text-[10px] leading-4 font-bold text-white tabular-nums" aria-label={`${recordings.length} recordings`} data-testid="record-count">
          {recordings.length}
        </span>
      )}
      <GlassPopover anchor={ref.current} open={open} onClose={() => setOpen(false)} className="w-72">
        <div className="p-1">
          <GlassButton
            variant="primary"
            className="w-full"
            icon={<span className="h-3 w-3 rounded-full bg-[#ff3b30] ring-2 ring-white" />}
            disabled={elsewhere || rec.status === 'starting'}
            onClick={() => {
              setOpen(false)
              playback.close()
              void rec.start(recordKey, recordTitle)
            }}
            data-testid="record-start"
          >
            {rec.status === 'starting' ? 'Starting…' : 'Start recording'}
          </GlassButton>
          {elsewhere && <p className="mt-1 px-1 text-[12px] text-[var(--text-2)]">Already recording in “{rec.ownerTitle}”.</p>}
          <p className="mt-2 px-1 text-[12px] leading-snug text-[var(--text-2)]">Record a lecture while you write. When you play it back, your notes appear in step with the audio — tap any ink to jump to that moment.</p>
        </div>
        {recordings.length > 0 && (
          <>
            <div className="mt-1 px-3 pt-2 pb-1 text-[11px] font-semibold tracking-wide text-[var(--text-3)] uppercase">Recordings</div>
            {recordings.map((r) => (
              <div key={r.id} className="flex items-center gap-1 rounded-[10px] pr-1" data-testid="recording-row">
                <button
                  className="glass-control flex min-h-11 min-w-0 flex-1 items-center gap-2 rounded-[10px] px-2 text-left"
                  onClick={() => {
                    setOpen(false)
                    void usePlayback.getState().open(r)
                  }}
                >
                  <Play size={15} className="shrink-0 text-[var(--accent-text)]" />
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-[13px] font-medium">{r.title}</span>
                    <span className="block text-[12px] text-[var(--text-2)] tabular-nums">{formatTime(r.durationMs)}</span>
                  </span>
                </button>
                <GlassButton
                  iconOnly
                  size="sm"
                  aria-label="Delete recording"
                  icon={<Trash2 size={15} className="text-[var(--danger)]" />}
                  onClick={async () => {
                    if (await confirmDialog({ title: 'Move this recording to the Recycle Bin?', body: 'Your notes stay. You can restore it from the Recycle Bin for 30 days.', confirmLabel: 'Delete', danger: true })) await deleteRecording(r)
                  }}
                />
              </div>
            ))}
          </>
        )}
      </GlassPopover>
    </>
  )
}

/** Playback bar shown in the editor that owns the recording. */
export function PlaybackBar({ recordKey }: { recordKey: string }) {
  const p = usePlayback()
  if (!p.rec || p.rec.ownerKey !== recordKey) return null
  const dur = p.rec.durationMs
  return (
    <div className="glass glass-strong glass-lg anim-pop flex w-[min(560px,calc(100vw-24px))] items-center gap-2 rounded-[20px] p-2" data-testid="playback-bar">
      <GlassButton iconOnly variant="primary" aria-label={p.playing ? 'Pause recording' : 'Play recording'} icon={p.playing ? <Pause size={18} /> : <Play size={18} />} onClick={p.toggle} data-testid="playback-toggle" />
      <span className="w-12 text-right text-[12px] tabular-nums" data-testid="playback-time">
        {formatTime(p.at)}
      </span>
      <input type="range" min={0} max={dur} step={250} value={Math.min(p.at, dur)} onChange={(e) => p.seek(Number(e.target.value))} aria-label="Recording position" className="min-w-0 flex-1 accent-[var(--accent)]" />
      <span className="w-12 text-[12px] tabular-nums text-[var(--text-2)]">{formatTime(dur)}</span>
      <button
        className="glass-control h-9 rounded-[10px] px-2 text-[12px] font-semibold tabular-nums"
        onClick={() => p.setRate(p.rate === 1 ? 1.5 : p.rate === 1.5 ? 2 : p.rate === 2 ? 0.75 : 1)}
        aria-label="Playback speed"
      >
        {p.rate}×
      </button>
      <GlassButton iconOnly size="sm" aria-label="Close playback" icon={<X size={17} />} onClick={p.close} />
    </div>
  )
}

/** Small floating indicator when recording continues while you're on another screen. */
export function RecordingPill({ hiddenFor }: { hiddenFor?: string | null }) {
  const rec = useRecorder()
  const now = useNow(rec.status === 'recording')
  if (rec.status !== 'recording' || rec.ownerKey === hiddenFor) return null
  return (
    <button
      onClick={() => void rec.stop()}
      className={cx('fixed top-3 left-1/2 z-[60] flex -translate-x-1/2 items-center gap-2 rounded-full bg-[#ff3b30] px-4 py-2 text-[13px] font-semibold text-white shadow-lg tabular-nums')}
      aria-label="Stop recording"
    >
      <span className="h-2.5 w-2.5 animate-pulse rounded-full bg-white" />
      Recording “{rec.ownerTitle}” · {formatTime(now - rec.startedAt)} · Stop
    </button>
  )
}
