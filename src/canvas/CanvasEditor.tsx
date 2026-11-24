import {
  forwardRef,
  useCallback,
  useEffect,
  useImperativeHandle,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from 'react'
import Konva from 'konva'
import { Group, Layer, Line, Rect, Shape, Stage, Transformer } from 'react-konva'
import { useStore } from 'zustand'
import type { CanvasObject, InkTool, PaperBackground, Settings, Viewport } from '../db/types'
import type { EditorStore, Tool } from './store'
import { makeObject } from './store'
import { ConnectorNode, ObjectNode } from './nodes'
import { drawPattern, paperStyle, GRID } from './paper'
import { isBounded, type Surface } from './surface'
import {
  objectBounds,
  pointInPolygon,
  toObjectLocal,
  rectContains,
  rectsIntersect,
  smoothInk,
  straightenStroke,
  rotatePt,
  shapeHit,
  snap,
  splitStroke,
  strokeGeometry,
  strokeHit,
  unionRects,
  type Pt,
  type Rect as R,
} from './geometry'
import { outlineToSvgPath, strokeOutline, steadyLiftOff, INK_PRESETS } from './ink'
import { drawPencil } from './pencil'
import { measureTextHeight, textDefaults, DEFAULT_TEXT_WIDTH } from './text'
import { SettledViewContext, ViewScaleContext, invertColor, tapGate } from './context'
import { TextEditOverlay } from './TextEditOverlay'
import { recognizeShape, snapAnchors, snapPoint, type RecognizedShape } from './recognize'
import { clamp, newId } from '../lib/util'
import { toast } from '../components/glass'

Konva.dragDistance = 4
Konva.hitOnDragEnabled = false

export const MIN_SCALE = 0.05
export const MAX_SCALE = 8

export interface EditorHandle {
  zoomToFit: () => void
  zoomToSelection: () => void
  zoomTo: (scale: number) => void
  zoomBy: (factor: number) => void
  /** Scroll a document page into view (fit width). */
  showSurface: (id: string, mode?: 'fit-page' | 'fit-width' | 'top', animate?: boolean) => void
  /** World point at the center of the screen, and the surface under it. */
  center: () => { world: Pt; surface: Surface | null }
  stage: () => Konva.Stage | null
  container: () => HTMLDivElement | null
  getViewport: () => Viewport
  setViewport: (v: Viewport) => void
  /** Picture of an area of the page(s) as on screen (world polygon). Box → rectangle, lasso → cut to shape. */
  capture: (poly: number[], shape: 'box' | 'lasso') => Promise<{ blob: Blob; bounds: { x: number; y: number; width: number; height: number } } | null>
}

export interface CanvasEditorProps {
  store: EditorStore
  surfaces: Surface[]
  kind: 'board' | 'document'
  background: PaperBackground
  appDark: boolean
  settings: Settings
  initialViewport?: Viewport
  onViewportChange?: (v: Viewport) => void
  /** Rendered under a surface's objects (PDF page bitmaps, page templates). */
  renderSurface?: (s: Surface, visible: boolean) => ReactNode
  /** Tap on a surface with a navigation-type gesture. Return true if handled (e.g. PDF link). */
  onSurfaceTap?: (s: Surface, local: Pt) => boolean
  onDoubleTapObject?: (o: CanvasObject) => void
  onVisibleSurfacesChange?: (ids: string[], primary: string | null) => void
  onObjectsDropped?: (files: File[], world: Pt) => void
  /** Press-and-hold (finger, Pencil in select mode) or right-click. */
  onLongPress?: (info: LongPressInfo) => void
  /** Navigation tap on an item that has a link. */
  onOpenLink?: (o: CanvasObject) => void
  /** Tap on a comment pin. */
  onOpenComment?: (o: CanvasObject) => void
  /** Inverted colours view: live ink is drawn in its inverted colour too */
  invert?: boolean
  /** Recording playback: items created between `from` and `to` (epoch ms) after `at` are faded. */
  playback?: { from: number; to: number; at: number } | null
  /** Finger tap on ink/items during playback (to jump the audio there). Return true if handled. */
  onPlaybackTap?: (o: CanvasObject) => boolean
  /** Screen space covered by floating chrome; used when fitting pages. */
  insets?: { top: number; left: number; right: number; bottom: number }
  children?: ReactNode
}

export interface LongPressInfo {
  /** viewport (client) coordinates */
  client: Pt
  /** coordinates relative to the editor container */
  screen: Pt
  world: Pt
  surface: Surface | null
  /** surface-local point */
  local: Pt | null
  /** item under the finger (top-level object id), if any */
  hitId: string | null
  pointerType: string
}

type Gesture =
  | { kind: 'none' }
  | {
      kind: 'draw'
      id: number
      surface: Surface
      points: number[]
      pressure: boolean
      tool: InkTool
      /** hold-to-shape: where the pen last rested, and the timer that fires if it stays */
      hold: { x: number; y: number; timer: ReturnType<typeof setTimeout> | null }
      shape: RecognizedShape | null
      /** browser-predicted next points (drawn live only, never stored) — hides input latency */
      predicted: number[]
      /** when the pen touched down (performance.now) */
      t0: number
    }
  | { kind: 'erase'; id: number; last: Pt | null }
  | { kind: 'laser'; id: number }
  | { kind: 'pan'; id: number; sx: number; sy: number; px: number; py: number; moved: boolean; t0: number; samples: Array<{ x: number; y: number; t: number }> }
  | { kind: 'pinch'; d0: number; c0: Pt; s0: number; p0: Pt }
  | { kind: 'marquee'; id: number; start: Pt; cur: Pt; additive: boolean }
  | { kind: 'lasso'; id: number; points: number[] }
  | { kind: 'shape'; id: number; surface: Surface; start: Pt; cur: Pt }
  | { kind: 'konva'; id: number; sx: number; sy: number; moved: boolean; t0: number; hitId: string | null }
  | { kind: 'tap'; id: number; sx: number; sy: number; moved: boolean; t0: number }
  | { kind: 'movesel'; id: number; start: Pt; starts: Map<string, Pt>; moved: boolean }

const LONG_PRESS_MS = 500
const LASER_MS = 700
/** "Stay" laser: how long the trail remains after the Pencil was last used */
const LASER_STAY_MS = 2000
const DRAW_TOOLS = new Set<Tool>(['pen', 'fountain', 'ballpoint', 'brush', 'pencil', 'highlighter'])
/** Spacing of smoothed ink samples (surface units): dense enough for round curves, small enough to store. */
/** rectangle with rounded corners (radius clamped to the box) on a canvas path */
function roundRectPath(ctx: { moveTo: (x: number, y: number) => void; arcTo: (x1: number, y1: number, x2: number, y2: number, r: number) => void; closePath: () => void }, x: number, y: number, w: number, h: number, r: number) {
  const rr = Math.max(0, Math.min(r, w / 2, h / 2))
  ctx.moveTo(x + rr, y)
  ctx.arcTo(x + w, y, x + w, y + h, rr)
  ctx.arcTo(x + w, y + h, x, y + h, rr)
  ctx.arcTo(x, y + h, x, y, rr)
  ctx.arcTo(x, y, x + w, y, rr)
  ctx.closePath()
}

const inkStep = (size: number) => Math.min(2.5, Math.max(0.6, size * 0.3))

export const CanvasEditor = forwardRef<EditorHandle, CanvasEditorProps>(function CanvasEditor(props, ref) {
  const { store, surfaces, kind, background, appDark, settings, playback } = props
  const containerRef = useRef<HTMLDivElement>(null)
  /** where/when the last Pencil stroke ended (to ignore Pencil bounce) */
  const lastInk = useRef<{ surface: string; x: number; y: number; t: number } | null>(null)
  const stageRef = useRef<Konva.Stage>(null)
  const liveLayerRef = useRef<Konva.Layer>(null)
  const bgLayerRef = useRef<Konva.Layer>(null)
  const trRef = useRef<Konva.Transformer>(null)
  const [size, setSize] = useState({ width: 0, height: 0 })
  const [view, setView] = useState<Viewport>(props.initialViewport ?? { x: 0, y: 0, scale: 1 })
  const [scaleQ, setScaleQ] = useState(view.scale)
  const [settled, setSettled] = useState<{ x: number; y: number; scale: number } | null>(null)

  const objects = useStore(store, (s) => s.objects)
  const selection = useStore(store, (s) => s.selection)
  const tool = useStore(store, (s) => s.tool)
  const editingTextId = useStore(store, (s) => s.editingTextId)
  const connectFrom = useStore(store, (s) => s.connectFrom)
  const captureArea = useStore(store, (s) => s.captureArea)

  const propsRef = useRef(props)
  propsRef.current = props

  const paper = paperStyle(background.color, appDark)

  /* ---------------------------- Viewport sync ---------------------------- */

  const viewTimer = useRef<number | null>(null)
  const scaleTimer = useRef<ReturnType<typeof setTimeout> | null>(null)
  const reactTimer = useRef<ReturnType<typeof setTimeout> | null>(null)
  const idleTimer = useRef<ReturnType<typeof setTimeout> | null>(null)
  const lastReact = useRef(0)
  const contentLayerRef = useRef<Konva.Layer>(null)

  /** Push the viewport into React (culling, zoom label, persistence). Throttled during motion. */
  const pushReact = useCallback(() => {
    const st = stageRef.current
    if (!st) return
    lastReact.current = performance.now()
    const v = { x: st.x(), y: st.y(), scale: st.scaleX() }
    setView(v)
    propsRef.current.onViewportChange?.(v)
    if (scaleTimer.current) clearTimeout(scaleTimer.current)
    scaleTimer.current = setTimeout(() => {
      setScaleQ(v.scale)
      setSettled(v)
    }, 160)
  }, [])

  const syncView = useCallback(() => {
    if (viewTimer.current !== null) return
    viewTimer.current = requestAnimationFrame(() => {
      viewTimer.current = null
      if (!stageRef.current) return
      bgLayerRef.current?.batchDraw()
      // While the view is moving, skip Konva's hit-graph redraw (expensive with many objects).
      const layer = contentLayerRef.current
      if (layer?.listening()) layer.listening(false)
      if (idleTimer.current) clearTimeout(idleTimer.current)
      idleTimer.current = setTimeout(() => {
        layer?.listening(true)
        layer?.batchDraw()
      }, 180)
      if (reactTimer.current) clearTimeout(reactTimer.current)
      if (performance.now() - lastReact.current > 120) pushReact()
      else reactTimer.current = setTimeout(pushReact, 130)
    })
  }, [pushReact])

  /** Document bounds (all pages) in world units, or null for boards. */
  const docBounds = useMemo(() => {
    if (kind !== 'document') return null
    return unionRects(surfaces.filter(isBounded).map((s) => ({ x: s.x, y: s.y, width: s.width!, height: s.height! })))
  }, [kind, surfaces])
  const docBoundsRef = useRef(docBounds)
  docBoundsRef.current = docBounds
  const scrollbarSync = useRef<(() => void) | null>(null)

  /**
   * Documents scroll like a notebook app: pages stay centred while they fit the
   * width, can't be dragged off into empty space, and scrolling stops at the
   * first/last page. Boards stay unbounded.
   */
  const constrain = useCallback((v: Viewport): Viewport => {
    const b = docBoundsRef.current
    const el = containerRef.current
    if (!b || !el) return v
    const W = el.clientWidth
    const H = el.clientHeight
    const ins = propsRef.current.insets ?? { top: 16, left: 0, right: 0, bottom: 0 }
    const availL = ins.left
    const availW = W - ins.left - ins.right
    const cw = b.width * v.scale
    let x = v.x
    if (cw <= availW - 16) x = availL + availW / 2 - (b.x + b.width / 2) * v.scale
    else {
      const minX = W - 24 - (b.x + b.width) * v.scale
      const maxX = availL + 24 - b.x * v.scale
      x = clamp(x, minX, maxX)
    }
    const top = ins.top - b.y * v.scale
    const bottom = H - ins.bottom - 40 - (b.y + b.height) * v.scale
    const y = bottom > top ? top : clamp(v.y, bottom, top)
    return { scale: v.scale, x, y }
  }, [])

  const applyViewport = useCallback(
    (v: Viewport) => {
      const st = stageRef.current
      if (!st) return
      const c = constrain({ ...v, scale: clamp(v.scale, MIN_SCALE, MAX_SCALE) })
      st.scale({ x: c.scale, y: c.scale })
      st.position({ x: c.x, y: c.y })
      st.batchDraw()
      scrollbarSync.current?.()
      syncView()
    },
    [syncView, constrain],
  )

  /* Smooth glide to a viewport (page changes). A finger / Pencil / wheel stops it at once. */
  const animRaf = useRef<number | null>(null)
  const stopGlide = useCallback(() => {
    if (animRaf.current !== null) cancelAnimationFrame(animRaf.current)
    animRaf.current = null
  }, [])
  const glideTo = useCallback(
    (target: Viewport) => {
      const st = stageRef.current
      if (!st) return
      stopGlide()
      const to = constrain({ ...target, scale: clamp(target.scale, MIN_SCALE, MAX_SCALE) })
      if (document.documentElement.classList.contains('reduce-motion') || window.matchMedia('(prefers-reduced-motion: reduce)').matches) return applyViewport(to)
      let from = { scale: st.scaleX(), x: st.x(), y: st.y() }
      // a long jump (many pages away) starts just short of the page and slides in, instead of flying past every page
      const H = st.height()
      const dy = to.y - from.y
      if (Math.abs(dy) > H * 1.6 && Math.abs(to.scale / from.scale - 1) < 0.02) {
        from = { ...from, y: to.y - Math.sign(dy) * H * 1.1 }
        applyViewport(from)
      }
      const t0 = performance.now()
      const dur = 420
      const ease = (t: number) => 1 - Math.pow(1 - t, 4)
      const step = (now: number) => {
        const t = Math.min(1, (now - t0) / dur)
        const e = ease(t)
        applyViewport({
          scale: from.scale * Math.pow(to.scale / from.scale, e),
          x: from.x + (to.x - from.x) * e,
          y: from.y + (to.y - from.y) * e,
        })
        animRaf.current = t < 1 ? requestAnimationFrame(step) : null
      }
      animRaf.current = requestAnimationFrame(step)
    },
    [applyViewport, constrain, stopGlide],
  )
  useEffect(() => {
    const el = containerRef.current
    if (!el) return
    el.addEventListener('pointerdown', stopGlide, true)
    el.addEventListener('wheel', stopGlide, { capture: true, passive: true })
    return () => {
      el.removeEventListener('pointerdown', stopGlide, true)
      el.removeEventListener('wheel', stopGlide, true)
      stopGlide()
    }
  }, [stopGlide])

  const zoomAround = useCallback(
    (factor: number, screen: Pt) => {
      const st = stageRef.current
      if (!st) return
      const s0 = st.scaleX()
      const s = clamp(s0 * factor, MIN_SCALE, MAX_SCALE)
      const wx = (screen.x - st.x()) / s0
      const wy = (screen.y - st.y()) / s0
      applyViewport({ scale: s, x: screen.x - wx * s, y: screen.y - wy * s })
    },
    [applyViewport],
  )

  // Resize: keep the world point at the screen center fixed (rotation-safe).
  useEffect(() => {
    const el = containerRef.current
    if (!el) return
    let prev: { width: number; height: number } | null = null
    const ro = new ResizeObserver(() => {
      const width = el.clientWidth
      const height = el.clientHeight
      const st = stageRef.current
      if (prev && st && (prev.width !== width || prev.height !== height)) {
        st.position({ x: st.x() + (width - prev.width) / 2, y: st.y() + (height - prev.height) / 2 })
        syncView()
      }
      prev = { width, height }
      setSize({ width, height })
    })
    ro.observe(el)
    return () => ro.disconnect()
  }, [syncView])

  /* ------------------------------ Helpers ------------------------------- */

  const toWorld = useCallback((clientX: number, clientY: number): Pt => {
    const st = stageRef.current!
    const r = containerRef.current!.getBoundingClientRect()
    return { x: (clientX - r.left - st.x()) / st.scaleX(), y: (clientY - r.top - st.y()) / st.scaleX() }
  }, [])
  const toScreen = useCallback((clientX: number, clientY: number): Pt => {
    const r = containerRef.current!.getBoundingClientRect()
    return { x: clientX - r.left, y: clientY - r.top }
  }, [])

  const surfaceMap = useMemo(() => new Map(surfaces.map((s) => [s.id, s])), [surfaces])

  const surfaceAt = useCallback(
    (w: Pt): Surface | null => {
      const ss = propsRef.current.surfaces
      for (const s of ss) {
        if (!isBounded(s)) return s
        if (rectContains({ x: s.x, y: s.y, width: s.width!, height: s.height! }, w)) return s
      }
      // Forgiving edge: a stroke started just outside a page still lands on that page (clipped).
      const tol = 28 / (stageRef.current?.scaleX() ?? 1)
      for (const s of ss) {
        if (rectContains({ x: s.x - tol, y: s.y - tol, width: s.width! + tol * 2, height: s.height! + tol * 2 }, w)) return s
      }
      return null
    },
    [],
  )

  const worldBounds = useCallback(
    (o: CanvasObject): R | null => {
      const s = surfaceMap.get(o.ownerId)
      if (!s) return null
      const b = objectBounds(o)
      return { x: b.x + s.x, y: b.y + s.y, width: b.width, height: b.height }
    },
    [surfaceMap],
  )

  const groupOf = useCallback((id: string) => {
    const objs = store.getState().objects
    const g = objs[id]?.groupId
    if (!g) return [id]
    return Object.values(objs)
      .filter((o) => o.groupId === g)
      .map((o) => o.id)
  }, [store])

  /** id of the top-level object under a screen point (Konva hit graph). */
  const hitObject = useCallback((screen: Pt): { id: string; control: boolean } | null => {
    const st = stageRef.current
    if (!st) return null
    const shape = st.getIntersection(screen)
    if (shape) {
      let n: Konva.Node | null = shape
      let control = false
      while (n && n !== st) {
        if (n.eventListeners?.click?.length || n.eventListeners?.tap?.length) control = true
        if (n.name() === 'obj') return { id: n.id(), control }
        n = n.getParent()
      }
    }
    // Geometric fallback: the hit layer is skipped while the page moves (and refreshes a frame
    // late after edits), so a quick tap right after scrolling could miss. Ink is excluded.
    const k = st.scaleX()
    const w = { x: (screen.x - st.x()) / k, y: (screen.y - st.y()) / k }
    const surf = surfaceAt(w)
    if (!surf) return null
    const p = { x: w.x - surf.x, y: w.y - surf.y }
    const r = 8 / k
    const cands = Object.values(store.getState().objects)
      .filter((o) => o.ownerId === surf.id && o.type !== 'stroke' && o.type !== 'connector')
      .sort((a, b) => b.z - a.z)
    for (const o of cands) {
      if (o.type === 'shape') {
        if (shapeHit(o, p, r)) return { id: o.id, control: false }
        continue
      }
      const q = toObjectLocal(o, p)
      if (q.x >= -r && q.y >= -r && q.x <= o.width + r && q.y <= o.height + r) return { id: o.id, control: false }
    }
    return null
  }, [surfaceAt, store])

  /* ---------------------- Visible area & culling ------------------------ */

  const visibleRect = useMemo<R>(() => {
    const w = size.width / view.scale
    const h = size.height / view.scale
    const x = -view.x / view.scale
    const y = -view.y / view.scale
    return { x: x - w * 0.5, y: y - h * 0.5, width: w * 2, height: h * 2 }
  }, [view, size])

  const screenRect = useMemo<R>(
    () => ({ x: -view.x / view.scale, y: -view.y / view.scale, width: size.width / view.scale, height: size.height / view.scale }),
    [view, size],
  )

  const visibleSurfaces = useMemo(() => {
    return surfaces.filter((s) => !isBounded(s) || rectsIntersect(visibleRect, { x: s.x, y: s.y, width: s.width!, height: s.height! }))
  }, [surfaces, visibleRect])

  useEffect(() => {
    const cb = propsRef.current.onVisibleSurfacesChange
    if (!cb) return
    const onScreen = surfaces.filter((s) => isBounded(s) && rectsIntersect(screenRect, { x: s.x, y: s.y, width: s.width!, height: s.height! }))
    // primary = the page covering the vertical center of the screen (or the most visible one)
    const cy = screenRect.y + screenRect.height / 2
    const primary = onScreen.find((s) => cy >= s.y && cy <= s.y + s.height!) ?? onScreen[0]
    cb(
      onScreen.map((s) => s.id),
      primary?.id ?? null,
    )
  }, [screenRect, surfaces])

  const bySurface = useMemo(() => {
    const m = new Map<string, CanvasObject[]>()
    for (const o of Object.values(objects)) {
      if (o.type === 'connector') continue
      const arr = m.get(o.ownerId)
      if (arr) arr.push(o)
      else m.set(o.ownerId, [o])
    }
    for (const arr of m.values()) arr.sort((a, b) => a.z - b.z)
    return m
  }, [objects])

  const connectors = useMemo(() => Object.values(objects).filter((o) => o.type === 'connector'), [objects])

  /* ------------------------------ Transformer ---------------------------- */

  const selectable = tool === 'select' || tool === 'lasso'

  // Quick-select ends when the selection is cleared (back to the pen) or another tool is picked.
  useEffect(() => {
    const back = returnTool.current
    if (!back) return
    if (tool !== 'select') returnTool.current = null
    else if (!selection.length) {
      returnTool.current = null
      store.getState().setTool(back)
    }
  }, [selection, tool, store])

  useEffect(() => {
    const tr = trRef.current
    const st = stageRef.current
    if (!tr || !st) return
    const nodes = selectable
      ? selection
          .map((id) => objects[id])
          .filter((o) => o && !o.locked && o.type !== 'connector' && o.id !== editingTextId)
          .map((o) => st.findOne('#' + o!.id))
          .filter((n): n is Konva.Node => !!n)
      : []
    tr.nodes(nodes)
    const single = nodes.length === 1 ? objects[nodes[0].id()] : null
    const keepRatio = nodes.some((n) => {
      const t = objects[n.id()]?.type
      return t === 'image' || t === 'pdfPage' || t === 'document'
    })
    tr.keepRatio(keepRatio)
    const pins = nodes.length > 0 && nodes.every((n) => objects[n.id()]?.type === 'comment')
    tr.rotateEnabled(!pins)
    tr.enabledAnchors(
      pins
        ? []
        : single?.type === 'text'
        ? ['middle-left', 'middle-right']
        : keepRatio
          ? ['top-left', 'top-right', 'bottom-left', 'bottom-right']
          : ['top-left', 'top-center', 'top-right', 'middle-right', 'middle-left', 'bottom-left', 'bottom-center', 'bottom-right'],
    )
    tr.getLayer()?.batchDraw()
  }, [selection, objects, selectable, editingTextId, visibleSurfaces])

  const onTransformStart = () => store.getState().beginGesture()
  const onTransform = () => {
    // Text reflows live: convert horizontal scale into width.
    const tr = trRef.current!
    const nodes = tr.nodes()
    if (nodes.length !== 1) return
    const n = nodes[0]
    const o = store.getState().objects[n.id()]
    if (o?.type !== 'text') return
    const width = Math.max(40, o.width * n.scaleX())
    n.scale({ x: 1, y: 1 })
    store.getState().live([{ ...o, x: n.x(), y: n.y(), width, height: measureTextHeight(o.data, width) }])
  }
  const onTransformEnd = () => {
    const tr = trRef.current!
    const objs = store.getState().objects
    const updates: CanvasObject[] = []
    for (const n of tr.nodes()) {
      const o = objs[n.id()]
      if (!o) continue
      const sx = n.scaleX()
      const sy = n.scaleY()
      n.scale({ x: 1, y: 1 })
      const base = { ...o, x: n.x(), y: n.y(), rotation: n.rotation() } as CanvasObject
      if (o.type === 'stroke') {
        const pts = o.data.points.map((v, i) => (i % 3 === 0 ? v * sx : i % 3 === 1 ? v * sy : v))
        updates.push({ ...base, width: o.width * sx, height: o.height * sy, data: { ...o.data, points: pts, size: o.data.size * Math.sqrt(Math.abs(sx * sy)) } } as CanvasObject)
      } else if (o.type === 'shape' && o.data.points) {
        const pts = o.data.points.map((v, i) => (i % 2 === 0 ? v * sx : v * sy))
        updates.push({ ...base, width: o.width * sx, height: o.height * sy, data: { ...o.data, points: pts } } as CanvasObject)
      } else if (o.type === 'text') {
        const width = Math.max(40, o.width * sx)
        updates.push({ ...base, width, height: measureTextHeight(o.data, width) } as CanvasObject)
      } else {
        updates.push({ ...base, width: Math.max(8, o.width * sx), height: Math.max(8, o.height * sy) } as CanvasObject)
      }
    }
    store.getState().live(updates)
    store.getState().endGesture()
  }

  /* ------------------------------- Dragging ------------------------------ */

  const dragStart = useRef<Map<string, Pt>>(new Map())
  const guidesRef = useRef<Konva.Group>(null)

  const onDragStart = (e: Konva.KonvaEventObject<DragEvent>) => {
    const n = e.target
    if (n.name() !== 'obj') return
    const m = new Map<string, Pt>()
    for (const tn of trRef.current?.nodes() ?? [n]) m.set(tn.id(), tn.position())
    if (!m.has(n.id())) m.set(n.id(), n.position())
    dragStart.current = m
  }

  const onDragMove = (e: Konva.KonvaEventObject<DragEvent>) => {
    const n = e.target
    if (n.name() !== 'obj') return
    const st = stageRef.current!
    const g = guidesRef.current!
    g.destroyChildren()
    const o = store.getState().objects[n.id()]
    const s = o ? surfaceMap.get(o.ownerId) : null
    if (!o || !s) return
    let dx = 0
    let dy = 0
    if (settings.snapToGrid) {
      dx = snap(n.x(), GRID) - n.x()
      dy = snap(n.y(), GRID) - n.y()
    } else {
      // Alignment guides against nearby visible objects (edges & centers)
      const moving = new Set((trRef.current?.nodes() ?? []).map((x) => x.id()))
      moving.add(n.id())
      const box = n.getClientRect({ relativeTo: st as unknown as Konva.Container })
      const xs = [box.x, box.x + box.width / 2, box.x + box.width]
      const ys = [box.y, box.y + box.height / 2, box.y + box.height]
      const th = 6 / st.scaleX()
      let bestX: { d: number; line: number } | null = null
      let bestY: { d: number; line: number } | null = null
      for (const other of Object.values(store.getState().objects)) {
        if (moving.has(other.id) || other.type === 'connector' || other.type === 'stroke') continue
        const b = worldBounds(other)
        if (!b || !rectsIntersect(b, visibleRect)) continue
        const oxs = [b.x, b.x + b.width / 2, b.x + b.width]
        const oys = [b.y, b.y + b.height / 2, b.y + b.height]
        for (const a of xs)
          for (const t of oxs) {
            const d = t - a
            if (Math.abs(d) < th && (!bestX || Math.abs(d) < Math.abs(bestX.d))) bestX = { d, line: t }
          }
        for (const a of ys)
          for (const t of oys) {
            const d = t - a
            if (Math.abs(d) < th && (!bestY || Math.abs(d) < Math.abs(bestY.d))) bestY = { d, line: t }
          }
      }
      const lw = 1 / st.scaleX()
      if (bestX) {
        dx = bestX.d
        g.add(new Konva.Line({ points: [bestX.line, screenRect.y, bestX.line, screenRect.y + screenRect.height], stroke: '#ff2d55', strokeWidth: lw, dash: [4 * lw, 4 * lw] }))
      }
      if (bestY) {
        dy = bestY.d
        g.add(new Konva.Line({ points: [screenRect.x, bestY.line, screenRect.x + screenRect.width, bestY.line], stroke: '#ff2d55', strokeWidth: lw, dash: [4 * lw, 4 * lw] }))
      }
    }
    if (dx || dy) {
      for (const tn of new Set([n, ...(trRef.current?.nodes() ?? [])])) tn.position({ x: tn.x() + dx, y: tn.y() + dy })
    }
    g.getLayer()?.batchDraw()
  }

  const onDragEnd = (e: Konva.KonvaEventObject<DragEvent>) => {
    const n = e.target
    if (n.name() !== 'obj') return
    guidesRef.current?.destroyChildren()
    guidesRef.current?.getLayer()?.batchDraw()
    const objs = store.getState().objects
    const nodes = new Set([n, ...(trRef.current?.nodes() ?? [])])
    const updates: CanvasObject[] = []
    for (const tn of nodes) {
      const o = objs[tn.id()]
      if (!o) continue
      if (o.x !== tn.x() || o.y !== tn.y()) updates.push({ ...o, x: tn.x(), y: tn.y() } as CanvasObject)
    }
    store.getState().commit(updates)
  }

  /* ------------------------------ Live layer ----------------------------- */

  const livePath = useRef<Konva.Path | null>(null)
  const liveGroup = useRef<Konva.Group | null>(null)
  const eraserCursor = useRef<Konva.Circle | null>(null)
  const lassoLine = useRef<Konva.Line | null>(null)
  const marqueeRect = useRef<Konva.Rect | null>(null)
  const shapePreview = useRef<Konva.Shape | null>(null)
  const rafDraw = useRef<number | null>(null)
  const lastLiveDraw = useRef(0)
  /** Tool to return to after a finger tap selected a shape/image while writing. */
  const returnTool = useRef<Tool | null>(null)
  const laserPts = useRef<Array<{ x: number; y: number; t: number; s: number }>>([])
  const laserStroke = useRef(0)
  const laserLast = useRef(0)
  const laserDown = useRef(false)
  const laserRaf = useRef<number | null>(null)
  const laserGroup = useRef<Konva.Group | null>(null)
  /** two-finger tap = undo, three-finger tap = redo (Goodnotes/Notability convention) */
  const multiTap = useRef<{ t0: number; max: number; moved: boolean; starts: Map<number, Pt> } | null>(null)
  const longPress = useRef<{ id: number; cx: number; cy: number; type: string; timer: ReturnType<typeof setTimeout> } | null>(null)

  const clearLive = () => {
    livePath.current?.destroy()
    livePath.current = null
    liveGroup.current?.destroy()
    liveGroup.current = null
    eraserCursor.current?.destroy()
    eraserCursor.current = null
    lassoLine.current?.destroy()
    lassoLine.current = null
    marqueeRect.current?.destroy()
    marqueeRect.current = null
    shapePreview.current?.destroy()
    shapePreview.current = null
    liveLayerRef.current?.batchDraw()
  }

  /**
   * Hand a finished stroke's live ink over to the saved stroke without flicker.
   * Detaches it from the refs right away (so the next stroke gets fresh nodes and can never be
   * deleted by this cleanup), and removes it only once the saved object is on screen.
   */
  const retireLive = (objId: string) => {
    const group = liveGroup.current
    const preview = shapePreview.current
    livePath.current = null
    liveGroup.current = null
    shapePreview.current = null
    let frames = 0
    const check = () => {
      const st = stageRef.current
      const drawn = !!st?.findOne('#' + objId)
      if (drawn || ++frames > 90) {
        // one more frame so the content layer has painted the saved stroke
        requestAnimationFrame(() => {
          group?.destroy()
          preview?.destroy()
          liveLayerRef.current?.batchDraw()
        })
      } else requestAnimationFrame(check)
    }
    requestAnimationFrame(check)
  }

  /* ----------------------------- Input engine ---------------------------- */

  const gesture = useRef<Gesture>({ kind: 'none' })
  const pointers = useRef(new Map<number, { x: number; y: number; type: string }>())
  const penActive = useRef(false)
  const momentum = useRef<number | null>(null)
  const lastTap = useRef<{ id: string; t: number } | null>(null)
  const spaceDown = useRef(false)

  useEffect(() => {
    const el = containerRef.current
    if (!el) return

    const st = () => stageRef.current!
    const S = () => store.getState()
    // Pointer capture can throw for pointers the browser no longer tracks; never let that abort a stroke.
    const capture = (id: number) => {
      try {
        el.setPointerCapture(id)
      } catch {
        /* ignore */
      }
    }
    const release = (id: number) => {
      try {
        if (el.hasPointerCapture(id)) el.releasePointerCapture(id)
      } catch {
        /* ignore */
      }
    }

    const touchPointers = () => [...pointers.current.values()].filter((p) => p.type === 'touch')

    const startPinch = () => {
      const tps = touchPointers()
      if (tps.length < 2) return
      const [a, b] = tps
      cancelCurrent(true)
      const r = el.getBoundingClientRect()
      gesture.current = {
        kind: 'pinch',
        d0: Math.hypot(a.x - b.x, a.y - b.y) || 1,
        c0: { x: (a.x + b.x) / 2 - r.left, y: (a.y + b.y) / 2 - r.top },
        s0: st().scaleX(),
        p0: st().position(),
      }
    }

    /** Abort the active gesture (e.g. a second finger lands). */
    const cancelCurrent = (forPinch: boolean) => {
      const g = gesture.current
      if (g.kind === 'draw') {
        // A finger stroke interrupted by a pinch is discarded; pen strokes are never interrupted by touch.
        if (g.hold.timer) clearTimeout(g.hold.timer)
        clearLive()
      } else if (g.kind === 'erase') {
        S().endGesture()
        clearLive()
      } else if (g.kind === 'konva' && forPinch) {
        st()
          .find('.obj')
          .forEach((n) => n.isDragging() && n.stopDrag())
      } else if (g.kind === 'lasso' || g.kind === 'marquee' || g.kind === 'shape') {
        clearLive()
      }
      gesture.current = { kind: 'none' }
    }

    const roleFor = (e: PointerEvent): 'tool' | 'pan' | 'ignore' => {
      const t = S().tool
      if (e.pointerType === 'mouse') {
        if (e.button === 1 || spaceDown.current) return 'pan'
        if (e.button !== 0) return 'ignore'
        return t === 'hand' ? 'pan' : 'tool'
      }
      if (e.pointerType === 'pen') return t === 'hand' ? 'pan' : 'tool'
      // touch
      if (t === 'hand') return 'pan'
      // laser is Pencil-only: a finger scrolls the page
      if (t === 'laser') return 'pan'
      if (t === 'select' || t === 'text' || t === 'connector' || t === 'lasso') return 'tool'
      const mode = propsRef.current.settings.inputMode
      if (mode === 'finger-draw') return 'tool'
      if (mode === 'pencil-write-finger-nav') return 'pan'
      return 'ignore' // pencil-only: single fingers do nothing on the writing surface
    }

    /** Flick-to-scroll: keep moving after a finger pan, slowing down smoothly. */
    const startMomentum = (samples: Array<{ x: number; y: number; t: number }>) => {
      stopMomentum()
      if (samples.length < 2) return
      const a = samples[0]
      const b = samples[samples.length - 1]
      const dt = b.t - a.t
      if (dt < 8) return // not enough motion history to estimate a flick
      if (performance.now() - b.t > 80) return // finger rested before lifting
      const cap = (v: number) => clamp(v, -5, 5) // px/ms
      let vx = cap((b.x - a.x) / dt)
      let vy = cap((b.y - a.y) / dt)
      if (Math.hypot(vx, vy) < 0.25) return
      let last = performance.now()
      const step = () => {
        const now = performance.now()
        const d = now - last
        last = now
        const s0 = st()
        const want = { scale: s0.scaleX(), x: s0.x() + vx * d, y: s0.y() + vy * d }
        applyViewport(want)
        // stop when we hit the document's edge on the main axis
        if (Math.abs(s0.y() - want.y) > 0.5) vy = 0
        if (Math.abs(s0.x() - want.x) > 0.5) vx = 0
        const f = Math.pow(0.95, d / 16)
        vx *= f
        vy *= f
        momentum.current = Math.hypot(vx, vy) > 0.02 ? requestAnimationFrame(step) : null
      }
      momentum.current = requestAnimationFrame(step)
    }
    const stopMomentum = () => {
      if (momentum.current !== null) cancelAnimationFrame(momentum.current)
      momentum.current = null
    }

    /** Laser pointer: a glowing trail that fades within ~0.7 s; never saved. */
    const laserAdd = (w: Pt, newStroke = false) => {
      const now = performance.now()
      if (newStroke) laserStroke.current++
      laserPts.current.push({ x: w.x, y: w.y, t: now, s: laserStroke.current })
      laserDown.current = true
      laserLast.current = now
      if (laserRaf.current === null) laserRaf.current = requestAnimationFrame(laserFrame)
    }
    const laserFrame = () => {
      const layer = liveLayerRef.current
      const now = performance.now()
      const stay = S().toolOptions.laser.mode === 'stay'
      let pts: typeof laserPts.current
      let fadeAll = 1
      if (stay) {
        // "Stay": everything remains while you keep using the Pencil, then fades out together
        const idle = laserDown.current ? 0 : now - laserLast.current
        fadeAll = idle <= LASER_STAY_MS ? 1 : Math.max(0, 1 - (idle - LASER_STAY_MS) / 450)
        pts = fadeAll > 0 ? laserPts.current : []
        // keep it each point's age-independent: render all at full strength
        pts = pts.map((p) => ({ ...p, t: now }))
        if (!fadeAll) laserPts.current = []
      } else {
        pts = laserPts.current.filter((p) => now - p.t < LASER_MS)
        laserPts.current = pts
      }
      if (!layer) return
      const k = st().scaleX()
      if (!laserGroup.current) {
        laserGroup.current = new Konva.Group({ listening: false, name: 'laser' })
        layer.add(laserGroup.current)
      }
      const g = laserGroup.current
      g.destroyChildren()
      // draw the trail in short segments that get thinner and fainter with age
      for (let i = 1; i < pts.length; i++) {
        if (pts[i].s !== pts[i - 1].s) continue // separate Pencil strokes aren't joined
        const age = (now - pts[i].t) / LASER_MS
        const a = Math.max(0, 1 - age) * fadeAll
        g.add(new Konva.Line({ points: [pts[i - 1].x, pts[i - 1].y, pts[i].x, pts[i].y], stroke: '#ff2d55', strokeWidth: (2 + 4 * a) / k, lineCap: 'round', opacity: a, shadowColor: '#ff2d55', shadowBlur: 12 * a, shadowOpacity: 0.9, perfectDrawEnabled: false }))
      }
      const head = laserDown.current ? laserPts.current[laserPts.current.length - 1] : null
      if (head) {
        g.add(new Konva.Circle({ x: head.x, y: head.y, radius: 9 / k, fill: '#ff2d55', opacity: 0.35, perfectDrawEnabled: false }))
        g.add(new Konva.Circle({ x: head.x, y: head.y, radius: 4 / k, fill: '#ff2d55', shadowColor: '#ff2d55', shadowBlur: 14, shadowOpacity: 1, perfectDrawEnabled: false }))
      }
      layer.batchDraw()
      laserRaf.current = pts.length || laserDown.current ? requestAnimationFrame(laserFrame) : null
      if (laserRaf.current === null) {
        g.destroy()
        laserGroup.current = null
        layer.batchDraw()
      }
    }

    const onTransformer = (screen: Pt) => {
      const top = st().getIntersection(screen)
      return !!top && top.getParent()?.getClassName() === 'Transformer'
    }
    const selectionContains = (world: Pt) => {
      const rects = S()
        .selection.map((id) => S().objects[id])
        .filter((o) => o && !o.locked && o.type !== 'connector')
        .map((o) => worldBounds(o!))
        .filter((r): r is R => !!r)
      const u = unionRects(rects)
      const pad = 10 / st().scaleX()
      return !!u && world.x >= u.x - pad && world.x <= u.x + u.width + pad && world.y >= u.y - pad && world.y <= u.y + u.height + pad
    }
    /** Finger tap on a shape, image or text box while writing → select it (handles + style bar). */
    const quickSelect = (screen: Pt): boolean => {
      const t = S().tool
      if (t === 'select' || t === 'lasso') return false
      const hit = hitObject(screen)
      if (!hit || hit.control) return false
      const o = S().objects[hit.id]
      if (!o || o.locked || !(o.type === 'shape' || o.type === 'image' || o.type === 'text')) return false
      returnTool.current = t
      S().setTool('select')
      S().select(groupOf(hit.id))
      return true
    }

    const cancelLongPress = () => {
      if (longPress.current) clearTimeout(longPress.current.timer)
      longPress.current = null
    }
    const fireLongPress = (forced?: { cx: number; cy: number; type: string }) => {
      const lp = forced ?? longPress.current
      longPress.current = null
      if (!lp) return
      const g = gesture.current
      if (g.kind === 'konva') st().find('.obj').forEach((n) => n.isDragging() && n.stopDrag())
      if (g.kind !== 'none' && g.kind !== 'pinch') {
        if ('id' in g) release(g.id)
        cancelCurrent(false)
      }
      const world = toWorld(lp.cx, lp.cy)
      const screen = toScreen(lp.cx, lp.cy)
      const hit = hitObject(screen)
      const surface = surfaceAt(world)
      propsRef.current.onLongPress?.({
        client: { x: lp.cx, y: lp.cy },
        screen,
        world,
        surface,
        local: surface ? { x: world.x - surface.x, y: world.y - surface.y } : null,
        hitId: hit && !hit.control ? hit.id : null,
        pointerType: lp.type,
      })
    }
    const onContextMenu = (e: MouseEvent) => {
      if (!(e.target instanceof HTMLCanvasElement)) return
      e.preventDefault()
      cancelLongPress()
      fireLongPress({ cx: e.clientX, cy: e.clientY, type: 'mouse' })
    }

    const onDown = (e: PointerEvent) => {
      if (!(e.target instanceof HTMLCanvasElement) && !(e.target as HTMLElement).closest?.('.konvajs-content')) return
      stopMomentum()
      // Palm rejection: while the Pencil is writing, ignore touches entirely.
      if (e.pointerType === 'touch' && penActive.current) return
      // Very large contact areas are almost always a palm (fingers report ~20–50px).
      if (e.pointerType === 'touch' && (e.width > 140 || e.height > 140)) return
      pointers.current.set(e.pointerId, { x: e.clientX, y: e.clientY, type: e.pointerType })
      if (e.pointerType === 'pen') penActive.current = true
      if (e.pointerType === 'touch') {
        const n = touchPointers().length
        const mt = multiTap.current
        if (n === 1 || !mt) multiTap.current = { t0: performance.now(), max: n, moved: false, starts: new Map([[e.pointerId, { x: e.clientX, y: e.clientY }]]) }
        else {
          mt.max = Math.max(mt.max, n)
          mt.starts.set(e.pointerId, { x: e.clientX, y: e.clientY })
        }
      }

      const state = S()
      if (state.editingTextId) {
        // Tapping the canvas while editing text just finishes the edit.
        ;(document.activeElement as HTMLElement | null)?.blur?.()
        return
      }

      if (e.pointerType === 'touch' && touchPointers().length === 2) {
        cancelLongPress()
        startPinch()
        return
      }
      if (gesture.current.kind !== 'none') return
      cancelLongPress()
      {
        const tl = S().tool
        if (e.pointerType === 'touch' || (e.pointerType === 'pen' && (tl === 'select' || tl === 'lasso' || tl === 'hand'))) {
          const lp = {
            id: e.pointerId,
            cx: e.clientX,
            cy: e.clientY,
            type: e.pointerType,
            // on a busy device the finger may already be up with its event still queued:
            // wait one frame (queued input runs first) and only fire if this press is still active
            timer: setTimeout(() => requestAnimationFrame(() => longPress.current === lp && fireLongPress()), LONG_PRESS_MS),
          }
          longPress.current = lp
        }
      }

      // In quick-select, the Pencil going down away from the selection goes straight back to writing.
      if (returnTool.current && e.pointerType === 'pen' && state.tool === 'select') {
        const sc = toScreen(e.clientX, e.clientY)
        const hit = hitObject(sc)
        if (!(hit && state.selection.includes(hit.id)) && !onTransformer(sc) && !selectionContains(toWorld(e.clientX, e.clientY))) {
          const back = returnTool.current
          returnTool.current = null
          state.select([])
          state.setTool(back)
        }
      }

      const role = roleFor(e)
      if (role === 'ignore') return
      const screen = toScreen(e.clientX, e.clientY)
      const world = toWorld(e.clientX, e.clientY)
      const now = performance.now()

      if (role === 'pan') {
        gesture.current = { kind: 'pan', id: e.pointerId, sx: e.clientX, sy: e.clientY, px: st().x(), py: st().y(), moved: false, t0: now, samples: [{ x: e.clientX, y: e.clientY, t: now }] }
        capture(e.pointerId)
        return
      }

      const t = S().tool
      if (DRAW_TOOLS.has(t)) {
        const surface = surfaceAt(world)
        if (!surface) return
        const opts = state.toolOptions.ink[t as InkTool]
        const hasPressure = e.pointerType === 'pen' && propsRef.current.settings.pressure
        const local = { x: world.x - surface.x, y: world.y - surface.y }
        gesture.current = {
          kind: 'draw',
          id: e.pointerId,
          surface,
          points: [local.x, local.y, hasPressure ? e.pressure || 0.5 : 0.5],
          pressure: hasPressure,
          tool: t as InkTool,
          hold: { x: e.clientX, y: e.clientY, timer: null },
          shape: null,
          predicted: [],
          t0: performance.now(),
        }
        const layer = liveLayerRef.current!
        liveGroup.current = new Konva.Group({ x: surface.x, y: surface.y })
        if (isBounded(surface)) liveGroup.current.clip({ x: 0, y: 0, width: surface.width!, height: surface.height! })
        livePath.current = new Konva.Path({ name: 'live-ink', fill: propsRef.current.invert && t !== 'highlighter' ? invertColor(opts.color) : opts.color, opacity: INK_PRESETS[t as InkTool].opacity, perfectDrawEnabled: false, listening: false })
        liveGroup.current.add(livePath.current)
        layer.add(liveGroup.current)
        capture(e.pointerId)
        scheduleLiveStroke()
        return
      }
      if (t === 'laser') {
        gesture.current = { kind: 'laser', id: e.pointerId }
        capture(e.pointerId)
        laserAdd(world, true)
        return
      }
      if (t === 'eraser') {
        S().beginGesture()
        gesture.current = { kind: 'erase', id: e.pointerId, last: null }
        capture(e.pointerId)
        eraseAt(world)
        return
      }
      if (t === 'select' || t === 'lasso') {
        const hit = hitObject(screen)
        const sel = S().selection
        if (hit && (t === 'select' || sel.includes(hit.id))) {
          if (!hit.control && t === 'select') {
            const ids = groupOf(hit.id)
            if (e.shiftKey || e.metaKey) {
              S().select(sel.includes(hit.id) ? sel.filter((x) => !ids.includes(x)) : [...new Set([...sel, ...ids])])
            } else if (!sel.includes(hit.id)) S().select(ids)
          }
          gesture.current = { kind: 'konva', id: e.pointerId, sx: e.clientX, sy: e.clientY, moved: false, t0: now, hitId: hit.control ? null : hit.id }
          return
        }
        // Transformer handles (resize/rotate) belong to Konva.
        if (onTransformer(screen)) return
        // Drag anywhere inside the current selection to move it (Goodnotes/Notability style).
        if (sel.length) {
          if (selectionContains(world)) {
            const starts = new Map<string, Pt>()
            for (const id of sel) {
              const o = S().objects[id]
              if (o && !o.locked && o.type !== 'connector') starts.set(id, { x: o.x, y: o.y })
            }
            gesture.current = { kind: 'movesel', id: e.pointerId, start: world, starts, moved: false }
            capture(e.pointerId)
            return
          }
        }
        if (t === 'lasso') {
          gesture.current = { kind: 'lasso', id: e.pointerId, points: [world.x, world.y] }
          const lw = 1.5 / st().scaleX()
          lassoLine.current = new Konva.Line({ points: [world.x, world.y], stroke: '#0a84ff', strokeWidth: lw, dash: [6 * lw, 4 * lw], closed: true, fill: 'rgba(10,132,255,0.06)', listening: false })
          liveLayerRef.current!.add(lassoLine.current)
          capture(e.pointerId)
          return
        }
        if (e.pointerType === 'touch') {
          // Touch on empty canvas in select mode navigates.
          gesture.current = { kind: 'pan', id: e.pointerId, sx: e.clientX, sy: e.clientY, px: st().x(), py: st().y(), moved: false, t0: now, samples: [{ x: e.clientX, y: e.clientY, t: now }] }
          capture(e.pointerId)
          return
        }
        gesture.current = { kind: 'marquee', id: e.pointerId, start: world, cur: world, additive: e.shiftKey }
        capture(e.pointerId)
        return
      }
      if (t === 'shape') {
        const surface = surfaceAt(world)
        if (!surface) return
        gesture.current = { kind: 'shape', id: e.pointerId, surface, start: world, cur: world }
        capture(e.pointerId)
        return
      }
      if (t === 'text' || t === 'connector') {
        gesture.current = { kind: 'tap', id: e.pointerId, sx: e.clientX, sy: e.clientY, moved: false, t0: now }
        return
      }
    }

    const coalesced = (e: PointerEvent): PointerEvent[] => {
      const fn = (e as PointerEvent & { getCoalescedEvents?: () => PointerEvent[] }).getCoalescedEvents
      const list = fn ? fn.call(e) : []
      return list.length ? list : [e]
    }

    const onMove = (e: PointerEvent) => {
      // Pencil reported hovering (no contact) while a stroke is still open: the lift was missed — finish it
      if (e.pointerType === 'pen' && e.buttons === 0) {
        const g = gesture.current
        if ('id' in g && g.id === e.pointerId) return onUp(e)
      }
      if (pointers.current.has(e.pointerId)) pointers.current.set(e.pointerId, { x: e.clientX, y: e.clientY, type: e.pointerType })
      const mtp = multiTap.current?.starts.get(e.pointerId)
      if (mtp && Math.hypot(e.clientX - mtp.x, e.clientY - mtp.y) > 12) multiTap.current!.moved = true
      const lp = longPress.current
      if (lp && lp.id === e.pointerId && Math.hypot(e.clientX - lp.cx, e.clientY - lp.cy) > 8) cancelLongPress()
      const g = gesture.current
      if (g.kind === 'pinch') {
        const tps = touchPointers()
        if (tps.length < 2) return
        const [a, b] = tps
        const r = el.getBoundingClientRect()
        const d = Math.hypot(a.x - b.x, a.y - b.y)
        const c = { x: (a.x + b.x) / 2 - r.left, y: (a.y + b.y) / 2 - r.top }
        const s = clamp((g.s0 * d) / g.d0, MIN_SCALE, MAX_SCALE)
        const wx = (g.c0.x - g.p0.x) / g.s0
        const wy = (g.c0.y - g.p0.y) / g.s0
        applyViewport({ scale: s, x: c.x - wx * s, y: c.y - wy * s })
        return
      }
      if (e.pointerType === 'pen' && S().tool === 'eraser' && g.kind === 'none') {
        // Show eraser cursor while hovering with Pencil (supported iPads)
        showEraser(toWorld(e.clientX, e.clientY))
      }
      if (!('id' in g) || g.id !== e.pointerId) {
        if (e.pointerType === 'mouse' && S().tool === 'eraser' && g.kind === 'none') showEraser(toWorld(e.clientX, e.clientY))
        return
      }
      switch (g.kind) {
        case 'pan': {
          const dx = e.clientX - g.sx
          const dy = e.clientY - g.sy
          if (Math.hypot(dx, dy) > 3) g.moved = true
          const t = performance.now()
          g.samples.push({ x: e.clientX, y: e.clientY, t })
          while (g.samples.length > 2 && t - g.samples[0].t > 100) g.samples.shift()
          applyViewport({ scale: st().scaleX(), x: g.px + dx, y: g.py + dy })
          break
        }
        case 'draw': {
          if (g.shape) {
            // After a shape snapped in, keep adjusting a line's end point.
            if (g.shape.kind === 'line') {
              const w = toWorld(e.clientX, e.clientY)
              const end = snapPoint({ x: w.x - g.surface.x, y: w.y - g.surface.y }, shapeAnchors(g.surface.id), 16 / st().scaleX())
              g.shape = { kind: 'line', points: [g.shape.points[0], g.shape.points[1], end.x, end.y] }
              drawRecognized(g)
            }
            break
          }
          for (const ce of coalesced(e)) {
            // pressure 0 from a Pencil = it's leaving the glass (iPad): not part of the line —
            // using it would add a stray dot (it used to fall back to 0.5) at a drifted position
            if (g.pressure && !ce.pressure) continue
            const w = toWorld(ce.clientX, ce.clientY)
            const p = g.pressure ? ce.pressure : 0.5
            g.points.push(w.x - g.surface.x, w.y - g.surface.y, p)
          }
          g.predicted = []
          const pf = (e as PointerEvent & { getPredictedEvents?: () => PointerEvent[] }).getPredictedEvents
          const pred = typeof pf === 'function' ? pf.call(e) : []
          // use at most a couple of predicted samples: enough to hide latency, not enough to overshoot
          for (const pe of pred.slice(0, 2)) {
            const w = toWorld(pe.clientX, pe.clientY)
            g.predicted.push(w.x - g.surface.x, w.y - g.surface.y, g.points[g.points.length - 1])
          }
          // Hold-to-shape: restart the timer whenever the pen moves noticeably.
          if (Math.hypot(e.clientX - g.hold.x, e.clientY - g.hold.y) > 5) {
            g.hold.x = e.clientX
            g.hold.y = e.clientY
            if (g.hold.timer) clearTimeout(g.hold.timer)
            g.hold.timer = setTimeout(() => recognizeHeld(g), 550)
          }
          scheduleLiveStroke()
          break
        }
        case 'laser': {
          for (const ce of coalesced(e)) laserAdd(toWorld(ce.clientX, ce.clientY))
          break
        }
        case 'erase': {
          eraseAt(toWorld(e.clientX, e.clientY))
          break
        }
        case 'lasso': {
          const w = toWorld(e.clientX, e.clientY)
          g.points.push(w.x, w.y)
          lassoLine.current?.points(g.points)
          liveLayerRef.current?.batchDraw()
          break
        }
        case 'marquee': {
          g.cur = toWorld(e.clientX, e.clientY)
          const lw = 1 / st().scaleX()
          if (!marqueeRect.current) {
            marqueeRect.current = new Konva.Rect({ stroke: '#0a84ff', strokeWidth: lw, fill: 'rgba(10,132,255,0.08)', listening: false })
            liveLayerRef.current!.add(marqueeRect.current)
          }
          marqueeRect.current.setAttrs({
            x: Math.min(g.start.x, g.cur.x),
            y: Math.min(g.start.y, g.cur.y),
            width: Math.abs(g.cur.x - g.start.x),
            height: Math.abs(g.cur.y - g.start.y),
          })
          liveLayerRef.current?.batchDraw()
          break
        }
        case 'shape': {
          g.cur = toWorld(e.clientX, e.clientY)
          drawShapePreview(g)
          break
        }
        case 'konva':
        case 'tap': {
          if (Math.hypot(e.clientX - g.sx, e.clientY - g.sy) > 6) g.moved = true
          break
        }
        case 'movesel': {
          const w = toWorld(e.clientX, e.clientY)
          let dx = w.x - g.start.x
          let dy = w.y - g.start.y
          if (!g.moved && Math.hypot(dx, dy) * st().scaleX() < 4) break
          g.moved = true
          if (settings.snapToGrid) {
            const first = g.starts.values().next().value as Pt
            dx = snap(first.x + dx, GRID) - first.x
            dy = snap(first.y + dy, GRID) - first.y
          }
          for (const [id, p0] of g.starts) st().findOne('#' + id)?.position({ x: p0.x + dx, y: p0.y + dy })
          trRef.current?.forceUpdate()
          st().batchDraw()
          break
        }
      }
    }

    /** When the last finger lifts: a quick, still 2- or 3-finger tap undoes / redoes. */
    const endMultiTap = (e: PointerEvent) => {
      const mt = multiTap.current
      if (!mt || e.pointerType !== 'touch' || !mt.starts.has(e.pointerId)) return
      if (e.type === 'pointercancel') mt.moved = true
      if (touchPointers().length > 0) return
      multiTap.current = null
      if (mt.max < 2 || mt.moved || performance.now() - mt.t0 > 400) return
      const st0 = S()
      if (mt.max === 2) {
        if (!st0.undoStack.length) return
        st0.undo()
        toast('Undo', 'info', { key: 'undo-redo', duration: 1500 })
      } else {
        if (!st0.redoStack.length) return
        st0.redo()
        toast('Redo', 'info', { key: 'undo-redo', duration: 1500 })
      }
    }

    const onUp = (e: PointerEvent) => {
      pointers.current.delete(e.pointerId)
      endMultiTap(e)
      if (longPress.current?.id === e.pointerId) cancelLongPress()
      if (e.pointerType === 'pen') penActive.current = false
      const g = gesture.current
      if (g.kind === 'pinch') {
        if (touchPointers().length < 2) gesture.current = { kind: 'none' }
        return
      }
      if (!('id' in g) || g.id !== e.pointerId) return
      const cancelled = e.type === 'pointercancel'
      gesture.current = { kind: 'none' }
      release(e.pointerId)
      const world = toWorld(e.clientX, e.clientY)
      const screen = toScreen(e.clientX, e.clientY)

      switch (g.kind) {
        case 'pan': {
          if (!g.moved && !cancelled && performance.now() - g.t0 < 400) {
            if (!handleNavTap(world, screen)) quickSelect(screen)
          }
          else if (g.moved && !cancelled) startMomentum(g.samples)
          break
        }
        case 'draw': {
          if (rafDraw.current) cancelAnimationFrame(rafDraw.current)
          rafDraw.current = null
          if (g.hold.timer) clearTimeout(g.hold.timer)
          if (g.shape) commitRecognized(g)
          else finishStroke(g)
          break
        }
        case 'laser':
          laserDown.current = false
          laserLast.current = performance.now()
          break
        case 'erase':
          S().endGesture()
          clearLive()
          break
        case 'lasso':
          finishLasso(g.points)
          clearLive()
          break
        case 'marquee': {
          const r = {
            x: Math.min(g.start.x, g.cur.x),
            y: Math.min(g.start.y, g.cur.y),
            width: Math.abs(g.cur.x - g.start.x),
            height: Math.abs(g.cur.y - g.start.y),
          }
          clearLive()
          if (r.width * st().scaleX() < 4 && r.height * st().scaleX() < 4) {
            if (!cancelled && !handleNavTap(world, screen) && !g.additive) S().select([])
            break
          }
          const ids = Object.values(S().objects)
            .filter((o) => {
              const b = worldBounds(o)
              return b && rectsIntersect(b, r)
            })
            .map((o) => o.id)
          S().select(g.additive ? [...new Set([...S().selection, ...ids])] : ids)
          if (!g.additive) S().setCaptureArea([r.x, r.y, r.x + r.width, r.y, r.x + r.width, r.y + r.height, r.x, r.y + r.height])
          break
        }
        case 'shape':
          clearLive()
          if (!cancelled) finishShape(g)
          break
        case 'konva': {
          if (!g.moved && !cancelled) {
            if (g.hitId) {
              const lt = lastTap.current
              const t = performance.now()
              if (lt && lt.id === g.hitId && t - lt.t < 380) {
                lastTap.current = null
                const o = S().objects[g.hitId]
                if (o) onDoubleTap(o)
              } else lastTap.current = { id: g.hitId, t }
            } else handleNavTap(world, screen)
          }
          break
        }
        case 'movesel': {
          if (!g.moved) break
          const objs = S().objects
          const updates: CanvasObject[] = []
          for (const id of g.starts.keys()) {
            const n = st().findOne('#' + id)
            const o = objs[id]
            if (n && o) updates.push({ ...o, x: n.x(), y: n.y() } as CanvasObject)
          }
          S().commit(updates)
          break
        }
        case 'tap': {
          if (g.moved || cancelled) break
          if (S().tool === 'text') handleTextTap(world, screen)
          else handleConnectorTap(screen)
          break
        }
      }
    }

    /* ----------------------------- Tool ops ------------------------------ */

    const renderLiveStroke = () => {
      const g = gesture.current
      if (g.kind !== 'draw' || !livePath.current || g.shape) return
      const opts = S().toolOptions.ink[g.tool]
      const raw = g.predicted.length ? g.points.concat(g.predicted) : g.points
      // (the live line isn't evened out at the end: the Pencil is still down)
      const pts = raw.length === 3 ? [...raw, raw[0] + 0.1, raw[1], raw[2]] : smoothInk(raw, inkStep(opts.size), 0.6 / st().scaleX())
      // last = true: the line reaches exactly to the Pencil tip (no trailing gap)
      const d = outlineToSvgPath(strokeOutline(pts, { tool: g.tool, size: opts.size, pressure: g.pressure }, true))
      if (g.tool === 'pencil') {
        // graphite grain + pressure shading while writing, same as the saved stroke
        const color = livePath.current.fill() as string
        const outline = new Path2D(d)
        livePath.current.sceneFunc((ctx) => drawPencil(ctx._context, outline, pts, opts.size, g.pressure, color))
      }
      livePath.current.data(d)
      lastLiveDraw.current = performance.now()
      // draw now rather than on the next frame: one frame less between Pencil and ink
      liveLayerRef.current?.draw()
    }
    const scheduleLiveStroke = () => {
      if (performance.now() - lastLiveDraw.current > 6) {
        if (rafDraw.current !== null) cancelAnimationFrame(rafDraw.current)
        rafDraw.current = null
        renderLiveStroke()
        return
      }
      if (rafDraw.current !== null) return
      rafDraw.current = requestAnimationFrame(() => {
        rafDraw.current = null
        renderLiveStroke()
      })
    }

    /** Anchor points of shapes on a surface, for connecting line ends. */
    const shapeAnchors = (surfaceId: string) => snapAnchors(Object.values(S().objects).filter((o) => o.ownerId === surfaceId))

    const recognizeHeld = (g: Extract<Gesture, { kind: 'draw' }>) => {
      if (gesture.current !== g || g.shape) return
      const rec = recognizeShape(g.points)
      if (!rec) return
      if (rec.kind === 'line') {
        const anchors = shapeAnchors(g.surface.id)
        const tol = 16 / st().scaleX()
        const a = snapPoint({ x: rec.points[0], y: rec.points[1] }, anchors, tol)
        const b = snapPoint({ x: rec.points[2], y: rec.points[3] }, anchors, tol)
        g.shape = { kind: 'line', points: [a.x, a.y, b.x, b.y] }
      } else g.shape = rec
      drawRecognized(g)
    }

    const drawRecognized = (g: Extract<Gesture, { kind: 'draw' }>) => {
      const shp = g.shape
      if (!shp || !liveGroup.current) return
      const opts = S().toolOptions.ink[g.tool]
      livePath.current?.data('')
      shapePreview.current?.destroy()
      const hl = g.tool === 'highlighter'
      shapePreview.current = new Konva.Shape({
        listening: false,
        stroke: opts.color,
        strokeWidth: Math.max(1, opts.size),
        opacity: hl ? INK_PRESETS.highlighter.opacity : 1,
        lineCap: hl ? 'butt' : 'round',
        lineJoin: 'round',
        sceneFunc: (ctx, node) => {
          ctx.beginPath()
          if (shp.kind === 'line') {
            ctx.moveTo(shp.points[0], shp.points[1])
            ctx.lineTo(shp.points[2], shp.points[3])
          } else if (shp.kind === 'rect') roundRectPath(ctx, shp.x, shp.y, shp.width, shp.height, S().toolOptions.shape.radius ?? 6)
          else if (shp.kind === 'ellipse') ctx.ellipse(shp.x + shp.width / 2, shp.y + shp.height / 2, shp.width / 2, shp.height / 2, 0, 0, Math.PI * 2)
          else if (shp.kind === 'polygon') {
            const pts = shp.points
            ctx.moveTo(pts[0], pts[1])
            for (let i = 2; i < pts.length; i += 2) ctx.lineTo(pts[i], pts[i + 1])
            ctx.closePath()
          }
          ctx.strokeShape(node)
        },
      })
      liveGroup.current.add(shapePreview.current)
      liveLayerRef.current?.batchDraw()
    }

    const commitRecognized = (g: Extract<Gesture, { kind: 'draw' }>) => {
      const shp = g.shape!
      const opts = S().toolOptions.ink[g.tool]
      // highlighter shapes stay see-through so the text underneath remains readable
      const base = { stroke: opts.color, fill: '', strokeWidth: Math.max(1, opts.size), ...(g.tool === 'highlighter' ? { opacity: INK_PRESETS.highlighter.opacity } : {}) }
      const z = S().nextZ(g.surface.id)
      let obj: CanvasObject
      if (shp.kind === 'line' || shp.kind === 'polygon') {
        const pts = shp.points
        const xs = pts.filter((_, i) => i % 2 === 0)
        const ys = pts.filter((_, i) => i % 2 === 1)
        const x = Math.min(...xs)
        const y = Math.min(...ys)
        obj = makeObject('shape', g.surface.id, z, { x, y, width: Math.max(2, Math.max(...xs) - x), height: Math.max(2, Math.max(...ys) - y) }, {
          ...base,
          kind: shp.kind,
          points: pts.map((v, i) => (i % 2 === 0 ? v - x : v - y)),
        })
      } else obj = makeObject('shape', g.surface.id, z, { x: shp.x, y: shp.y, width: Math.max(2, shp.width), height: Math.max(2, shp.height) }, { ...base, kind: shp.kind, ...(shp.kind === 'rect' ? { radius: S().toolOptions.shape.radius ?? 6 } : {}) })
      S().commit([obj])
      retireLive(obj.id)
    }

    const finishStroke = (g: Extract<Gesture, { kind: 'draw' }>) => {
      const opts = S().toolOptions.ink[g.tool]
      const scale = st().scaleX()
      const now = performance.now()
      // Apple Pencil bounce: writing fast, the tip can spring back onto the glass for an instant
      // right after lifting — a tiny extra "stroke" that shows up as a dot at the end of a letter.
      // Ignore a blip that starts within ~90 ms and a few px of where the last stroke ended.
      if (g.pressure) {
        let len = 0
        for (let i = 3; i < g.points.length; i += 3) len += Math.hypot(g.points[i] - g.points[i - 3], g.points[i + 1] - g.points[i - 2])
        const prev = lastInk.current
        const near = prev && prev.surface === g.surface.id && Math.hypot(g.points[0] - prev.x, g.points[1] - prev.y) * scale < 6
        if (near && g.t0 - prev!.t < 90 && now - g.t0 < 90 && len * scale < 3.5) {
          clearLive()
          return
        }
        lastInk.current = { surface: g.surface.id, x: g.points[g.points.length - 3], y: g.points[g.points.length - 2], t: now }
      }
      // highlighter: a roughly straight swipe becomes a clean straight line (no holding needed)
      const straight = g.tool === 'highlighter' && S().toolOptions.highlighterStraight ? straightenStroke(g.points, scale) : null
      const pts = straight ?? smoothInk(g.pressure ? steadyLiftOff(g.points) : g.points, inkStep(opts.size), 0.6 / st().scaleX())
      const geom = strokeGeometry(pts, {
        tool: g.tool,
        color: opts.color,
        size: opts.size,
        opacity: INK_PRESETS[g.tool].opacity,
        pressure: g.pressure,
      })
      const obj = makeObject('stroke', g.surface.id, S().nextZ(g.surface.id), geom, geom.data)
      S().commit([obj])
      // Remove the live path only after the committed stroke is in the scene (no flicker).
      retireLive(obj.id)
    }

    const showEraser = (w: Pt) => {
      const r = S().toolOptions.eraser.size / 2 / st().scaleX()
      if (!eraserCursor.current) {
        eraserCursor.current = new Konva.Circle({ stroke: 'rgba(120,120,128,0.9)', fill: 'rgba(255,255,255,0.25)', listening: false })
        liveLayerRef.current!.add(eraserCursor.current)
      }
      eraserCursor.current.setAttrs({ x: w.x, y: w.y, radius: r, strokeWidth: 1 / st().scaleX() })
      liveLayerRef.current?.batchDraw()
    }

    const eraseAt = (w: Pt) => {
      const g = gesture.current
      if (g.kind !== 'erase') return
      showEraser(w)
      const r = S().toolOptions.eraser.size / 2 / st().scaleX()
      const mode = S().toolOptions.eraser.mode
      // Interpolate between samples so quick swipes don't skip strokes.
      const samples: Pt[] = []
      if (g.last) {
        const d = Math.hypot(w.x - g.last.x, w.y - g.last.y)
        const n = Math.max(1, Math.ceil(d / (r * 0.6)))
        for (let i = 1; i <= n; i++) samples.push({ x: g.last.x + ((w.x - g.last.x) * i) / n, y: g.last.y + ((w.y - g.last.y) * i) / n })
      } else samples.push(w)
      g.last = w
      const changes: Array<CanvasObject | { id: string; delete: true }> = []
      let objs = S().objects
      for (const p of samples) {
        for (const o of Object.values(objs)) {
          if (o.locked) continue
          if (o.type === 'shape') {
            // Shapes are erased whole (in both eraser modes), plus any connectors attached to them.
            const s = surfaceMap.get(o.ownerId)
            if (s && shapeHit(o, { x: p.x - s.x, y: p.y - s.y }, r)) {
              changes.push({ id: o.id, delete: true })
              for (const c of Object.values(objs)) if (c.type === 'connector' && (c.data.fromId === o.id || c.data.toId === o.id)) changes.push({ id: c.id, delete: true })
            }
            continue
          }
          if (o.type !== 'stroke') continue
          const s = surfaceMap.get(o.ownerId)
          if (!s) continue
          const local = { x: p.x - s.x, y: p.y - s.y }
          if (mode === 'stroke') {
            if (strokeHit(o, local, r)) changes.push({ id: o.id, delete: true })
          } else {
            const runs = splitStroke(o, local, r)
            if (!runs) continue
            changes.push({ id: o.id, delete: true })
            for (const run of runs) {
              // runs are in the stroke's local (unrotated) frame: re-normalise and
              // rotate the new origin back into surface space.
              const geom = strokeGeometry(run, { ...o.data })
              const origin = rotatePt({ x: o.x + geom.x, y: o.y + geom.y }, { x: o.x, y: o.y }, o.rotation)
              changes.push({
                ...o,
                id: newId(),
                x: origin.x,
                y: origin.y,
                width: geom.width,
                height: geom.height,
                data: geom.data,
              } as CanvasObject)
            }
          }
        }
        if (changes.length) {
          S().live(changes)
          changes.length = 0
          objs = S().objects
        }
      }
    }

    const finishLasso = (pts: number[]) => {
      if (pts.length < 6) {
        S().select([])
        return
      }
      const poly: Pt[] = []
      for (let i = 0; i < pts.length; i += 2) poly.push({ x: pts[i], y: pts[i + 1] })
      const ids: string[] = []
      for (const o of Object.values(S().objects)) {
        if (o.type === 'connector') continue
        const s = surfaceMap.get(o.ownerId)
        if (!s) continue
        if (o.type === 'stroke') {
          // inside if most of its points are inside
          const p = o.data.points
          let inside = 0
          let total = 0
          for (let i = 0; i < p.length; i += 9) {
            total++
            if (pointInPolygon({ x: o.x + p[i] + s.x, y: o.y + p[i + 1] + s.y }, poly)) inside++
          }
          if (total && inside / total >= 0.5) ids.push(o.id)
        } else {
          const b = worldBounds(o)!
          if (pointInPolygon({ x: b.x + b.width / 2, y: b.y + b.height / 2 }, poly)) ids.push(o.id)
        }
      }
      const withGroups = new Set<string>()
      ids.forEach((id) => groupOf(id).forEach((x) => withGroups.add(x)))
      S().select([...withGroups])
      S().setCaptureArea(pts.slice()) // Screenshot can use the circled area, even with nothing selected
    }

    const drawShapePreview = (g: Extract<Gesture, { kind: 'shape' }>) => {
      const o = S().toolOptions.shape
      const lw = o.strokeWidth
      if (!shapePreview.current) {
        shapePreview.current = new Konva.Shape({ listening: false, stroke: o.stroke, strokeWidth: lw, fill: o.fill || undefined })
        liveLayerRef.current!.add(shapePreview.current)
      }
      const a = g.start
      const b = g.cur
      shapePreview.current.sceneFunc((ctx, shape) => {
        ctx.beginPath()
        if (o.kind === 'rect') roundRectPath(ctx, Math.min(a.x, b.x), Math.min(a.y, b.y), Math.abs(b.x - a.x), Math.abs(b.y - a.y), o.radius ?? 6)
        else if (o.kind === 'ellipse')
          ctx.ellipse((a.x + b.x) / 2, (a.y + b.y) / 2, Math.abs(b.x - a.x) / 2, Math.abs(b.y - a.y) / 2, 0, 0, Math.PI * 2)
        else {
          ctx.moveTo(a.x, a.y)
          ctx.lineTo(b.x, b.y)
        }
        ctx.fillStrokeShape(shape)
      })
      liveLayerRef.current?.batchDraw()
    }

    const finishShape = (g: Extract<Gesture, { kind: 'shape' }>) => {
      const o = S().toolOptions.shape
      const s = g.surface
      let a = { x: g.start.x - s.x, y: g.start.y - s.y }
      let b = { x: g.cur.x - s.x, y: g.cur.y - s.y }
      const tiny = Math.hypot(b.x - a.x, b.y - a.y) * st().scaleX() < 8
      if (tiny) {
        b = { x: a.x + (o.kind === 'line' || o.kind === 'arrow' ? 160 : 160), y: a.y + (o.kind === 'line' || o.kind === 'arrow' ? 0 : 110) }
      }
      if (settings.snapToGrid) {
        a = { x: snap(a.x, GRID), y: snap(a.y, GRID) }
        b = { x: snap(b.x, GRID), y: snap(b.y, GRID) }
      }
      const x = Math.min(a.x, b.x)
      const y = Math.min(a.y, b.y)
      const width = Math.max(2, Math.abs(b.x - a.x))
      const height = Math.max(2, Math.abs(b.y - a.y))
      const isLine = o.kind === 'line' || o.kind === 'arrow'
      const obj = makeObject('shape', s.id, S().nextZ(s.id), { x, y, width, height }, {
        kind: o.kind,
        stroke: o.stroke,
        fill: isLine ? '' : o.fill,
        strokeWidth: o.strokeWidth,
        points: isLine ? [a.x - x, a.y - y, b.x - x, b.y - y] : undefined,
        ...(o.kind === 'rect' ? { radius: o.radius ?? 6 } : {}),
      })
      S().commit([obj])
    }

    const handleTextTap = (world: Pt, screen: Pt) => {
      const hit = hitObject(screen)
      if (hit) {
        const o = S().objects[hit.id]
        if (o?.type === 'text' && !o.locked) {
          S().select([o.id])
          S().setEditingText(o.id)
          return
        }
      }
      const surface = surfaceAt(world)
      if (!surface) return
      const t = S().toolOptions.text
      const data = textDefaults(t.variant, t.color, t.fontSize, t.font)
      if (t.variant === 'checklist') data.items = [{ id: newId(), text: '', done: false }]
      const width = DEFAULT_TEXT_WIDTH[t.variant]
      const obj = makeObject('text', surface.id, S().nextZ(surface.id), { x: world.x - surface.x, y: world.y - surface.y - data.fontSize * 0.7, width, height: measureTextHeight(data, width) }, data)
      S().commit([obj])
      S().select([obj.id])
      S().setEditingText(obj.id)
    }

    const handleConnectorTap = (screen: Pt) => {
      const hit = hitObject(screen)
      const from = S().connectFrom
      if (!hit) {
        S().setConnectFrom(null)
        return
      }
      const target = S().objects[hit.id]
      if (!target || target.type === 'connector') return
      if (!from) {
        S().setConnectFrom(hit.id)
        return
      }
      if (from === hit.id) return
      const a = S().objects[from]
      if (!a || a.ownerId !== target.ownerId) {
        S().setConnectFrom(hit.id)
        return
      }
      const obj = makeObject('connector', a.ownerId, S().nextZ(a.ownerId), { x: 0, y: 0, width: 0, height: 0 }, {
        fromId: from,
        toId: hit.id,
        color: S().toolOptions.shape.stroke,
        arrow: true,
      })
      S().commit([obj])
      S().setConnectFrom(null)
    }

    /** A navigation tap (pan tool / finger in nav mode / select on empty): links, widgets. */
    /** During recording playback, a tap on ink written in that recording jumps the audio there. */
    const playbackTap = (world: Pt): boolean => {
      const pb = propsRef.current.playback
      const fn = propsRef.current.onPlaybackTap
      if (!pb || !fn) return false
      const surf = surfaceAt(world)
      if (!surf) return false
      const p = { x: world.x - surf.x, y: world.y - surf.y }
      const r = 10 / st().scaleX()
      const hit = Object.values(S().objects)
        .filter((o) => o.ownerId === surf.id)
        .filter((o) => {
          const c = Date.parse(o.createdAt)
          return c >= pb.from && c <= pb.to
        })
        .sort((a, b) => b.z - a.z)
        .find((o) => (o.type === 'stroke' ? strokeHit(o, p, r) : o.type === 'shape' ? shapeHit(o, p, r) : (() => {
          const q = toObjectLocal(o, p)
          return q.x >= 0 && q.y >= 0 && q.x <= o.width && q.y <= o.height
        })()))
      return hit ? fn(hit) : false
    }

    const handleNavTap = (world: Pt, screen: Pt): boolean => {
      if (playbackTap(world)) return true
      const ht = hitObject(screen)
      const ho = ht ? S().objects[ht.id] : undefined
      if (ho?.type === 'comment' && propsRef.current.onOpenComment) {
        propsRef.current.onOpenComment(ho)
        return true
      }
      if (ho?.link && (ho.link.url || ho.link.pageId) && propsRef.current.onOpenLink) {
        propsRef.current.onOpenLink(ho)
        return true
      }
      const s = surfaceAt(world)
      if (s && propsRef.current.onSurfaceTap?.(s, { x: world.x - s.x, y: world.y - s.y })) return true
      // Finger taps on widget controls in navigation mode
      const st0 = st()
      const shape = st0.getIntersection(screen)
      if (shape) {
        let n: Konva.Node | null = shape
        while (n && n !== st0) {
          if (n.eventListeners?.tap?.length && S().tool !== 'select') {
            tapGate.forced = true
            try {
              n.fire('tap', {}, false)
            } finally {
              tapGate.forced = false
            }
            return true
          }
          if (n.name() === 'obj') break
          n = n.getParent()
        }
      }
      return false
    }

    const onDoubleTap = (o: CanvasObject) => {
      if (o.type === 'text' && !o.locked) {
        S().select([o.id])
        S().setEditingText(o.id)
        return
      }
      propsRef.current.onDoubleTapObject?.(o)
    }

    /* ------------------------- Wheel & keyboard --------------------------- */

    const onWheel = (e: WheelEvent) => {
      e.preventDefault()
      const screen = toScreen(e.clientX, e.clientY)
      if (e.ctrlKey || e.metaKey) {
        zoomAround(Math.exp(-clamp(e.deltaY, -60, 60) * 0.01), screen)
      } else {
        const k = e.deltaMode === 1 ? 16 : 1
        const dx = e.shiftKey && !e.deltaX ? e.deltaY : e.deltaX
        const dy = e.shiftKey && !e.deltaX ? 0 : e.deltaY
        applyViewport({ scale: st().scaleX(), x: st().x() - dx * k, y: st().y() - dy * k })
      }
    }

    // Desktop Safari trackpad pinch arrives as gesture events.
    let gScale = 1
    const onGestureStart = (e: Event) => {
      e.preventDefault()
      gScale = 1
    }
    const onGestureChange = (e: Event) => {
      e.preventDefault()
      if (touchPointers().length >= 2) return // iPad: pinch handled by pointer events
      const ge = e as Event & { scale: number; clientX: number; clientY: number }
      zoomAround(ge.scale / gScale, toScreen(ge.clientX, ge.clientY))
      gScale = ge.scale
    }

    const onLeave = () => {
      if (gesture.current.kind === 'none' && eraserCursor.current) clearLive()
    }

    const onWindowUp = (e: PointerEvent) => {
      // A pointer released outside the canvas (e.g. over the toolbar) must not leave
      // "pen is down" or a phantom finger behind — that would block scrolling.
      if (e.pointerType === 'pen') penActive.current = false
      const g = gesture.current
      if (!('id' in g) || g.id !== e.pointerId) pointers.current.delete(e.pointerId)
      if (g.kind === 'pinch' && touchPointers().length < 2) gesture.current = { kind: 'none' }
      // iPadOS sometimes delivers the lift somewhere else (toolbar, a pet, the page behind) or after
      // the canvas lost its pointer capture. If the canvas didn't handle it, finish the stroke here,
      // otherwise the ink would stay frozen on screen until the next stroke.
      if ('id' in g && g.id === e.pointerId) {
        setTimeout(() => {
          const cur = gesture.current
          if ('id' in cur && cur.id === e.pointerId) onUp(e)
        }, 0)
      }
    }
    window.addEventListener('pointerup', onWindowUp, true)
    window.addEventListener('pointercancel', onWindowUp, true)
    el.addEventListener('pointerdown', onDown)
    el.addEventListener('contextmenu', onContextMenu)
    el.addEventListener('pointermove', onMove)
    el.addEventListener('pointerup', onUp)
    el.addEventListener('pointercancel', onUp)
    el.addEventListener('pointerleave', onLeave)
    el.addEventListener('wheel', onWheel, { passive: false })
    el.addEventListener('gesturestart', onGestureStart)
    el.addEventListener('gesturechange', onGestureChange)
    const preventTouch = (e: TouchEvent) => {
      if (e.target instanceof HTMLCanvasElement) e.preventDefault()
    }
    el.addEventListener('touchstart', preventTouch, { passive: false })
    el.addEventListener('touchmove', preventTouch, { passive: false })
    return () => {
      window.removeEventListener('pointerup', onWindowUp, true)
      window.removeEventListener('pointercancel', onWindowUp, true)
      stopMomentum()
      el.removeEventListener('pointerdown', onDown)
      el.removeEventListener('contextmenu', onContextMenu)
      el.removeEventListener('pointermove', onMove)
      cancelLongPress()
      el.removeEventListener('pointerup', onUp)
      el.removeEventListener('pointercancel', onUp)
      el.removeEventListener('pointerleave', onLeave)
      el.removeEventListener('wheel', onWheel)
      el.removeEventListener('gesturestart', onGestureStart)
      el.removeEventListener('gesturechange', onGestureChange)
      el.removeEventListener('touchstart', preventTouch)
      el.removeEventListener('touchmove', preventTouch)
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [store, surfaceMap, worldBounds, applyViewport, zoomAround, syncView, toWorld, toScreen, surfaceAt, hitObject, groupOf, settings.snapToGrid])

  // Space-to-pan on desktop
  useEffect(() => {
    const down = (e: KeyboardEvent) => {
      if (e.code === 'Space' && !(e.target as HTMLElement).closest('input,textarea,[contenteditable]')) {
        spaceDown.current = true
        if (containerRef.current) containerRef.current.style.cursor = 'grab'
      }
    }
    const up = (e: KeyboardEvent) => {
      if (e.code === 'Space') {
        spaceDown.current = false
        if (containerRef.current) containerRef.current.style.cursor = ''
      }
    }
    window.addEventListener('keydown', down)
    window.addEventListener('keyup', up)
    return () => {
      window.removeEventListener('keydown', down)
      window.removeEventListener('keyup', up)
    }
  }, [])

  // Clear live overlays when the tool changes
  useEffect(() => {
    clearLive()
  }, [tool])

  /* -------------------------------- Drop --------------------------------- */

  useEffect(() => {
    const el = containerRef.current
    if (!el) return
    const over = (e: DragEvent) => {
      if (e.dataTransfer?.types.includes('Files')) e.preventDefault()
    }
    const drop = (e: DragEvent) => {
      const files = [...(e.dataTransfer?.files ?? [])]
      if (!files.length) return
      e.preventDefault()
      propsRef.current.onObjectsDropped?.(files, toWorld(e.clientX, e.clientY))
    }
    el.addEventListener('dragover', over)
    el.addEventListener('drop', drop)
    return () => {
      el.removeEventListener('dragover', over)
      el.removeEventListener('drop', drop)
    }
  }, [toWorld])

  /* ------------------------------ Imperative ----------------------------- */

  const contentBounds = useCallback((): R | null => {
    if (kind === 'document') return unionRects(surfaces.filter(isBounded).map((s) => ({ x: s.x, y: s.y, width: s.width!, height: s.height! })))
    const rects = Object.values(store.getState().objects)
      .map((o) => worldBounds(o))
      .filter((r): r is R => !!r)
    return unionRects(rects)
  }, [kind, surfaces, store, worldBounds])

  const fitRect = useCallback(
    (r: R, pad = 40, maxScale = 2) => {
      const el = containerRef.current
      const size = { width: el?.clientWidth ?? 0, height: el?.clientHeight ?? 0 }
      if (!size.width) return
      const ins = propsRef.current.insets ?? { top: 0, left: 0, right: 0, bottom: 0 }
      const w = Math.max(100, size.width - ins.left - ins.right - pad * 2)
      const h = Math.max(100, size.height - ins.top - ins.bottom - pad * 2)
      const s = clamp(Math.min(w / Math.max(1, r.width), h / Math.max(1, r.height)), MIN_SCALE, maxScale)
      const cx = ins.left + pad + w / 2
      const cy = ins.top + pad + h / 2
      applyViewport({ scale: s, x: cx - (r.x + r.width / 2) * s, y: cy - (r.y + r.height / 2) * s })
    },
    [size, applyViewport],
  )

  const fitSurface = useCallback(
    (s: Surface, mode: 'fit-page' | 'fit-width' | 'top', animate = false) => {
      const el = containerRef.current
      const size = { width: el?.clientWidth ?? 0, height: el?.clientHeight ?? 0 }
      if (!isBounded(s) || !size.width || !stageRef.current) return
      const st = stageRef.current
      const ins = propsRef.current.insets ?? { top: 16, left: 0, right: 0, bottom: 0 }
      const availW = Math.max(100, size.width - ins.left - ins.right - 32)
      const availH = Math.max(100, size.height - ins.top - ins.bottom - 16)
      const scale =
        mode === 'top' ? st.scaleX() : mode === 'fit-width' ? clamp(availW / s.width!, MIN_SCALE, 3) : clamp(Math.min(availW / s.width!, availH / s.height!), MIN_SCALE, 3)
      const cx = ins.left + 16 + availW / 2
      const v = { scale, x: cx - (s.x + s.width! / 2) * scale, y: ins.top - s.y * scale }
      if (animate) glideTo(v)
      else {
        stopGlide()
        applyViewport(v)
      }
    },
    [size, applyViewport, glideTo, stopGlide],
  )

  useImperativeHandle(
    ref,
    () => ({
      zoomToFit: () => {
        if (kind === 'document') {
          const st = stageRef.current!
          const w = { x: (size.width / 2 - st.x()) / st.scaleX(), y: (size.height / 2 - st.y()) / st.scaleX() }
          let best: Surface | null = null
          let bd = Infinity
          for (const s of propsRef.current.surfaces) {
            const d = Math.abs(s.y + s.height! / 2 - w.y)
            if (d < bd) {
              bd = d
              best = s
            }
          }
          if (best) fitSurface(best, 'fit-page')
          return
        }
        const r = contentBounds()
        if (r) fitRect(r)
        else applyViewport({ scale: 1, x: size.width / 2, y: size.height / 2 })
      },
      zoomToSelection: () => {
        const rects = store
          .getState()
          .selection.map((id) => store.getState().objects[id])
          .filter(Boolean)
          .map((o) => worldBounds(o!))
          .filter((r): r is R => !!r)
        const r = unionRects(rects)
        if (r) fitRect(r, 80, 4)
      },
      zoomTo: (scale) => zoomAround(scale / (stageRef.current?.scaleX() ?? 1), { x: size.width / 2, y: size.height / 2 }),
      zoomBy: (f) => zoomAround(f, { x: size.width / 2, y: size.height / 2 }),
      showSurface: (id, mode = 'fit-page', animate = false) => {
        const s = propsRef.current.surfaces.find((x) => x.id === id)
        if (s) fitSurface(s, mode, animate)
      },
      center: () => {
        const st = stageRef.current!
        const w = { x: (size.width / 2 - st.x()) / st.scaleX(), y: (size.height / 2 - st.y()) / st.scaleX() }
        let surface = surfaceAt(w)
        if (!surface && kind === 'document') {
          // nearest page
          let best: { s: Surface; d: number } | null = null
          for (const s of propsRef.current.surfaces) {
            const d = Math.abs(s.y + s.height! / 2 - w.y)
            if (!best || d < best.d) best = { s, d }
          }
          surface = best?.s ?? null
        }
        return { world: w, surface }
      },
      stage: () => stageRef.current,
      container: () => containerRef.current,
      getViewport: () => {
        const st = stageRef.current
        return st ? { x: st.x(), y: st.y(), scale: st.scaleX() } : view
      },
      setViewport: applyViewport,
      capture: async (poly, shape) => {
        const st = stageRef.current
        if (!st || poly.length < 6) return null
        const s = st.scaleX()
        const scr: number[] = poly.map((v, i) => (i % 2 ? v * s + st.y() : v * s + st.x()))
        const xs = scr.filter((_, i) => i % 2 === 0)
        const ys = scr.filter((_, i) => i % 2 === 1)
        const x0 = Math.max(0, Math.floor(Math.min(...xs)))
        const y0 = Math.max(0, Math.floor(Math.min(...ys)))
        const x1 = Math.min(st.width(), Math.ceil(Math.max(...xs)))
        const y1 = Math.min(st.height(), Math.ceil(Math.max(...ys)))
        const w = x1 - x0
        const h = y1 - y0
        if (w < 4 || h < 4) return null
        // sharp: at least 2 px per screen px, at most 4096 px a side
        const ratio = Math.min(Math.max(2, window.devicePixelRatio || 1), 4096 / w, 4096 / h)
        // leave out selection handles, the lasso outline and other overlays
        const layers = st.getLayers()
        const hide = layers.filter((l) => l !== bgLayerRef.current && l !== contentLayerRef.current && l.visible())
        hide.forEach((l) => l.visible(false))
        let shot: HTMLCanvasElement
        try {
          shot = st.toCanvas({ x: x0, y: y0, width: w, height: h, pixelRatio: ratio })
        } finally {
          hide.forEach((l) => l.visible(true))
          st.batchDraw()
        }
        const out = document.createElement('canvas')
        out.width = shot.width
        out.height = shot.height
        const c = out.getContext('2d')!
        if (shape === 'lasso') {
          c.beginPath()
          for (let i = 0; i < scr.length; i += 2) (i ? c.lineTo : c.moveTo).call(c, (scr[i] - x0) * ratio, (scr[i + 1] - y0) * ratio)
          c.closePath()
          c.clip()
        }
        // paper underneath (the gap between pages is see-through otherwise)
        const pb = paperStyle(propsRef.current.background.color, false).bg
        c.fillStyle = pb && pb !== 'transparent' ? pb : '#ffffff'
        c.fillRect(0, 0, out.width, out.height)
        c.drawImage(shot, 0, 0)
        const blob = await new Promise<Blob | null>((res) => out.toBlob(res, 'image/png'))
        if (!blob) return null
        return { blob, bounds: { x: (x0 - st.x()) / s, y: (y0 - st.y()) / s, width: w / s, height: h / s } }
      },
    }),
    [contentBounds, fitRect, fitSurface, applyViewport, zoomAround, size, store, worldBounds, surfaceAt, kind, view],
  )

  /* -------------------------------- Render ------------------------------- */

  const draggable = selectable
  const listening = selectable || tool === 'hand' || tool === 'text' || tool === 'connector'
  const isDraw = DRAW_TOOLS.has(tool) || tool === 'eraser'
  const cursor = tool === 'hand' ? 'grab' : isDraw || tool === 'shape' || tool === 'lasso' || tool === 'laser' ? 'crosshair' : tool === 'text' ? 'text' : 'default'
  const bg = kind === 'board' ? paper.bg : 'transparent'

  const sv = settled ?? view
  const settledView = useMemo(() => (size.width ? { x: sv.x, y: sv.y, scale: sv.scale, width: size.width, height: size.height } : null), [sv.x, sv.y, sv.scale, size.width, size.height])
  return (
    <ViewScaleContext.Provider value={scaleQ}>
    <SettledViewContext.Provider value={settledView}>
      <div
        ref={containerRef}
        className="ink-surface absolute inset-0 overflow-hidden"
        style={{ background: bg, cursor }}
        data-testid="canvas"
        data-tool={tool}
      >
        {size.width > 0 && (
          <Stage
            ref={stageRef}
            width={size.width}
            height={size.height}
            x={props.initialViewport?.x ?? 0}
            y={props.initialViewport?.y ?? 0}
            scaleX={props.initialViewport?.scale ?? 1}
            scaleY={props.initialViewport?.scale ?? 1}
            onDragStart={onDragStart}
            onDragMove={onDragMove}
            onDragEnd={onDragEnd}
          >
            <Layer ref={bgLayerRef} listening={false}>
              {kind === 'board' && (
                <Shape
                  sceneFunc={(ctx) => {
                    const st = stageRef.current
                    if (!st) return
                    const s = st.scaleX()
                    const rect = { x: -st.x() / s, y: -st.y() / s, width: st.width() / s, height: st.height() / s }
                    drawPattern(ctx._context, background, paper, rect, s)
                  }}
                />
              )}
            </Layer>
            <Layer ref={contentLayerRef}>
              {surfaces.map((s) => {
                const visible = visibleSurfaces.includes(s)
                if (isBounded(s) && !visible) {
                  // Off-screen page: cheap placeholder only
                  return <Rect key={s.id} x={s.x} y={s.y} width={s.width} height={s.height} fill={paper.bg === 'transparent' ? '#fff' : paper.bg} listening={false} />
                }
                const objs = bySurface.get(s.id) ?? []
                return (
                  <Group
                    key={s.id}
                    x={s.x}
                    y={s.y}
                    clipX={isBounded(s) ? 0 : undefined}
                    clipY={isBounded(s) ? 0 : undefined}
                    clipWidth={isBounded(s) ? s.width : undefined}
                    clipHeight={isBounded(s) ? s.height : undefined}
                  >
                    {props.renderSurface?.(s, visible)}
                    {objs.map((o) => {
                      if (!isBounded(s)) {
                        const b = objectBounds(o)
                        if (!rectsIntersect(b, visibleRect) && !selection.includes(o.id)) return null
                      }
                      return (
                        <ObjectNode
                          key={o.id}
                          o={o}
                          draggable={draggable && (tool === 'select' || selection.includes(o.id))}
                          listening={o.type === 'stroke' ? listening && !isDraw : true}
                          editing={editingTextId === o.id}
                          dim={!!playback && (() => {
                            const c = Date.parse(o.createdAt)
                            return c >= playback.from && c <= playback.to && c > playback.at
                          })()}
                        />
                      )
                    })}
                    {connectors
                      .filter((c) => c.ownerId === s.id)
                      .map((c) => (
                        <ConnectorNode key={c.id} o={c as Extract<CanvasObject, { type: 'connector' }>} objects={objects} listening={listening} />
                      ))}
                  </Group>
                )
              })}
            </Layer>
            <Layer ref={liveLayerRef} listening={false}>
              <Group ref={guidesRef} />
            </Layer>
            <Layer>
              {/* outlines for locked / connector selections & connector source */}
              {[...selection, ...(connectFrom ? [connectFrom] : [])].map((id) => {
                const o = objects[id]
                if (!o) return null
                const isConnSrc = id === connectFrom
                if (!isConnSrc && !o.locked && o.type !== 'connector') return null
                const b = worldBounds(o)
                if (!b) return null
                const lw = 1.5 / view.scale
                return (
                  <Rect
                    key={'sel-' + id}
                    x={b.x - 4 / view.scale}
                    y={b.y - 4 / view.scale}
                    width={b.width + 8 / view.scale}
                    height={b.height + 8 / view.scale}
                    stroke={isConnSrc ? '#34c759' : '#8e8e93'}
                    strokeWidth={lw}
                    dash={[5 * lw, 4 * lw]}
                    listening={false}
                    cornerRadius={6 / view.scale}
                  />
                )
              })}
              {/* circled area with nothing in it: keep showing it (for Screenshot) */}
              {captureArea && !selection.length && (
                <Line
                  points={captureArea}
                  closed
                  stroke="#0a84ff"
                  strokeWidth={1.5 / view.scale}
                  dash={[6 / view.scale, 4 / view.scale]}
                  fill="rgba(10,132,255,0.06)"
                  listening={false}
                  name="capture-area"
                />
              )}
              <Transformer
                ref={trRef}
                rotateEnabled
                flipEnabled={false}
                anchorSize={14}
                anchorCornerRadius={7}
                anchorStroke="#0a84ff"
                anchorFill="#ffffff"
                borderStroke="#0a84ff"
                borderStrokeWidth={1.5}
                rotateAnchorOffset={28}
                padding={4}
                ignoreStroke
                shouldOverdrawWholeArea={false}
                boundBoxFunc={(oldBox, newBox) => (Math.abs(newBox.width) < 12 || Math.abs(newBox.height) < 12 ? oldBox : newBox)}
                onTransformStart={onTransformStart}
                onTransform={onTransform}
                onTransformEnd={onTransformEnd}
              />
            </Layer>
          </Stage>
        )}
        {kind === 'document' && docBounds && (
          <DocScrollbar
            bounds={docBounds}
            surfaces={surfaces}
            insets={props.insets ?? { top: 16, left: 0, right: 0, bottom: 0 }}
            stage={() => stageRef.current}
            syncRef={scrollbarSync}
            onScrollTo={(y) => {
              const st = stageRef.current
              if (st) applyViewport({ scale: st.scaleX(), x: st.x(), y })
            }}
          />
        )}
        {editingTextId &&
          (() => {
            const o = objects[editingTextId]
            const s = o && surfaceMap.get(o.ownerId)
            if (!o || o.type !== 'text' || !s) return null
            return <TextEditOverlay key={o.id} store={store} object={o} surface={s} view={view} />
          })()}
      </div>
      {props.children}
    </SettledViewContext.Provider>
    </ViewScaleContext.Provider>
  )
})

/**
 * Goodnotes-style scrollbar for documents: shows where you are, and the thumb can
 * be dragged to jump through long planners. Positioned imperatively (no React
 * re-render per frame).
 */
function DocScrollbar({
  bounds,
  surfaces,
  insets,
  stage,
  syncRef,
  onScrollTo,
}: {
  bounds: R
  surfaces: Surface[]
  insets: { top: number; left: number; right: number; bottom: number }
  stage: () => Konva.Stage | null
  syncRef: React.MutableRefObject<(() => void) | null>
  onScrollTo: (stageY: number) => void
}) {
  const track = useRef<HTMLDivElement>(null)
  const thumb = useRef<HTMLDivElement>(null)
  const label = useRef<HTMLDivElement>(null)
  const drag = useRef<{ startY: number; startTop: number } | null>(null)
  const hideTimer = useRef<ReturnType<typeof setTimeout> | null>(null)

  const metrics = useCallback(() => {
    const st = stage()
    const tr = track.current
    if (!st || !tr) return null
    const s = st.scaleX()
    const viewH = st.height() - insets.top - insets.bottom
    const contentH = bounds.height * s
    const trackH = tr.clientHeight
    const thumbH = Math.max(44, Math.min(trackH, (viewH / Math.max(contentH, 1)) * trackH))
    const topY = insets.top - bounds.y * s // stage y when at the top
    const bottomY = st.height() - insets.bottom - 40 - (bounds.y + bounds.height) * s
    const range = Math.max(1, topY - bottomY)
    const frac = clamp((topY - st.y()) / range, 0, 1)
    return { s, thumbH, trackH, topY, bottomY, range, frac, scrollable: contentH > viewH }
  }, [stage, bounds, insets])

  const pageLabel = useCallback(() => {
    const st = stage()
    if (!st) return ''
    const cy = (st.height() / 2 - st.y()) / st.scaleX()
    const i = surfaces.findIndex((p) => p.y + (p.height ?? 0) >= cy)
    return `${Math.max(1, i + 1)} / ${surfaces.length}`
  }, [stage, surfaces])

  const show = useCallback(() => {
    const t = track.current
    if (!t) return
    t.style.opacity = '1'
    if (hideTimer.current) clearTimeout(hideTimer.current)
    hideTimer.current = setTimeout(() => {
      if (!drag.current && track.current) track.current.style.opacity = '0.35'
    }, 1200)
  }, [])

  const update = useCallback(() => {
    const m = metrics()
    const th = thumb.current
    if (!m || !th) return
    th.style.height = `${m.thumbH}px`
    th.style.transform = `translateY(${m.frac * (m.trackH - m.thumbH)}px)`
    if (track.current) track.current.style.display = m.scrollable ? '' : 'none'
    if (label.current) {
      label.current.textContent = pageLabel()
      label.current.style.transform = `translateY(${m.frac * (m.trackH - m.thumbH) + m.thumbH / 2 - 14}px)`
    }
    show()
  }, [metrics, pageLabel, show])

  useEffect(() => {
    syncRef.current = update
    const t = setTimeout(update, 50)
    return () => {
      clearTimeout(t)
      if (syncRef.current === update) syncRef.current = null
    }
  }, [update, syncRef])

  const onDown = (e: React.PointerEvent) => {
    e.stopPropagation()
    const m = metrics()
    if (!m) return
    e.currentTarget.setPointerCapture(e.pointerId)
    drag.current = { startY: e.clientY, startTop: m.frac * (m.trackH - m.thumbH) }
    if (label.current) label.current.style.opacity = '1'
  }
  const onMove = (e: React.PointerEvent) => {
    const d = drag.current
    const m = metrics()
    if (!d || !m) return
    const top = clamp(d.startTop + (e.clientY - d.startY), 0, m.trackH - m.thumbH)
    const frac = top / Math.max(1, m.trackH - m.thumbH)
    onScrollTo(m.topY - frac * m.range)
  }
  const onUp = () => {
    drag.current = null
    if (label.current) label.current.style.opacity = '0'
    show()
  }

  return (
    <div
      ref={track}
      className="absolute right-1 z-10 w-7 transition-opacity duration-300"
      style={{ top: insets.top, bottom: insets.bottom + 64, opacity: 0.35 }}
      aria-hidden
    >
      <div
        ref={label}
        className="glass glass-strong pointer-events-none absolute right-9 rounded-full px-3 py-1 text-[12px] font-semibold whitespace-nowrap tabular-nums opacity-0 transition-opacity"
      />
      <div
        ref={thumb}
        data-testid="doc-scrollbar"
        onPointerDown={onDown}
        onPointerMove={onMove}
        onPointerUp={onUp}
        onPointerCancel={onUp}
        className="absolute right-1 w-[6px] cursor-grab touch-none rounded-full bg-[var(--text-3)] after:absolute after:-inset-x-3 after:inset-y-0 after:content-['']"
        style={{ height: 44 }}
      />
    </div>
  )
}
