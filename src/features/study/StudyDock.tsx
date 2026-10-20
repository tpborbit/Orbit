import { useLiveQuery } from 'dexie-react-hooks'
import { ChevronDown, ChevronUp, Play, SkipForward, X } from 'lucide-react'
import { db } from '../../db/db'
import { useFocus } from '../../stores/focus'
import { GlassButton, GlassSegmentedControl } from '../../components/glass'
import { YouTubePlayer } from './YouTubePlayer'
import { cx } from '../../lib/util'

const WIDTH = { s: 300, m: 420, l: 620 }

/**
 * Floating Study With Me player. Lives in the app shell so the video keeps
 * playing while you move between sections; collapsing hides it without unmounting.
 */
export function StudyDock({ bottomOffset }: { bottomOffset: number }) {
  const { videoId, videoOpen, videoCollapsed, videoSize, queue, openVideo, setVideoCollapsed, setVideoSize, nextVideo } = useFocus()
  const video = useLiveQuery(() => (videoId ? db.videos.get(videoId) : undefined), [videoId])
  if (!videoOpen || !videoId) return null
  const idx = queue.indexOf(videoId)
  const hasNext = idx >= 0 && idx < queue.length - 1
  return (
    <div
      className="glass glass-strong glass-lg anim-pop fixed left-3 z-50 overflow-hidden rounded-[22px]"
      style={{ bottom: bottomOffset, width: videoCollapsed ? 'min(280px, calc(100vw - 24px))' : `min(${WIDTH[videoSize]}px, calc(100vw - 24px))` }}
      aria-label="Study With Me player"
    >
      <div className="flex items-center gap-1 py-1.5 pr-1.5 pl-3">
        {videoCollapsed && <Play size={14} className="shrink-0 text-[var(--accent-text)]" />}
        <div className="min-w-0 flex-1 truncate text-[13px] font-semibold">{video?.title || 'Study With Me'}</div>
        {!videoCollapsed && (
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
        {hasNext && <GlassButton iconOnly size="sm" aria-label="Next video" icon={<SkipForward size={16} />} onClick={nextVideo} />}
        <GlassButton
          iconOnly
          size="sm"
          aria-label={videoCollapsed ? 'Expand player' : 'Collapse player'}
          icon={videoCollapsed ? <ChevronUp size={18} /> : <ChevronDown size={18} />}
          onClick={() => setVideoCollapsed(!videoCollapsed)}
        />
        <GlassButton iconOnly size="sm" aria-label="Close player" icon={<X size={18} />} onClick={() => openVideo(null)} />
      </div>
      {/* Kept mounted (height 0) while collapsed so audio keeps playing */}
      <div className={cx('px-2 pb-2', videoCollapsed && 'pointer-events-none h-0 overflow-hidden p-0 opacity-0')} style={videoCollapsed ? { width: WIDTH[videoSize] } : undefined} aria-hidden={videoCollapsed}>
        {video ? (
          <YouTubePlayer videoId={video.videoId} onEnded={hasNext ? nextVideo : undefined} />
        ) : video === undefined ? (
          <div className="aspect-video" />
        ) : (
          <div className="p-4 text-[13px] text-[var(--text-2)]">This video was removed from your library.</div>
        )}
      </div>
    </div>
  )
}
