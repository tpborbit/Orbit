import { getStrokePoints } from 'perfect-freehand'
import { outline as freehandOutline } from './freehand'
import type { InkTool, StrokeData } from '../db/types'

export interface InkPreset {
  thinning: number
  smoothing: number
  streamline: number
  opacity: number
  /** taper length at the start/end of a stroke (0 = round cap) */
  taperStart: number
  taperEnd: number
}

export const INK_PRESETS: Record<InkTool, InkPreset> = {
  // Fountain: elegant; width follows nib direction (calligraphic) and pressure
  fountain: { thinning: 0.72, smoothing: 0.62, streamline: 0.28, opacity: 1, taperStart: 0, taperEnd: 10 },
  pen: { thinning: 0.55, smoothing: 0.55, streamline: 0.25, opacity: 1, taperStart: 0, taperEnd: 0 },
  // Ballpoint: uniform, precise line for small handwriting and equations
  ballpoint: { thinning: 0.08, smoothing: 0.45, streamline: 0.2, opacity: 1, taperStart: 0, taperEnd: 0 },
  // Brush: bold and dynamic — strong pressure/speed response with soft tapered ends
  brush: { thinning: 0.9, smoothing: 0.7, streamline: 0.35, opacity: 0.96, taperStart: 30, taperEnd: 55 },
  // Streamline is kept low on every pen: it pulls the line inwards on tight curves, so small loops
  // (Thai letter heads, tone marks) would close into dots. Hand tremor is calmed in smoothInk instead.
  // Pencil: graphite grain; darkness follows pressure (drawn by pencil.ts), so full opacity here
  pencil: { thinning: 0.3, smoothing: 0.5, streamline: 0.2, opacity: 1, taperStart: 0, taperEnd: 0 },
  highlighter: { thinning: 0, smoothing: 0.6, streamline: 0.6, opacity: 0.35, taperStart: 0, taperEnd: 0 },
}

/** Nib angle for the fountain pen (radians). Strokes along this angle are thin, across it thick. */
const NIB = (40 * Math.PI) / 180

/**
 * Per-tool pressure shaping, so each pen behaves like its real counterpart.
 * Returns the [x, y, pressure] input for perfect-freehand and whether to let it simulate pressure.
 */
/**
 * Smooth a per-point value along the stroke's length (Gaussian, `sigma` in canvas units).
 * The width of a stroke must change gently along the line: a width that jumps from one sample to
 * the next gives the edges small bumps, which look "hairy" when zoomed in (Goodnotes' fountain pen
 * has none). The window is measured in distance, not in samples, so it's the same at any speed.
 */
export function smoothAlong(values: number[], points: number[], sigma: number): number[] {
  const n = values.length
  if (n < 3 || sigma <= 0) return values.slice()
  const s: number[] = [0]
  for (let i = 1; i < n; i++) s.push(s[i - 1] + Math.hypot(points[i * 3] - points[i * 3 - 3], points[i * 3 + 1] - points[i * 3 - 2]))
  const out: number[] = new Array(n)
  const reach = sigma * 2.5
  let lo = 0
  let hi = 0
  for (let i = 0; i < n; i++) {
    while (s[i] - s[lo] > reach) lo++
    while (hi + 1 < n && s[hi + 1] - s[i] <= reach) hi++
    let sum = 0
    let wsum = 0
    for (let j = lo; j <= hi; j++) {
      const d = (s[j] - s[i]) / sigma
      const w = Math.exp(-0.5 * d * d)
      sum += values[j] * w
      wsum += w
    }
    out[i] = wsum ? sum / wsum : values[i]
  }
  return out
}

/** nib direction factor at each point, from the line's direction over about `span` units */
function nibFactor(points: number[], span: number): number[] {
  const n = points.length / 3
  const s: number[] = [0]
  for (let i = 1; i < n; i++) s.push(s[i - 1] + Math.hypot(points[i * 3] - points[i * 3 - 3], points[i * 3 + 1] - points[i * 3 - 2]))
  const out: number[] = []
  let a = 0
  let b = 0
  for (let i = 0; i < n; i++) {
    while (a < i && s[i] - s[a + 1] >= span / 2) a++
    while (b < n - 1 && s[b] - s[i] < span / 2) b++
    const dx = points[b * 3] - points[a * 3]
    const dy = points[b * 3 + 1] - points[a * 3 + 1]
    out.push(dx || dy ? Math.abs(Math.sin(Math.atan2(dy, dx) - NIB)) : 0.6)
  }
  return out
}

