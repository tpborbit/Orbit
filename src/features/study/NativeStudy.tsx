/* In the iPad app the Study With Me player is native (OrbitStudy in Swift): one player over every screen,
 * the native editor too, so the video and its sound carry on as you move around. This sends it the player's
 * state (and the app's colour for its buttons) and carries out its buttons. */
import { useEffect } from 'react'
import { db } from '../../db/db'
import { useFocus } from '../../stores/focus'
import { OrbitNative, WEB_ORIGIN } from '../../native'

const isDark = () => document.documentElement.classList.contains('dark') || matchMedia('(prefers-color-scheme: dark)').matches
const accent = () => getComputedStyle(document.documentElement).getPropertyValue('--accent').trim() || '#ff5fa2'

export async function sendStudy() {
  const f = useFocus.getState()
  const v = f.videoId && f.videoOpen ? await db.videos.get(f.videoId) : undefined
  const idx = f.videoId ? f.queue.indexOf(f.videoId) : -1
  const study = v
    ? { id: v.id, yt: v.videoId, title: v.title, collapsed: f.videoCollapsed, size: f.videoSize, hasPrev: idx >= 0 && f.queue.length > 1, hasNext: idx >= 0 && f.queue.length > 1, last: idx === f.queue.length - 1, origin: WEB_ORIGIN, autoplay: f.videoAuto, accent: accent(), dark: isDark() }
    : null
  await OrbitNative.studySet({ json: JSON.stringify({ study }) }).catch(() => {})
}

export function NativeStudy() {
  useEffect(() => {
    const key = () => {
      const s = useFocus.getState()
      return `${s.videoId}|${s.videoOpen}|${s.videoAuto}|${s.videoCollapsed}|${s.videoSize}|${s.queue.join(',')}|${accent()}|${isDark()}`
    }
    let last = key()
    void sendStudy()
    const un = useFocus.subscribe((a, b) => {
      // (only the clock moved on: the colours needn't be looked up)
      if (a.videoId === b.videoId && a.videoOpen === b.videoOpen && a.videoAuto === b.videoAuto && a.videoCollapsed === b.videoCollapsed && a.videoSize === b.videoSize && a.queue === b.queue) return
      const k = key()
      if (k === last) return
      last = k
      void sendStudy()
    })
    // the app's colour changed (Settings → theme)
    const mo = new MutationObserver(() => {
      const k = key()
      if (k !== last) {
        last = k
        void sendStudy()
      }
    })
    mo.observe(document.documentElement, { attributes: true, attributeFilter: ['style', 'class', 'data-theme'] })
    const h = OrbitNative.addListener('studyCommand', (d) => {
      const c = JSON.parse(d.json) as { action: string; size?: 's' | 'm' | 'l' }
      const f = useFocus.getState()
      switch (c.action) {
        case 'video-next': f.nextVideo(); break
        case 'video-prev': f.prevVideo(); break
        case 'video-close': f.openVideo(null); break
        case 'video-collapse': f.setVideoCollapsed(!f.videoCollapsed); break
        case 'video-size': f.setVideoSize(c.size ?? 'm'); break
      }
    })
    return () => {
      un()
      mo.disconnect()
      void h.then((x) => x.remove())
    }
  }, [])
  return null
}
