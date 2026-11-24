/* Handwriting inside typed notes (like iPad Notes):
 *  - write anywhere: Pencil ink on top of the typed text, scrolling with it
 *  - drawing boxes: a sketch block between paragraphs
 * Both use the same pens as notebooks (smoothing, pressure, highlighter straightening). */
import { useEffect, useRef, useState } from 'react'
import { create } from 'zustand'
import type { InkTool, StrokeData } from '../../db/types'
import { steadyLiftOff, strokeOutline, outlineToSvgPath, strokePath, INK_PRESETS } from '../../canvas/ink'
import { smoothInk, straightenStroke } from '../../canvas/geometry'
import { loadToolOptions } from '../../canvas/store'
import { GRAIN_TILE_UNITS, grainTileUrl, pencilDarkness } from '../../canvas/pencil'

export type NoteInkTool = 'pen' | 'pencil' | 'highlighter' | 'eraser' | 'lasso'

interface NoteInkState {
  /** markup mode: the Pencil (or mouse) writes instead of placing the text cursor */
  on: boolean
  tool: NoteInkTool
  color: Record<'ink' | 'highlighter', string>
  size: Record<Exclude<NoteInkTool, 'eraser' | 'lasso'>, number>
  /** a Pencil has been used: fingers scroll / tap, only the Pencil writes */
  penSeen: boolean
  set: (p: Partial<Omit<NoteInkState, 'set'>>) => void
}

export const useNoteInk = create<NoteInkState>((set) => ({
  on: false,
  tool: 'pen',
  color: { ink: '#1d1d1f', highlighter: '#ffcc00' },
  size: { pen: 2.4, pencil: 2, highlighter: 16 },
  penSeen: false,
  set: (p) => set(p),
}))

/** the user's own palettes from the notebook toolbar */
export function notePalettes(): { ink: string[]; highlighter: string[] } {
  try {
    return loadToolOptions().palettes
  } catch {
    return { ink: ['#1d1d1f', '#ff3b30', '#0a84ff', '#34c759'], highlighter: ['#ffcc00', '#34c759', '#5ac8fa', '#ff6482'] }
  }
}

const inkTool = (t: Exclude<NoteInkTool, 'eraser' | 'lasso'>): InkTool => (t === 'pen' ? 'ballpoint' : t)
const inkStep = (size: number) => Math.min(2.5, Math.max(0.6, size * 0.3))

/** distance from a point to a stroke's centre line */
function hits(s: StrokeData, x: number, y: number, r: number): boolean {
  const p = s.points
  const rr = r + s.size / 2
  for (let i = 0; i < p.length; i += 3) {
    if (Math.hypot(p[i] - x, p[i + 1] - y) <= rr) return true
    if (i + 3 < p.length) {
      const ax = p[i], ay = p[i + 1], bx = p[i + 3], by = p[i + 4]
      const dx = bx - ax, dy = by - ay
      const l2 = dx * dx + dy * dy
      if (l2) {
        const t = Math.max(0, Math.min(1, ((x - ax) * dx + (y - ay) * dy) / l2))
        if (Math.hypot(ax + t * dx - x, ay + t * dy - y) <= rr) return true
      }
    }
  }
  return false
}

/** point-in-polygon (even–odd) for the lasso; poly = flat x,y */
function inside(poly: number[], x: number, y: number) {
  let hit = false
  for (let i = 0, j = poly.length - 2; i < poly.length; j = i, i += 2) {
    const xi = poly[i], yi = poly[i + 1], xj = poly[j], yj = poly[j + 1]
    if (yi > y !== yj > y && x < ((xj - xi) * (y - yi)) / (yj - yi || 1e-9) + xi) hit = !hit
  }
  return hit
}
/** strokes the lasso goes round (at least half of their points inside it) */
function lassoed(strokes: StrokeData[], poly: number[]): number[] {
  if (poly.length < 6) return []
  const out: number[] = []
  strokes.forEach((s, i) => {
    let n = 0
    let k = 0
    for (let j = 0; j < s.points.length; j += 3, n++) if (inside(poly, s.points[j], s.points[j + 1])) k++
    if (n && k * 2 >= n) out.push(i)
  })
  return out
}
function boundsOf(strokes: StrokeData[]) {
  let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity
  for (const s of strokes)
    for (let j = 0; j < s.points.length; j += 3) {
      const r = s.size / 2 + 2
      x0 = Math.min(x0, s.points[j] - r)
      y0 = Math.min(y0, s.points[j + 1] - r)
      x1 = Math.max(x1, s.points[j] + r)
      y1 = Math.max(y1, s.points[j + 1] + r)
    }
  return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 }
}