function shapeInput(points: number[], data: Pick<StrokeData, 'tool' | 'pressure' | 'size'>): { input: number[][]; simulate: boolean } {
  const n = points.length / 3
  const input: number[][] = []
  const size = Math.max(0.5, data.size || 2)
  if (data.tool === 'fountain' || data.tool === 'pen') {
    const raw: number[] = []
    for (let i = 0; i < n; i++) raw.push(data.pressure ? points[i * 3 + 2] : 0.6)
    let width: number[]
    if (data.tool === 'fountain') {
      // calligraphic: thin along the nib angle, thick across it; the direction is read over about
      // two pen-widths so tight curves (Thai letter heads) don't make the width flicker
      const dir = nibFactor(points, Math.max(1.5, size * 2))
      width = raw.map((p, i) => Math.min(1, Math.max(0.05, p * (0.5 + 0.8 * dir[i]))))
    } else width = raw
    // then let the width change only gently along the line: no bumps on the edges
    width = smoothAlong(width, points, Math.max(0.6, size * 0.9))
    for (let i = 0; i < n; i++) input.push([points[i * 3], points[i * 3 + 1], width[i]])
    return { input, simulate: data.tool === 'pen' ? !data.pressure : false }
  }
  if (data.tool === 'ballpoint') {
    // Nearly uniform: pressure only nudges the width slightly.
    for (let i = 0; i < n; i++) input.push([points[i * 3], points[i * 3 + 1], data.pressure ? 0.45 + 0.12 * points[i * 3 + 2] : 0.5])
    return { input, simulate: false }
  }
  if (data.tool === 'brush') {
    // Exaggerate real pressure; without it, perfect-freehand varies width with speed.
    const w = smoothAlong(
      Array.from({ length: n }, (_, i) => (data.pressure ? Math.pow(points[i * 3 + 2], 0.8) : 0.5)),
      points,
      Math.max(0.6, size * 0.6),
    )
    for (let i = 0; i < n; i++) input.push([points[i * 3], points[i * 3 + 1], w[i]])
    return { input, simulate: !data.pressure }
  }
  for (let i = 0; i < n; i++) input.push([points[i * 3], points[i * 3 + 1], points[i * 3 + 2]])
  return { input, simulate: !data.pressure && data.tool !== 'highlighter' }
}

export const INK_LABEL: Record<InkTool, string> = {
  fountain: 'Fountain pen',
  pen: 'Pen',
  ballpoint: 'Ballpoint pen',
  brush: 'Brush pen',
  pencil: 'Pencil',
  highlighter: 'Highlighter',
}

/**
 * Apple Pencil lift-off: in the last moments before the Pencil leaves the glass, iPad reports a
 * quick fall in pressure (and sometimes a final sample with pressure 0). Drawn as-is the line
 * pinches thin at the very end — and a 0 used to fall back to 0.5, leaving a separate dot.
 * Keep the end of the stroke at a steady width instead: the last few samples may not drop below
 * ~70 % of the pressure just before the lift. (flat [x, y, p] points; returns a new array)
 */
export function steadyLiftOff(points: number[], tail = 8): number[] {
  const n = points.length / 3
  if (n < 4) return points
  const out = points.slice()
  const refEnd = Math.max(1, n - tail)
  const refStart = Math.max(0, refEnd - 6)
  let ref = 0
  for (let i = refStart; i < refEnd; i++) ref = Math.max(ref, out[i * 3 + 2])
  if (!ref) return out
  const floor = ref * 0.7
  for (let i = refEnd; i < n; i++) if (out[i * 3 + 2] < floor) out[i * 3 + 2] = floor
  return out
}

/**
 * perfect-freehand drops ink in two places, which made small letters look wrong:
 *  - the first stretch of every stroke, up to one pen-width long (getStrokePoints) — the start of
 *    a Thai letter's little head circle went missing, so the circle came out incomplete;
 *  - the last 3 units (getStrokeOutlinePoints, a fixed distance) — while writing, the line trailed
 *    behind the Pencil, worst when zoomed in where 3 units are many pixels.
 * So: no start skipping (tiny size for the points pass), and the stroke is worked out at ×K scale,
 * which shrinks the fixed 3-unit cut to 3/K. Everything size-related is scaled with it.
 */
const K = 16

/** Highlighter: the same width all along with round ends exactly as wide as the line, so it doesn't
 * start with a big blob and then narrow (the old outline did). Same on iPad (Ink.swift). */
