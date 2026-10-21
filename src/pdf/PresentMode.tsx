/* Present a document full screen, one page at a time.
 * Finger: swipe or tap the left/right side to change page. Pencil (or a mouse drag): laser pointer.
 * Keyboard: ← → Space PageUp/PageDown Home End, Esc to leave. */
import { useCallback, useEffect, useRef, useState } from 'react'
import { ChevronLeft, ChevronRight, X } from 'lucide-react'
import type { OrbitDocument } from '../db/types'
import { useCanvasLiveData } from '../canvas/useCanvasLiveData'
import { paperStyle } from '../canvas/paper'
import type { CanvasData } from '../canvas/context'
import { renderPageImage } from './export'
import type { PresentOptions } from './ExportDialog'

const noop = () => {}
const LASER_MS = 700

export function PresentMode({ doc, opts, onClose }: { doc: OrbitDocument; opts: PresentOptions; onClose: () => void }) {
  const pages = opts.pageIds.map((id) => doc.pages.find((p) => p.id === id)).filter((p): p is NonNullable<typeof p> => !!p)
  const [i, setI] = useState(Math.min(Math.max(0, opts.start), pages.length - 1))
  const [urls, setUrls] = useState<Record<string, string>>({})
  const [chrome, setChrome] = useState(true)
  const live = useCanvasLiveData()
  const liveRef = useRef(live)
  liveRef.current = live
  const queue = useRef<Promise<void>>(Promise.resolve())
  const asked = useRef(new Set<string>())
  const made = useRef<string[]>([])
  const laser = useRef<HTMLCanvasElement>(null)
  const trail = useRef<Array<{ x: number; y: number; t: number; s: number }>>([])
  const hideTimer = useRef(0)

  const go = useCallback((d: number) => setI((x) => Math.min(pages.length - 1, Math.max(0, x + d))), [pages.length])

  // render pages as images (current first, then neighbours), one at a time
  const want = useCallback(
    (idx: number) => {
      const p = pages[idx]
      if (!p || asked.current.has(p.id)) return
      asked.current.add(p.id)
      queue.current = queue.current.then(async () => {
        const fit = Math.min(window.innerWidth / p.width, window.innerHeight / p.height)
        const scale = Math.min(3, Math.max(1, fit * (window.devicePixelRatio || 1)))
        const data: CanvasData = {
          ...liveRef.current,
          paper: paperStyle(doc.paper, false),
          interactive: false,
          actions: { toggleTask: noop, openTask: noop, openDocument: noop, openProject: noop, openGoal: noop, openNote: noop, openPlanner: noop, toggleHabit: noop, toggleFocus: noop, toggleChecklistItem: noop },
        }
        try {
          const c = await renderPageImage(doc, p, data, scale, { annotations: opts.annotations, background: opts.background })
          const blob = await new Promise<Blob | null>((r) => c.toBlob(r, 'image/png'))
          if (!blob) return
          const url = URL.createObjectURL(blob)
          made.current.push(url)
          setUrls((u) => ({ ...u, [p.id]: url }))
        } catch {
          asked.current.delete(p.id)
        }
      })
    },
    [pages, doc, opts.annotations, opts.background],
  )
  useEffect(() => {
    want(i)
    want(i + 1)
    want(i - 1)
  }, [i, want])
  useEffect(() => () => made.current.forEach((u) => URL.revokeObjectURL(u)), [])

  // full screen while presenting (where the browser allows it)
  useEffect(() => {
    const el = document.documentElement
    el.requestFullscreen?.().catch(() => {})
    return () => {
      if (document.fullscreenElement) void document.exitFullscreen?.().catch(() => {})
    }
  }, [])

  const poke = () => {
    setChrome(true)
    window.clearTimeout(hideTimer.current)
    hideTimer.current = window.setTimeout(() => setChrome(false), 2500)
  }
  useEffect(() => {
    poke()
    return () => window.clearTimeout(hideTimer.current)
  }, [])

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose()
      else if (['ArrowRight', 'ArrowDown', 'PageDown', ' '].includes(e.key)) go(1)
      else if (['ArrowLeft', 'ArrowUp', 'PageUp'].includes(e.key)) go(-1)
      else if (e.key === 'Home') setI(0)
      else if (e.key === 'End') setI(pages.length - 1)
      else return
      e.preventDefault()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [go, onClose, pages.length])

  // laser trail
  const raf = useRef(0)
  const drawLaser = () => {
    const c = laser.current
    if (!c) return
    const dpr = window.devicePixelRatio || 1
    if (c.width !== window.innerWidth * dpr) {
      c.width = window.innerWidth * dpr
      c.height = window.innerHeight * dpr
    }
    const ctx = c.getContext('2d')!
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0)
    ctx.clearRect(0, 0, window.innerWidth, window.innerHeight)
    const now = performance.now()
    trail.current = trail.current.filter((p) => now - p.t < LASER_MS)
    const pts = trail.current
    ctx.lineCap = 'round'
    ctx.lineJoin = 'round'
    for (let k = 1; k < pts.length; k++) {
      const a = pts[k - 1]
      const b = pts[k]
      if (b.s !== a.s) continue
      const life = 1 - (now - b.t) / LASER_MS
      ctx.strokeStyle = `rgba(255,59,48,${0.85 * life})`
      ctx.shadowColor = 'rgba(255,59,48,0.9)'
      ctx.shadowBlur = 12
      ctx.lineWidth = 5
      ctx.beginPath()
      ctx.moveTo(a.x, a.y)
      ctx.lineTo(b.x, b.y)
      ctx.stroke()
    }
    const last = pts[pts.length - 1]
    if (last && now - last.t < 120) {
      ctx.fillStyle = '#ff3b30'
      ctx.beginPath()
      ctx.arc(last.x, last.y, 6, 0, Math.PI * 2)
      ctx.fill()
    }
    raf.current = pts.length ? requestAnimationFrame(drawLaser) : 0
  }
  const addLaser = (x: number, y: number, s: number) => {
    trail.current.push({ x, y, t: performance.now(), s })
    if (!raf.current) raf.current = requestAnimationFrame(drawLaser)
  }
  useEffect(() => () => cancelAnimationFrame(raf.current), [])

  const gesture = useRef<{ id: number; x: number; y: number; type: string; laser: boolean; stroke: number; moved: boolean } | null>(null)
  const strokeN = useRef(0)
  const onDown = (e: React.PointerEvent) => {
    poke()
    const laserish = e.pointerType === 'pen'
    gesture.current = { id: e.pointerId, x: e.clientX, y: e.clientY, type: e.pointerType, laser: laserish, stroke: ++strokeN.current, moved: false }
    try {
      ;(e.currentTarget as Element).setPointerCapture?.(e.pointerId)
    } catch {
      /* synthetic or already released */
    }
    if (laserish) addLaser(e.clientX, e.clientY, strokeN.current)
  }
  const onMove = (e: React.PointerEvent) => {
    if (e.pointerType === 'mouse' && !gesture.current) poke()
    const g = gesture.current
    if (!g || g.id !== e.pointerId) return
    if (Math.hypot(e.clientX - g.x, e.clientY - g.y) > 8) g.moved = true
    // a mouse drag also points
    if (g.type === 'mouse' && g.moved) g.laser = true
    if (g.laser) addLaser(e.clientX, e.clientY, g.stroke)
  }
  const onUp = (e: React.PointerEvent) => {
    const g = gesture.current
    gesture.current = null
    if (!g || g.id !== e.pointerId || g.laser) return
    const dx = e.clientX - g.x
    if (g.moved && Math.abs(dx) > 50 && Math.abs(dx) > Math.abs(e.clientY - g.y)) return go(dx < 0 ? 1 : -1) // swipe
    if (!g.moved) {
      if (e.clientX < window.innerWidth * 0.3) go(-1)
      else if (e.clientX > window.innerWidth * 0.7) go(1)
    }
  }

  const p = pages[i]
  if (!p) return null
  const url = urls[p.id]
  return (
    <div className="fixed inset-0 z-[150] flex touch-none items-center justify-center bg-black select-none" data-testid="present" onPointerDown={onDown} onPointerMove={onMove} onPointerUp={onUp} onPointerCancel={() => (gesture.current = null)}>
      {url ? (
        <img src={url} alt={`Page ${i + 1}`} draggable={false} className="max-h-full max-w-full object-contain" style={{ aspectRatio: `${p.width} / ${p.height}` }} data-testid="present-page" />
      ) : (
        <div className="text-[14px] text-white/60">Preparing page {i + 1}…</div>
      )}
      <canvas ref={laser} className="pointer-events-none fixed inset-0 h-full w-full" />
      <div className={`pointer-events-none fixed inset-x-0 top-0 flex justify-end p-3 transition-opacity duration-300 ${chrome ? 'opacity-100' : 'opacity-0'}`}>
        <button
          className="pointer-events-auto flex h-11 w-11 items-center justify-center rounded-full bg-black/60 text-white shadow-lg backdrop-blur"
          onPointerDown={(e) => e.stopPropagation()}
          onClick={onClose}
          aria-label="Stop presenting"
          data-testid="present-close"
        >
          <X size={22} />
        </button>
      </div>
      <div className={`pointer-events-none fixed inset-x-0 bottom-4 flex justify-center transition-opacity duration-300 ${chrome ? 'opacity-100' : 'opacity-0'}`}>
        <div className="pointer-events-auto flex items-center gap-1 rounded-full bg-black/60 px-1.5 py-1 text-white shadow-lg backdrop-blur" onPointerDown={(e) => e.stopPropagation()}>
          <button className="flex h-10 w-10 items-center justify-center rounded-full disabled:opacity-30" disabled={i === 0} onClick={() => go(-1)} aria-label="Previous page">
            <ChevronLeft size={22} />
          </button>
          <span className="min-w-16 text-center text-[14px] font-semibold tabular-nums" data-testid="present-count">
            {i + 1} / {pages.length}
          </span>
          <button className="flex h-10 w-10 items-center justify-center rounded-full disabled:opacity-30" disabled={i === pages.length - 1} onClick={() => go(1)} aria-label="Next page">
            <ChevronRight size={22} />
          </button>
        </div>
      </div>
    </div>
  )
}
