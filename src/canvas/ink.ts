import { getStroke } from 'perfect-freehand'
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
  // Fountain: strong pressure response, slight tail like a lifted nib
  fountain: { thinning: 0.65, smoothing: 0.6, streamline: 0.5, opacity: 1, taperStart: 0, taperEnd: 12 },
  pen: { thinning: 0.55, smoothing: 0.55, streamline: 0.45, opacity: 1, taperStart: 0, taperEnd: 0 },
  // Ballpoint: nearly uniform line, light pressure response
  ballpoint: { thinning: 0.12, smoothing: 0.5, streamline: 0.4, opacity: 1, taperStart: 0, taperEnd: 0 },
  // Brush: very pressure-sensitive with soft tapered ends
  brush: { thinning: 0.85, smoothing: 0.7, streamline: 0.55, opacity: 0.95, taperStart: 28, taperEnd: 48 },
  pencil: { thinning: 0.25, smoothing: 0.4, streamline: 0.35, opacity: 0.82, taperStart: 0, taperEnd: 0 },
  highlighter: { thinning: 0, smoothing: 0.6, streamline: 0.6, opacity: 0.35, taperStart: 0, taperEnd: 0 },
}

export const INK_LABEL: Record<InkTool, string> = {
  fountain: 'Fountain pen',
  pen: 'Pen',
  ballpoint: 'Ballpoint pen',
  brush: 'Brush pen',
  pencil: 'Pencil',
  highlighter: 'Highlighter',
}

/** Outline polygon for a stroke (flat x,y,pressure points). */
export function strokeOutline(points: number[], data: Pick<StrokeData, 'tool' | 'size' | 'pressure'>, complete = true) {
  const p = INK_PRESETS[data.tool] ?? INK_PRESETS.pen
  const input: number[][] = []
  for (let i = 0; i < points.length; i += 3) input.push([points[i], points[i + 1], points[i + 2]])
  return getStroke(input, {
    size: data.size,
    thinning: data.tool === 'highlighter' ? 0 : p.thinning,
    smoothing: p.smoothing,
    streamline: p.streamline,
    simulatePressure: !data.pressure && data.tool !== 'highlighter',
    last: complete,
    start: p.taperStart ? { taper: p.taperStart, cap: true } : { cap: true },
    end: p.taperEnd ? { taper: p.taperEnd, cap: true } : { cap: true },
  })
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