export function highlighterOutline(points: number[], size: number): number[][] {
  const xy: number[][] = []
  for (let i = 0; i + 1 < points.length; i += 3) {
    const last = xy[xy.length - 1]
    if (!last || Math.hypot(points[i] - last[0], points[i + 1] - last[1]) >= 0.3) xy.push([points[i], points[i + 1]])
  }
  const h = Math.max(0.5, size) / 2
  const cap = (cx: number, cy: number, from: number, steps = 8) => Array.from({ length: steps - 1 }, (_, k) => {
    const a = from - (Math.PI * (k + 1)) / steps
    return [cx + Math.cos(a) * h, cy + Math.sin(a) * h]
  })
  if (xy.length < 2) {
    const [x, y] = xy[0] ?? [points[0] ?? 0, points[1] ?? 0]
    return Array.from({ length: 16 }, (_, k) => [x + Math.cos((k / 16) * 2 * Math.PI) * h, y + Math.sin((k / 16) * 2 * Math.PI) * h])
  }
  // a light smoothing of the centre line; the ends stay where the stroke began and ended
  let c = xy
  for (let pass = 0; pass < 2; pass++) {
    const prev = c
    c = prev.map((q, i) => (i === 0 || i === prev.length - 1 ? q : [(prev[i - 1][0] + 2 * q[0] + prev[i + 1][0]) / 4, (prev[i - 1][1] + 2 * q[1] + prev[i + 1][1]) / 4]))
  }
  const left: number[][] = []
  const right: number[][] = []
  for (let i = 0; i < c.length; i++) {
    const a = c[Math.max(0, i - 1)]
    const b = c[Math.min(c.length - 1, i + 1)]
    const l = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1
    const dx = (b[0] - a[0]) / l
    const dy = (b[1] - a[1]) / l
    left.push([c[i][0] - dy * h, c[i][1] + dx * h])
    right.push([c[i][0] + dy * h, c[i][1] - dx * h])
  }
  // round ends: half circles of the line's own width, around the last and the first point
  const n = c.length
  const aL = (i: number) => Math.atan2(left[i][1] - c[i][1], left[i][0] - c[i][0])
  const endCap = cap(c[n - 1][0], c[n - 1][1], aL(n - 1))
  const startCap = cap(c[0][0], c[0][1], aL(0) + Math.PI)
  return [...left, ...endCap, ...right.reverse(), ...startCap]
}

/** Outline polygon for a stroke (flat x,y,pressure points). */
export function strokeOutline(points: number[], data: Pick<StrokeData, 'tool' | 'size' | 'pressure'>, complete = true) {
  if (data.tool === 'highlighter') return highlighterOutline(points, data.size)
  const p = INK_PRESETS[data.tool] ?? INK_PRESETS.pen
  const { input, simulate } = shapeInput(points, data)
  const scaled = input.map(([x, y, pr]) => [x * K, y * K, pr])
  const opts = {
    size: data.size * K,
    thinning: p.thinning,
    smoothing: p.smoothing,
    streamline: p.streamline,
    simulatePressure: simulate,
    last: complete,
    start: p.taperStart ? { taper: p.taperStart * K, cap: true } : { cap: true },
    end: p.taperEnd ? { taper: p.taperEnd * K, cap: true } : { cap: true },
  }
  const sp = getStrokePoints(scaled, { ...opts, size: 1e-6 })
  if (!sp.length) return []
  // Orbit's own outline (src/canvas/freehand.ts): round ends exactly as wide as the line next to them
  return freehandOutline(sp, { size: opts.size, thinning: opts.thinning, smoothing: opts.smoothing, simulate,
    taperStart: p.taperStart * K, taperEnd: p.taperEnd * K, last: complete }).map(([x, y]) => [x / K, y / K])
}

const avg = (a: number, b: number) => (a + b) / 2

/** perfect-freehand outline → SVG path (quadratic smoothing). */
export function outlineToSvgPath(pts: number[][]): string {
  const len = pts.length
  if (len < 4) {
    if (!len) return ''
    // tiny dot
    const [x, y] = pts[0]
    return `M ${x - 0.5} ${y} a 0.5 0.5 0 1 0 1 0 a 0.5 0.5 0 1 0 -1 0`
  }
  let a = pts[0]
  let b = pts[1]
  const c = pts[2]
  let d = `M${a[0].toFixed(2)},${a[1].toFixed(2)} Q${b[0].toFixed(2)},${b[1].toFixed(2)} ${avg(b[0], c[0]).toFixed(2)},${avg(b[1], c[1]).toFixed(2)} T`
  for (let i = 2, max = len - 1; i < max; i++) {
    a = pts[i]
    b = pts[i + 1]
    d += `${avg(a[0], b[0]).toFixed(2)},${avg(a[1], b[1]).toFixed(2)} `
  }
  return d + 'Z'
}

const cache = new WeakMap<number[], string>()

/** Memoised SVG path for a completed stroke's points array. */
export function strokePath(data: StrokeData): string {
  let d = cache.get(data.points)
  if (d === undefined) {
    // A single tap produces one point; draw a dot.
    const pts = data.points.length === 3 ? [...data.points, data.points[0] + 0.1, data.points[1] + 0.1, data.points[2]] : data.points
    d = outlineToSvgPath(strokeOutline(pts, data, true))
    cache.set(data.points, d)
  }
  return d
}