const gid = (c: string) => 'pencil-grain-' + c.replace(/[^a-z0-9]/gi, '')

/** pencil strokes get the same graphite grain as in notebooks */
function fillOf(s: StrokeData) {
  return s.tool === 'pencil' ? `url(#${gid(s.color)})` : s.color
}
function opacityOf(s: StrokeData) {
  return s.tool === 'pencil' ? (s.opacity ?? 1) * pencilDarkness(0.6, s.pressure) : s.opacity
}

export function StrokesSvg({ strokes, live }: { strokes: StrokeData[]; live?: { d: string; s: StrokeData } | null }) {
  const pencilColors = [...new Set([...strokes, ...(live ? [live.s] : [])].filter((s) => s.tool === 'pencil').map((s) => s.color))]
  return (
    <svg className="pointer-events-none absolute inset-0 h-full w-full overflow-visible" aria-hidden>
      {pencilColors.length > 0 && (
        <defs>
          {pencilColors.map((c) => (
            <pattern key={c} id={gid(c)} patternUnits="userSpaceOnUse" width={GRAIN_TILE_UNITS} height={GRAIN_TILE_UNITS}>
              <image href={grainTileUrl(c)} width={GRAIN_TILE_UNITS} height={GRAIN_TILE_UNITS} />
            </pattern>
          ))}
        </defs>
      )}
      {strokes.map((s, i) => (
        <path key={i} d={strokePath(s)} fill={fillOf(s)} opacity={opacityOf(s)} />
      ))}
      {live && <path d={live.d} fill={fillOf(live.s)} opacity={opacityOf(live.s)} />}
    </svg>
  )
}

/**
 * A surface you can write on. `strokes` are in px from the surface's top-left.
 * Only listens while markup is on; with a Pencil in use, fingers keep scrolling.
 */
