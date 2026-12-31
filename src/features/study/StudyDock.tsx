import { useLiveQuery } from 'dexie-react-hooks'
import { useEffect, useRef, useState } from 'react'
import { ChevronDown, ChevronUp, GripVertical, Pause, Play, SkipBack, SkipForward, X } from 'lucide-react'
import { db } from '../../db/db'
import { useFocus } from '../../stores/focus'
import { GlassButton, GlassSegmentedControl, toast } from '../../components/glass'
import { YouTubePlayer, type PlayerControl } from './YouTubePlayer'
import { cx } from '../../lib/util'
import { useNativeEditorOpen } from '../nativeEditor/openState'
import { isIosApp } from '../../native'
import { useStage } from './stage'

const WIDTH = { s: 300, m: 420, l: 620 }

/**
 * Floating Study With Me player. Lives in the app shell so the video keeps
 * playing while you move between sections; collapsing hides it without unmounting.
 */
export function StudyDock({ bottomOffset }: { bottomOffset: number }) {
  // the iPad's native editor shows its own player meanwhile (one sound, never two)
  // the iPad app has a native player everywhere (NativeStudy.tsx)
  const nativeOpen = useNativeEditorOpen((s) => s.open)
  if (isIosApp || nativeOpen) return null
  return <StudyDockInner bottomOffset={bottomOffset} />
}

