import { useEffect, useRef, useState } from 'react'
import { CircleAlert, ExternalLink } from 'lucide-react'
import { YT_ERRORS, watchUrl } from '../../lib/youtube'
import { WEB_ORIGIN, isNativeApp } from '../../native'

interface YTPlayer {
  destroy: () => void
  loadVideoById?: (id: string) => void
  playVideo?: () => void
  pauseVideo?: () => void
  getPlayerState?: () => number
  getCurrentTime?: () => number
}

const TIMES = 'orbit-video-times'
/** a Map that is also kept on the device, so a video is still where it was after Orbit was closed */
class KeptTimes extends Map<string, number> {
  constructor() {
    super()
    try {
      for (const [k, v] of Object.entries(JSON.parse(localStorage.getItem(TIMES) ?? '{}') as Record<string, number>)) super.set(k, v)
    } catch {
      /* nothing kept */
    }
  }
  set(k: string, v: number) {
    super.set(k, v)
    this.keep()
    return this
  }
  delete(k: string) {
    const had = super.delete(k)
    this.keep()
    return had
  }
  private keep() {
    try {
      localStorage.setItem(TIMES, JSON.stringify(Object.fromEntries(this)))
    } catch {
      /* storage full: it is still known while Orbit is open */
    }
  }
}

/** where each video was left (seconds), so it goes on there: on another page, over an open notebook, or next time */
export const videoTimes = new KeptTimes()

/** Remote control for a mounted player (used by the minimised dock). */
export interface PlayerControl {
  play: () => void
  pause: () => void
}
interface YTNamespace {
  Player: new (
    el: HTMLElement,
    opts: {
      videoId: string
      host?: string
      playerVars: Record<string, string | number>
      events: { onError?: (e: { data: number }) => void; onStateChange?: (e: { data: number }) => void; onReady?: () => void }
    },
  ) => YTPlayer
}

let apiPromise: Promise<YTNamespace> | null = null

/** Load the official YouTube IFrame Player API once. */
function loadApi(): Promise<YTNamespace> {
  const w = window as unknown as { YT?: YTNamespace & { loaded?: number }; onYouTubeIframeAPIReady?: () => void }
  if (w.YT?.Player) return Promise.resolve(w.YT)
  if (apiPromise) return apiPromise
  apiPromise = new Promise((resolve, reject) => {
    const prev = w.onYouTubeIframeAPIReady
    w.onYouTubeIframeAPIReady = () => {
      prev?.()
      resolve(w.YT!)
    }
    const s = document.createElement('script')
    s.src = 'https://www.youtube.com/iframe_api'
    s.async = true
    s.onerror = () => {
      apiPromise = null
      reject(new Error('network'))
    }
    document.head.appendChild(s)
    setTimeout(() => !w.YT?.Player && reject(new Error('timeout')), 12000)
  })
  return apiPromise
}

/**
 * Official YouTube embed. Never autoplays with sound. Errors (embedding disabled,
 * private, removed, region/age restricted, network) show a message and the
 * direct "Open on YouTube" link, which is always visible.
 */