export function InkSurface({
  strokes,
  onChange,
  className,
  style,
  testid,
  onUndo,
  onRedo,
}: {
  strokes: StrokeData[]
  onChange: (next: StrokeData[]) => void
  className?: string
  style?: React.CSSProperties
  testid?: string
  /** two-finger tap / three-finger tap while marking up (like notebooks) */
  onUndo?: () => void
  onRedo?: () => void
}) {
  const ink = useNoteInk()
  const ref = useRef<HTMLDivElement>(null)
  /** lasso: the strokes picked (indexes into `strokes`) and the loop being drawn */
  const [sel, setSel] = useState<number[]>([])
  const [loop, setLoop] = useState<number[] | null>(null)
  const loopRef = useRef<number[] | null>(null)
  const taps = useRef<{ n: number; t: number; moved: boolean; x: number; y: number } | null>(null)
  // a picked set no longer matches once the strokes or the tool change
  useEffect(() => setSel([]), [strokes, ink.tool, ink.on])
  const g = useRef<{ id: number; pts: number[]; s: StrokeData; erased: boolean; list: StrokeData[] } | null>(null)
  const [live, setLive] = useState<{ d: string; s: StrokeData } | null>(null)
  const [, bump] = useState(0)
  const raf = useRef(0)
  const latest = useRef(strokes)
  latest.current = strokes
  useEffect(() => () => cancelAnimationFrame(raf.current), [])

  const local = (e: React.PointerEvent) => {
    const r = ref.current!.getBoundingClientRect()
    return [e.clientX - r.left, e.clientY - r.top]
  }
  const accept = (e: React.PointerEvent) => {
    if (!ink.on) return false
    if (e.pointerType === 'pen' && !ink.penSeen) ink.set({ penSeen: true })
    if (e.pointerType === 'touch' && (ink.penSeen || e.width > 140)) return false // palm / finger scroll
    if (e.pointerType === 'mouse' && e.button !== 0) return false
    return true
  }
  const down = (e: React.PointerEvent) => {
    if (!accept(e)) return
    e.preventDefault()
    e.stopPropagation()
    ref.current?.setPointerCapture?.(e.pointerId)
    const [x, y] = local(e)
    const pr = e.pointerType === 'pen' ? e.pressure || 0.5 : 0.5
    if (ink.tool === 'lasso') {
      setSel([])
      loopRef.current = [x, y]
      setLoop([x, y])
      g.current = { id: e.pointerId, pts: [], s: null as unknown as StrokeData, erased: false, list: [] }
      return
    }
    if (ink.tool === 'eraser') {
      const list = latest.current.filter((s) => !hits(s, x, y, 8))
      g.current = { id: e.pointerId, pts: [], s: null as unknown as StrokeData, erased: list.length !== latest.current.length, list }
      return
    }
    const t = ink.tool
    const hl = t === 'highlighter'
    const s: StrokeData = { tool: inkTool(t), color: hl ? ink.color.highlighter : ink.color.ink, size: ink.size[t], opacity: INK_PRESETS[inkTool(t)].opacity, points: [], pressure: e.pointerType === 'pen' }
    g.current = { id: e.pointerId, pts: [x, y, pr], s, erased: false, list: [] }
  }
  const move = (e: React.PointerEvent) => {
    const c = g.current
    if (!c || c.id !== e.pointerId) return
    e.preventDefault()
    const evs = (e.nativeEvent.getCoalescedEvents?.() ?? []) as PointerEvent[]
    const list = evs.length ? evs : [e.nativeEvent]
    const r = ref.current!.getBoundingClientRect()
    if (ink.tool === 'lasso') {
      const lp = loopRef.current
      if (!lp) return
      for (const ev of list) lp.push(ev.clientX - r.left, ev.clientY - r.top)
      setLoop([...lp])
      return
    }
    for (const ev of list) {
      const x = ev.clientX - r.left
      const y = ev.clientY - r.top
      if (ink.tool === 'eraser') {
        const next = c.list.filter((s) => !hits(s, x, y, 8))
        if (next.length !== c.list.length) {
          c.list = next
          c.erased = true
        }
        continue
      }
      const p = ev.pointerType === 'pen' ? ev.pressure : 0.5
      if (ev.pointerType === 'pen' && p === 0) continue // lift-off sample
      c.pts.push(x, y, p || 0.5)
    }
    if (ink.tool === 'eraser') {
      if (c.erased) bump((n) => n + 1)
      return
    }
    cancelAnimationFrame(raf.current)
    raf.current = requestAnimationFrame(() => {
      if (!g.current) return
      setLive({ d: outlineToSvgPath(strokeOutline(g.current.pts, g.current.s, false)), s: g.current.s })
    })
  }
  const up = (e: React.PointerEvent) => {
    const c = g.current
    if (!c || c.id !== e.pointerId) return
    g.current = null
    cancelAnimationFrame(raf.current)
    setLive(null)
    if (ink.tool === 'lasso') {
      const lp = loopRef.current
      loopRef.current = null
      setLoop(null)
      if (lp) setSel(lassoed(latest.current, lp))
      return
    }
    if (ink.tool === 'eraser') {
      if (c.erased) onChange(c.list)
      return
    }
    let pts = c.pts
    if (pts.length === 3) pts = [...pts, pts[0] + 0.1, pts[1], pts[2]]
    else {
      const straight = c.s.tool === 'highlighter' ? straightenStroke(pts, 1) : null
      pts = straight ?? smoothInk(c.s.pressure ? steadyLiftOff(pts) : pts, inkStep(c.s.size), 0.6)
    }
    onChange([...latest.current, { ...c.s, points: pts.map((v) => Math.round(v * 100) / 100) }])
  }
  const removeSelected = () => {
    const drop = new Set(sel)
    setSel([])
    onChange(latest.current.filter((_, i) => !drop.has(i)))
  }
  // two-finger tap = undo, three-finger tap = redo (fingers only; quick, without moving)
  const touchStart = (e: React.TouchEvent) => {
    if (!ink.on) return
    const n = e.touches.length
    if (n >= 2) taps.current = { n: Math.max(n, taps.current?.n ?? 0), t: taps.current?.t ?? Date.now(), moved: false, x: e.touches[0].clientX, y: e.touches[0].clientY }
  }
  const touchMove = (e: React.TouchEvent) => {
    const t = taps.current
    if (t && Math.hypot(e.touches[0].clientX - t.x, e.touches[0].clientY - t.y) > 12) t.moved = true
  }
  const touchEnd = (e: React.TouchEvent) => {
    const t = taps.current
    if (!t || e.touches.length) return
    taps.current = null
    if (t.moved || Date.now() - t.t > 350) return
    if (t.n === 2) onUndo?.()
    else if (t.n === 3) onRedo?.()
  }
  // erasing: show what's left while the eraser moves
  const shown = g.current && ink.tool === 'eraser' ? g.current.list : strokes
  const picked = sel.length ? boundsOf(sel.map((i) => strokes[i]).filter(Boolean)) : null
  return (
    <div
      ref={ref}
      data-testid={testid}
      className={className}
      style={{ ...style, touchAction: ink.on && !ink.penSeen ? 'none' : style?.touchAction, cursor: ink.on ? 'crosshair' : style?.cursor }}
      onPointerDown={down}
      onPointerMove={move}
      onPointerUp={up}
      onPointerCancel={up}
      onTouchStart={touchStart}
      onTouchMove={touchMove}
      onTouchEnd={touchEnd}
      onKeyDown={(e) => {
        if (sel.length && (e.key === 'Backspace' || e.key === 'Delete')) {
          e.preventDefault()
          removeSelected()
        }
      }}
      tabIndex={sel.length ? 0 : undefined}
    >
      <StrokesSvg strokes={shown} live={live} />
      {loop && (
        <svg className="pointer-events-none absolute inset-0 h-full w-full overflow-visible" aria-hidden>
          <polyline points={loop.join(' ')} fill="rgba(10,132,255,0.06)" stroke="var(--accent)" strokeWidth={1.5} strokeDasharray="5 4" />
        </svg>
      )}
      {picked && (
        <>
          <div
            className="pointer-events-none absolute rounded-[6px] border-2 border-dashed border-[var(--accent)] bg-[rgba(10,132,255,0.06)]"
            style={{ left: picked.x, top: picked.y, width: picked.w, height: picked.h }}
            data-testid="note-ink-selection"
          />
          <button
            type="button"
            onPointerDown={(e) => e.stopPropagation()}
            onClick={removeSelected}
            className="absolute z-[3] flex items-center gap-1 rounded-full bg-[var(--danger)] px-3 py-1.5 text-[13px] font-semibold text-white shadow-lg"
            style={{ left: picked.x + picked.w - 70, top: Math.max(0, picked.y - 40) }}
          >
            Delete
          </button>
        </>
      )}
    </div>
  )
}

/** lowest point of any stroke (to keep the note tall enough for writing below the text) */
export function inkBottom(strokes: StrokeData[]): number {
  let b = 0
  for (const s of strokes) for (let i = 1; i < s.points.length; i += 3) b = Math.max(b, s.points[i] + s.size)
  return b
}
