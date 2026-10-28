import { getStrokeOutlinePoints, getStrokePoints } from 'perfect-freehand'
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
function shapeInput(points: number[], data: Pick<StrokeData, 'tool' | 'pressure'>): { input: number[][]; simulate: boolean } {
  const n = points.length / 3
  const input: number[][] = []
  if (data.tool === 'fountain' || data.tool === 'pen') {
    // Direction factor, smoothed over neighbouring segments so it doesn't flicker.
    const dir: number[] = []
    for (let i = 0; i < n; i++) {
      const a = Math.max(0, i - 2)
      const b = Math.min(n - 1, i + 2)
      const dx = points[b * 3] - points[a * 3]
      const dy = points[b * 3 + 1] - points[a * 3 + 1]
      const th = Math.atan2(dy, dx)
      dir.push(dx || dy ? Math.abs(Math.sin(th - NIB)) : 0.6)
    }
    for (let i = 0; i < n; i++) {
      const base = data.pressure ? points[i * 3 + 2] : 0.6
      const p = Math.min(1, Math.max(0.05, base * (0.5 + 0.8 * dir[i])))
      input.push([points[i * 3], points[i * 3 + 1], data.tool === 'pen' ? points[i * 3 + 2] : p])
    }
    return { input, simulate: data.tool === 'pen' ? !data.pressure : false }
  }
  if (data.tool === 'ballpoint') {
    // Nearly uniform: pressure only nudges the width slightly.
    for (let i = 0; i < n; i++) input.push([points[i * 3], points[i * 3 + 1], data.pressure ? 0.45 + 0.12 * points[i * 3 + 2] : 0.5])
    return { input, simulate: false }
  }
  if (data.tool === 'brush') {
    // Exaggerate real pressure; without it, perfect-freehand varies width with speed.
    for (let i = 0; i < n; i++) input.push([points[i * 3], points[i * 3 + 1], data.pressure ? Math.pow(points[i * 3 + 2], 0.8) : 0.5])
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

/** Outline polygon for a stroke (flat x,y,pressure points). */
export function strokeOutline(points: number[], data: Pick<StrokeData, 'tool' | 'size' | 'pressure'>, complete = true) {
  const p = INK_PRESETS[data.tool] ?? INK_PRESETS.pen
  const { input, simulate } = shapeInput(points, data)
  const scaled = input.map(([x, y, pr]) => [x * K, y * K, pr])
  const opts = {
    size: data.size * K,
    thinning: data.tool === 'highlighter' ? 0 : p.thinning,
    smoothing: p.smoothing,
    streamline: p.streamline,
    simulatePressure: simulate,
    last: complete,
    start: p.taperStart ? { taper: p.taperStart * K, cap: true } : { cap: true },
    end: p.taperEnd ? { taper: p.taperEnd * K, cap: true } : { cap: true },
  }
  const sp = getStrokePoints(scaled, { ...opts, size: 1e-6 })
  if (!sp.length) return []
  return getStrokeOutlinePoints(sp, opts).map(([x, y]) => [x / K, y / K])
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