export function YouTubePlayer({
  videoId,
  onEnded,
  className,
  controlRef,
  onPlayingChange,
}: {
  videoId: string
  onEnded?: () => void
  className?: string
  controlRef?: React.MutableRefObject<PlayerControl | null>
  /** playing = currently playing; YouTube states: 1 playing, 2 paused, 3 buffering, 0 ended */
  onPlayingChange?: (playing: boolean) => void
}) {
  const host = useRef<HTMLDivElement>(null)
  const [error, setError] = useState<string | null>(null)
  const endRef = useRef(onEnded)
  endRef.current = onEnded
  const playRef = useRef(onPlayingChange)
  playRef.current = onPlayingChange

  useEffect(() => {
    setError(null)
    let player: YTPlayer | null = null
    let alive = true
    const mount = document.createElement('div')
    mount.style.cssText = 'width:100%;height:100%'
    host.current?.appendChild(mount)
    if (!navigator.onLine) setError('You appear to be offline. Videos need an internet connection.')
    const onState = (state: number) => {
      if (state === 0) endRef.current?.()
      if (state === 1 || state === 3) playRef.current?.(true)
      if (state === 0 || state === 2) playRef.current?.(false)
    }
    const onError = (code: number | string) =>
      alive && setError(code === 'network' ? 'Could not reach YouTube. Check your connection, or open the video on YouTube.' : (YT_ERRORS[code as number] ?? `YouTube could not play this video (code ${code}).`))
    let detach = () => {}
    let clock: ReturnType<typeof setInterval> | undefined
    if (isNativeApp) {
      // the apps' own address (capacitor://localhost) is refused by YouTube (error 153): play it
      // through Orbit's website page instead (public/yt-embed.html), controlled by postMessage
      const frame = document.createElement('iframe')
      frame.src = `${WEB_ORIGIN}/yt-embed.html?v=${encodeURIComponent(videoId)}${(videoTimes.get(videoId) ?? 0) > 5 ? `&t=${videoTimes.get(videoId)}` : ''}`
      frame.allow = 'autoplay; encrypted-media; picture-in-picture; fullscreen'
      frame.allowFullscreen = true
      frame.referrerPolicy = 'strict-origin-when-cross-origin'
      frame.title = 'YouTube video'
      frame.style.cssText = 'width:100%;height:100%;border:0'
      mount.appendChild(frame)
      const cmd = (c: 'play' | 'pause') => frame.contentWindow?.postMessage({ source: 'orbit-yt', cmd: c }, WEB_ORIGIN)
      const onMsg = (e: MessageEvent) => {
        if (e.origin !== WEB_ORIGIN || e.source !== frame.contentWindow) return
        const m = e.data as { source?: string; type?: string; data?: number | string }
        if (m?.source !== 'orbit-yt' || !alive) return
        if (m.type === 'ready' && controlRef) controlRef.current = { play: () => cmd('play'), pause: () => cmd('pause') }
        if (m.type === 'time') videoTimes.set(videoId, Number(m.data) || 0)
        if (m.type === 'state' && m.data === 0) videoTimes.delete(videoId)
        if (m.type === 'state') onState(m.data as number)
        if (m.type === 'error') onError(m.data ?? 'network')
      }
      window.addEventListener('message', onMsg)
      detach = () => window.removeEventListener('message', onMsg)
    } else
      loadApi()
        .then((YT) => {
          if (!alive) return
          // (the apps' page tells the time itself; here it is asked)
          clock = setInterval(() => {
            if (player?.getPlayerState?.() === 1) videoTimes.set(videoId, Math.floor(player.getCurrentTime?.() ?? 0))
          }, 2000)
          const from = videoTimes.get(videoId) ?? 0
          player = new YT.Player(mount, {
            videoId,
            host: 'https://www.youtube-nocookie.com',
            playerVars: { autoplay: 0, playsinline: 1, rel: 0, modestbranding: 1, start: from > 5 ? from : 0, origin: location.origin },
            events: {
              onError: (e) => onError(e.data),
              onStateChange: (e) => {
                if (e.data === 0) videoTimes.delete(videoId)
                onState(e.data)
              },
              onReady: () => {
                if (alive && controlRef) controlRef.current = { play: () => player?.playVideo?.(), pause: () => player?.pauseVideo?.() }
              },
            },
          })
        })
        .catch(() => onError('network'))
    return () => {
      alive = false
      detach()
      clearInterval(clock)
      if (controlRef) controlRef.current = null
      playRef.current?.(false)
      try {
        player?.destroy()
      } catch {
        /* ignore */
      }
      mount.remove()
    }
  }, [videoId])

  return (
    <div className={className}>
      <div className="relative aspect-video w-full overflow-hidden rounded-[14px] bg-black">
        <div ref={host} className="absolute inset-0" />
        {error && (
          <div className="absolute inset-0 flex flex-col items-center justify-center gap-3 bg-black/85 p-4 text-center text-white" role="alert">
            <CircleAlert size={26} />
            <div className="max-w-sm text-[14px]">{error}</div>
            <a href={watchUrl(videoId)} target="_blank" rel="noopener noreferrer" className="rounded-full bg-white px-4 py-2 text-[13px] font-semibold text-black">
              Open on YouTube
            </a>
          </div>
        )}
      </div>
      <a
        href={watchUrl(videoId)}
        target="_blank"
        rel="noopener noreferrer"
        className="mt-1.5 inline-flex items-center gap-1 text-[12px] font-medium text-[var(--accent-text)] hover:underline"
      >
        <ExternalLink size={13} /> Open on YouTube
      </a>
    </div>
  )
}