function StudyDockInner({ bottomOffset }: { bottomOffset: number }) {
  const { videoId, videoOpen, videoCollapsed, videoSize, videoPos, queue, openVideo, setVideoCollapsed, setVideoSize, setVideoPos, nextVideo, prevVideo } = useFocus()
  const video = useLiveQuery(() => (videoId ? db.videos.get(videoId) : undefined), [videoId])
  const boxRef = useRef<HTMLDivElement>(null)
  const drag = useRef<{ dx: number; dy: number; id: number } | null>(null)
  const control = useRef<PlayerControl | null>(null)
  const [playing, setPlaying] = useState(false)
  const playingRef = useRef(false)
  playingRef.current = playing

  // Study with me: the player sits on the study's screen while you're there
  const stage = useStage((s) => s.rect)
  useEffect(() => {
    useStage.setState({ playing })
  }, [playing])
  useEffect(() => {
    useStage.setState({
      control: videoOpen
        ? (c) => {
            if (c === 'play') control.current?.play()
            else control.current?.pause()
          }
        : null,
    })
    return () => useStage.setState({ control: null, playing: false })
  }, [videoOpen])

  // Keep the player on screen after rotation / resize.
  useEffect(() => {
    const fit = () => {
      const el = boxRef.current
      const p = useFocus.getState().videoPos
      if (!el || !p) return
      const x = Math.min(Math.max(8, p.x), window.innerWidth - el.offsetWidth - 8)
      const y = Math.min(Math.max(8, p.y), window.innerHeight - el.offsetHeight - 8)
      if (x !== p.x || y !== p.y) setVideoPos({ x, y })
    }
    fit()
    window.addEventListener('resize', fit)
    return () => window.removeEventListener('resize', fit)
  }, [videoCollapsed, videoSize, setVideoPos])

  if (!videoOpen || !videoId) return null

  /** Drag the player by its title bar with a thumb, finger, Pencil or mouse. */
  const onDown = (e: React.PointerEvent) => {
    if ((e.target as HTMLElement).closest('button, [role=radiogroup]')) return
    const r = boxRef.current!.getBoundingClientRect()
    drag.current = { dx: e.clientX - r.left, dy: e.clientY - r.top, id: e.pointerId }
    e.currentTarget.setPointerCapture(e.pointerId)
  }
  const onMove = (e: React.PointerEvent) => {
    const d = drag.current
    const el = boxRef.current
    if (!d || d.id !== e.pointerId || !el) return
    const x = Math.min(Math.max(8, e.clientX - d.dx), window.innerWidth - el.offsetWidth - 8)
    const y = Math.min(Math.max(8, e.clientY - d.dy), window.innerHeight - el.offsetHeight - 8)
    el.style.left = `${x}px`
    el.style.top = `${y}px`
    el.style.bottom = 'auto'
  }
  const onUp = (e: React.PointerEvent) => {
    const el = boxRef.current
    if (!drag.current || !el) return
    drag.current = null
    const r = el.getBoundingClientRect()
    setVideoPos({ x: r.left, y: r.top })
    try {
      e.currentTarget.releasePointerCapture(e.pointerId)
    } catch {
      /* ignore */
    }
  }
  const togglePlay = () => {
    const c = control.current
    if (!c) {
      setVideoCollapsed(false)
      toast('The video is still loading — try again in a moment.', 'info')
      return
    }
    if (playing) return c.pause()
    c.play()
    // iPad Safari only lets a video start from a tap on the video itself the first time.
    setTimeout(() => {
      if (!playingRef.current && useFocus.getState().videoCollapsed) {
        setVideoCollapsed(false)
        toast('Tap ▶ on the video once — after that, play/pause works from the small player too.', 'info', { duration: 6000 })
      }
    }, 1500)
  }
  const idx = queue.indexOf(videoId)
  // previous / next go round the playlist; a finished video only moves on until the last one
  const hasNext = idx >= 0 && queue.length > 1
  const hasPrev = hasNext
  const last = idx === queue.length - 1
  return (
    <div
      ref={boxRef}
      className={cx('glass glass-strong glass-lg fixed z-50 overflow-hidden', stage ? 'rounded-[14px]' : 'anim-pop rounded-[22px]')}
      // (on the screen its bar goes over the top edge)
      style={
        stage
          ? { left: stage.x, top: stage.y - 40, width: stage.w }
          : {
              ...(videoPos ? { left: videoPos.x, top: videoPos.y } : { left: 12, bottom: bottomOffset }),
              width: videoCollapsed ? 'min(280px, calc(100vw - 24px))' : `min(${WIDTH[videoSize]}px, calc(100vw - 24px))`,
            }
      }
      data-stage={stage ? '' : undefined}
      aria-label="Study With Me player"
    >
      <div
        className="flex cursor-grab touch-none items-center gap-1 py-1.5 pr-1.5 pl-2 select-none active:cursor-grabbing"
        onPointerDown={stage ? undefined : onDown}
        // (a mouse or pen would start dragging a link lying under the player, and the player would stay behind)
        onMouseDown={(e) => !(e.target as HTMLElement).closest('button') && e.preventDefault()}
        onPointerMove={onMove}
        onPointerUp={onUp}
        onPointerCancel={onUp}
        data-testid="dock-handle"
        title="Drag to move"
      >
        {!stage && <GripVertical size={16} className="shrink-0 text-[var(--text-3)]" aria-hidden />}
        {video && (
          <GlassButton
            iconOnly
            size="sm"
            aria-label={playing ? 'Pause video' : 'Play video'}
            icon={playing ? <Pause size={17} /> : <Play size={17} />}
            onClick={togglePlay}
            data-testid="dock-play"
          />
        )}
        <div className="min-w-0 flex-1 truncate text-[13px] font-semibold">{video?.title || 'Study With Me'}</div>
        {!videoCollapsed && !stage && (
          <GlassSegmentedControl
            size="sm"
            label="Player size"
            value={videoSize}
            onChange={setVideoSize}
            options={[
              { value: 's', label: 'S' },
              { value: 'm', label: 'M' },
              { value: 'l', label: 'L' },
            ]}
          />
        )}
        {hasPrev && <GlassButton iconOnly size="sm" aria-label="Previous video" icon={<SkipBack size={16} />} onClick={prevVideo} />}
        {hasNext && <GlassButton iconOnly size="sm" aria-label="Next video" icon={<SkipForward size={16} />} onClick={nextVideo} />}
        {!stage && (
          <GlassButton
            iconOnly
            size="sm"
            aria-label={videoCollapsed ? 'Expand player' : 'Collapse player'}
            icon={videoCollapsed ? <ChevronUp size={18} /> : <ChevronDown size={18} />}
            onClick={() => setVideoCollapsed(!videoCollapsed)}
          />
        )}
        <GlassButton iconOnly size="sm" aria-label="Close player" icon={<X size={18} />} onClick={() => openVideo(null)} />
      </div>
      {/* Kept mounted (height 0) while collapsed so audio keeps playing */}
      <div className={cx(stage ? 'px-0' : 'px-2 pb-2', videoCollapsed && !stage && 'pointer-events-none h-0 overflow-hidden p-0 opacity-0')} style={videoCollapsed && !stage ? { width: WIDTH[videoSize] } : undefined} aria-hidden={videoCollapsed && !stage}>
        {video ? (
          <YouTubePlayer videoId={video.videoId} onEnded={hasNext && !last ? nextVideo : undefined} controlRef={control} onPlayingChange={(p) => {
            setPlaying(p)
            // (played by hand: it may carry on where another player takes over, as in an Android notebook)
            if (p) useFocus.setState({ videoAuto: true })
          }} />
        ) : video === undefined ? (
          <div className="aspect-video" />
        ) : (
          <div className="p-4 text-[13px] text-[var(--text-2)]">This video was removed from your library.</div>
        )}
      </div>
    </div>
  )
}
