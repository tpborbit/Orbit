import type { CanvasObject } from '../db/types'
import { objectBounds, type Pt } from './geometry'
import { minOf, maxOf } from '../lib/arr'

/** Result of turning a held stroke into a clean shape (surface-local coordinates). */
export type RecognizedShape =
  | { kind: 'line'; points: [number, number, number, number] }
  | { kind: 'rect' | 'ellipse'; x: number; y: number; width: number; height: number }
  | { kind: 'polygon'; points: number[] }

const dist = (a: Pt, b: Pt) => Math.hypot(a.x - b.x, a.y - b.y)

function perpDist(p: Pt, a: Pt, b: Pt) {
  const dx = b.x - a.x
  const dy = b.y - a.y
  const l = Math.hypot(dx, dy)
  if (!l) return dist(p, a)
  return Math.abs(dy * p.x - dx * p.y + b.x * a.y - b.y * a.x) / l
}

/** Ramer–Douglas–Peucker polyline simplification. */
export function rdp(pts: Pt[], eps: number): Pt[] {
  if (pts.length < 3) return pts.slice()
  let max = 0
  let idx = 0
  for (let i = 1; i < pts.length - 1; i++) {
    const d = perpDist(pts[i], pts[0], pts[pts.length - 1])
    if (d > max) {
      max = d
      idx = i
    }
  }
  if (max <= eps) return [pts[0], pts[pts.length - 1]]
  const a = rdp(pts.slice(0, idx + 1), eps)
  const b = rdp(pts.slice(idx), eps)
  return [...a.slice(0, -1), ...b]
}

const angleAt = (a: Pt, b: Pt, c: Pt) => {
  const v1 = { x: a.x - b.x, y: a.y - b.y }
  const v2 = { x: c.x - b.x, y: c.y - b.y }
  const cos = (v1.x * v2.x + v1.y * v2.y) / (Math.hypot(v1.x, v1.y) * Math.hypot(v2.x, v2.y) || 1)
  return (Math.acos(Math.max(-1, Math.min(1, cos))) * 180) / Math.PI
}

/**
 * Recognise a line, rectangle, ellipse/circle, triangle or polygon from ink points
 * (flat [x, y, pressure, …]). Returns null when the stroke doesn't look like a shape.
 */
export function recognizeShape(flat: number[]): RecognizedShape | null {
  const pts: Pt[] = []
  for (let i = 0; i < flat.length; i += 3) pts.push({ x: flat[i], y: flat[i + 1] })
  if (pts.length < 4) return null
  let L = 0
  for (let i = 1; i < pts.length; i++) L += dist(pts[i - 1], pts[i])
  const xs = pts.map((p) => p.x)
  const ys = pts.map((p) => p.y)
  const minX = minOf(xs)
  const maxX = maxOf(xs)
  const minY = minOf(ys)
  const maxY = maxOf(ys)
  const w = maxX - minX
  const h = maxY - minY
  const diag = Math.hypot(w, h)
  if (diag < 12) return null
  const start = pts[0]
  const end = pts[pts.length - 1]
  const D = dist(start, end)

  // Straight line
  if (D / L > 0.9) return { kind: 'line', points: [start.x, start.y, end.x, end.y] }

  const closed = D < Math.max(0.22 * diag, 14) && L > diag * 1.6
  if (!closed) return null

  const ring = [...pts, start]
  let simple = rdp(ring, Math.max(4, 0.07 * diag))
  if (dist(simple[0], simple[simple.length - 1]) < 1e-6) simple = simple.slice(0, -1)
  // merge vertices that are very close together
  simple = simple.filter((p, i) => i === 0 || dist(p, simple[i - 1]) > 0.12 * diag)

  // Ellipse: radius stays roughly constant around the centre (normalised by the box)
  const cx = minX + w / 2
  const cy = minY + h / 2
  const dev =
    pts.reduce((a, p) => a + Math.abs(Math.hypot((p.x - cx) / Math.max(w / 2, 1), (p.y - cy) / Math.max(h / 2, 1)) - 1), 0) / pts.length
  const corners = simple.length

  if (corners === 3) return { kind: 'polygon', points: simple.flatMap((p) => [p.x, p.y]) }
  if (corners === 4) {
    const angles = simple.map((p, i) => angleAt(simple[(i + 3) % 4], p, simple[(i + 1) % 4]))
    const rightish = angles.every((a) => Math.abs(a - 90) < 28)
    const e = simple[1]
    const tilt = Math.abs(((Math.atan2(e.y - simple[0].y, e.x - simple[0].x) * 180) / Math.PI) % 90)
    const axisAligned = tilt < 14 || tilt > 76
    if (rightish && axisAligned) return { kind: 'rect', x: minX, y: minY, width: w, height: h }
    if (dev > 0.12) return { kind: 'polygon', points: simple.flatMap((p) => [p.x, p.y]) }
  }
  if (dev < 0.16) return { kind: 'ellipse', x: minX, y: minY, width: w, height: h }
  if (corners >= 5 && corners <= 8) return { kind: 'polygon', points: simple.flatMap((p) => [p.x, p.y]) }
  return { kind: 'ellipse', x: minX, y: minY, width: w, height: h }
}

/** Points other shapes offer for "connecting" (corners, edge midpoints, centres, line ends). */
export function snapAnchors(objs: CanvasObject[]): Pt[] {
  const out: Pt[] = []
  for (const o of objs) {
    if (o.type !== 'shape') continue
    const d = o.data
    if ((d.kind === 'line' || d.kind === 'arrow' || d.kind === 'polygon') && d.points && !o.rotation) {
      for (let i = 0; i < d.points.length; i += 2) out.push({ x: o.x + d.points[i], y: o.y + d.points[i + 1] })
      continue
    }
    const b = objectBounds(o)
    const xs = [b.x, b.x + b.width / 2, b.x + b.width]
    const ys = [b.y, b.y + b.height / 2, b.y + b.height]
    if (d.kind === 'ellipse') {
      out.push({ x: xs[1], y: ys[0] }, { x: xs[2], y: ys[1] }, { x: xs[1], y: ys[2] }, { x: xs[0], y: ys[1] }, { x: xs[1], y: ys[1] })
    } else for (const x of xs) for (const y of ys) out.push({ x, y })
  }
  return out
}

export function snapPoint(p: Pt, anchors: Pt[], tol: number): Pt {
  let best: Pt | null = null
  let bd = tol
  for (const a of anchors) {
    const d = dist(p, a)
    if (d <= bd) {
      bd = d
      best = a
    }
  }
  return best ?? p
}
