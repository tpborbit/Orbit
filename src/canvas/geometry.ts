import type { CanvasObject, StrokeData } from '../db/types'

export interface Rect {
  x: number
  y: number
  width: number
  height: number
}
export interface Pt {
  x: number
  y: number
}

export const rectsIntersect = (a: Rect, b: Rect) =>
  a.x <= b.x + b.width && a.x + a.width >= b.x && a.y <= b.y + b.height && a.y + a.height >= b.y

export const rectContains = (r: Rect, p: Pt) => p.x >= r.x && p.x <= r.x + r.width && p.y >= r.y && p.y <= r.y + r.height

export function unionRects(rects: Rect[]): Rect | null {
  if (!rects.length) return null
  let x1 = Infinity
  let y1 = Infinity
  let x2 = -Infinity
  let y2 = -Infinity
  for (const r of rects) {
    x1 = Math.min(x1, r.x)
    y1 = Math.min(y1, r.y)
    x2 = Math.max(x2, r.x + r.width)
    y2 = Math.max(y2, r.y + r.height)
  }
  return { x: x1, y: y1, width: x2 - x1, height: y2 - y1 }
}

/** Rotate p around origin o by deg degrees (clockwise in screen coords, like Konva). */
export function rotatePt(p: Pt, o: Pt, deg: number): Pt {
  if (!deg) return p
  const r = (deg * Math.PI) / 180
  const c = Math.cos(r)
  const s = Math.sin(r)
  const dx = p.x - o.x
  const dy = p.y - o.y
  return { x: o.x + dx * c - dy * s, y: o.y + dx * s + dy * c }
}

/** Axis-aligned bounds (surface-local) of an object including rotation around its x/y origin. */
export function objectBounds(o: CanvasObject): Rect {
  const corners = [
    { x: o.x, y: o.y },
    { x: o.x + o.width, y: o.y },
    { x: o.x + o.width, y: o.y + o.height },
    { x: o.x, y: o.y + o.height },
  ].map((p) => rotatePt(p, { x: o.x, y: o.y }, o.rotation))
  return unionRects(corners.map((p) => ({ ...p, width: 0, height: 0 })))!
}

/** Convert a surface-local point into the object's un-rotated local frame. */
export function toObjectLocal(o: CanvasObject, p: Pt): Pt {
  const q = rotatePt(p, { x: o.x, y: o.y }, -o.rotation)
  return { x: q.x - o.x, y: q.y - o.y }
}

export function pointInPolygon(p: Pt, poly: Pt[]) {
  let inside = false
  for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    const xi = poly[i].x
    const yi = poly[i].y
    const xj = poly[j].x
    const yj = poly[j].y
    if (yi > p.y !== yj > p.y && p.x < ((xj - xi) * (p.y - yi)) / (yj - yi + 1e-12) + xi) inside = !inside
  }
  return inside
}

export function distToSegment(p: Pt, a: Pt, b: Pt) {
  const dx = b.x - a.x
  const dy = b.y - a.y
  const l2 = dx * dx + dy * dy
  let t = l2 ? ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2 : 0
  t = Math.max(0, Math.min(1, t))
  const x = a.x + t * dx
  const y = a.y + t * dy
  return Math.hypot(p.x - x, p.y - y)
}

/* ------------------------------ Strokes ------------------------------- */

/**
 * Resample a flat [x,y,p,...] list so consecutive points are at most `step` apart.
 * Keeps hit-testing and partial erasing accurate for fast strokes.
 */
export function resample(points: number[], step: number): number[] {
  if (points.length < 6) return points.slice()
  const out = [points[0], points[1], points[2]]
  for (let i = 3; i < points.length; i += 3) {
    const x0 = out[out.length - 3]
    const y0 = out[out.length - 2]
    const p0 = out[out.length - 1]
    const x1 = points[i]
    const y1 = points[i + 1]
    const p1 = points[i + 2]
    const d = Math.hypot(x1 - x0, y1 - y0)
    if (d > step) {
      const n = Math.ceil(d / step)
      for (let k = 1; k < n; k++) {
        const t = k / n
        out.push(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, p0 + (p1 - p0) * t)
      }
    }
    out.push(x1, y1, p1)
  }
  return out
}

/** Bounding box of flat points, padded. */
export function pointsBounds(points: number[], pad: number): Rect {
  let x1 = Infinity
  let y1 = Infinity
  let x2 = -Infinity
  let y2 = -Infinity
  for (let i = 0; i < points.length; i += 3) {
    x1 = Math.min(x1, points[i])
    y1 = Math.min(y1, points[i + 1])
    x2 = Math.max(x2, points[i])
    y2 = Math.max(y2, points[i + 1])
  }
  return { x: x1 - pad, y: y1 - pad, width: x2 - x1 + pad * 2, height: y2 - y1 + pad * 2 }
}

/** Does a circle (surface-local) touch a stroke object? */
export function strokeHit(o: CanvasObject & { type: 'stroke' }, c: Pt, r: number): boolean {
  const b = objectBounds(o)
  if (!rectsIntersect(b, { x: c.x - r, y: c.y - r, width: r * 2, height: r * 2 })) return false
  const p = toObjectLocal(o, c)
  const pts = o.data.points
  const tol = r + o.data.size / 2
  if (pts.length === 3) return Math.hypot(p.x - pts[0], p.y - pts[1]) <= tol
  for (let i = 3; i < pts.length; i += 3) {
    if (distToSegment(p, { x: pts[i - 3], y: pts[i - 2] }, { x: pts[i], y: pts[i + 1] }) <= tol) return true
  }
  return false
}

/**
 * Partial erase: remove the parts of a stroke inside the circle.
 * Returns the remaining runs (in the stroke's local frame), or null if untouched.
 */
export function splitStroke(o: CanvasObject & { type: 'stroke' }, c: Pt, r: number): number[][] | null {
  if (!strokeHit(o, c, r)) return null
  const p = toObjectLocal(o, c)
  const pts = o.data.points
  const tol = r + o.data.size * 0.35
  const runs: number[][] = []
  let cur: number[] = []
  let removed = false
  for (let i = 0; i < pts.length; i += 3) {
    if (Math.hypot(pts[i] - p.x, pts[i + 1] - p.y) <= tol) {
      removed = true
      if (cur.length) runs.push(cur)
      cur = []
    } else cur.push(pts[i], pts[i + 1], pts[i + 2])
  }
  if (cur.length) runs.push(cur)
  if (!removed) return null
  return runs.filter((run) => run.length >= 6)
}

/** Build a stroke object geometry from surface-local absolute points. */
export function strokeGeometry(absPoints: number[], data: Omit<StrokeData, 'points'>) {
  const pad = data.size
  const b = pointsBounds(absPoints, pad)
  const rel: number[] = []
  for (let i = 0; i < absPoints.length; i += 3) rel.push(absPoints[i] - b.x, absPoints[i + 1] - b.y, absPoints[i + 2])
  return { x: b.x, y: b.y, width: b.width, height: b.height, data: { ...data, points: rel } }
}

/** Snap a value to a grid. */
export const snap = (v: number, grid: number) => Math.round(v / grid) * grid

/** Does a circle (surface-local) touch a shape's outline (or its filled area)? */
export function shapeHit(o: CanvasObject & { type: 'shape' }, c: Pt, r: number): boolean {
  const b = objectBounds(o)
  const tol = r + o.data.strokeWidth / 2 + 2
  if (!rectsIntersect(b, { x: c.x - tol, y: c.y - tol, width: tol * 2, height: tol * 2 })) return false
  const p = toObjectLocal(o, c)
  const d = o.data
  const segs = (pts: number[], closed: boolean) => {
    const n = pts.length / 2
    for (let i = 0; i < n - (closed ? 0 : 1); i++) {
      const j = (i + 1) % n
      if (distToSegment(p, { x: pts[i * 2], y: pts[i * 2 + 1] }, { x: pts[j * 2], y: pts[j * 2 + 1] }) <= tol) return true
    }
    return false
  }
  if (d.kind === 'line' || d.kind === 'arrow') return segs(d.points ?? [0, 0, o.width, o.height], false)
  if (d.kind === 'polygon') {
    const pts = d.points ?? []
    if (d.fill) {
      const poly: Pt[] = []
      for (let i = 0; i < pts.length; i += 2) poly.push({ x: pts[i], y: pts[i + 1] })
      if (pointInPolygon(p, poly)) return true
    }
    return segs(pts, true)
  }
  if (d.kind === 'rect' || d.kind === 'tape') {
    if (d.fill && p.x >= 0 && p.x <= o.width && p.y >= 0 && p.y <= o.height) return true
    return segs([0, 0, o.width, 0, o.width, o.height, 0, o.height], true)
  }
  // ellipse: distance from the outline via normalised radius
  const rx = o.width / 2
  const ry = o.height / 2
  const nx = (p.x - rx) / Math.max(rx, 1)
  const ny = (p.y - ry) / Math.max(ry, 1)
  const k = Math.hypot(nx, ny)
  if (d.fill && k <= 1) return true
  return Math.abs(k - 1) * Math.min(rx, ry) <= tol
}

/** in-place Gaussian smoothing along arc length (sigma in the same units as the points) */
function denoise(P: number[][], sigma: number) {
  const n = P.length
  if (n < 3 || !(sigma > 0)) return
  const S = [0]
  for (let i = 1; i < n; i++) S.push(S[i - 1] + Math.hypot(P[i][0] - P[i - 1][0], P[i][1] - P[i - 1][1]))
  const total = S[n - 1]
  const src = P.map((p) => p.slice())
  for (let i = 1; i < n - 1; i++) {
    // symmetric window, never wider than the distance to either end
    const r = Math.min(2.5 * sigma, S[i], total - S[i])
    if (r <= 0) continue
    let wx = 0
    let wy = 0
    let wp = 0
    let w = 0
    for (let j = i; j >= 0 && S[i] - S[j] <= r; j--) {
      const k = Math.exp(-0.5 * ((S[i] - S[j]) / sigma) ** 2)
      wx += k * src[j][0]
      wy += k * src[j][1]
      wp += k * src[j][2]
      w += k
    }
    for (let j = i + 1; j < n && S[j] - S[i] <= r; j++) {
      const k = Math.exp(-0.5 * ((S[j] - S[i]) / sigma) ** 2)
      wx += k * src[j][0]
      wy += k * src[j][1]
      wp += k * src[j][2]
      w += k
    }
    P[i][0] = wx / w
    P[i][1] = wy / w
    P[i][2] = wp / w
  }
}

/**
 * Smooth, dense ink points: drops jitter closer than `minDist`, then fills gaps with a
 * centripetal Catmull–Rom spline (no straight segments → round curves stay round).
 * Flat [x, y, pressure, …] in and out.
 */
export function smoothInk(points: number[], step: number, minDist = 0.4): number[] {
  const n0 = points.length / 3
  if (n0 < 2) return points.slice()
  // 1. de-jitter
  const P: number[][] = [[points[0], points[1], points[2]]]
  for (let i = 1; i < n0; i++) {
    const q = [points[i * 3], points[i * 3 + 1], points[i * 3 + 2]]
    const l = P[P.length - 1]
    if (Math.hypot(q[0] - l[0], q[1] - l[1]) >= minDist || i === n0 - 1) P.push(q)
    else l[2] = Math.max(l[2], q[2])
  }
  if (P.length < 3) return resample(P.flat(), step)
  // 2. calm the hand tremor: a small Gaussian along the stroke on position and
  //    pressure (about 1.2 screen px — enough for tremor, small enough that tiny loops such as Thai letter heads stay open). Samples far apart (a fast stroke) are untouched, so letter shapes keep their form;
  //    the window shrinks towards the ends so the line still starts and ends where the pen did.
  denoise(P, minDist * 2)
  // 3. centripetal Catmull–Rom through every kept point
  const out: number[] = [P[0][0], P[0][1], P[0][2]]
  const tj = (a: number[], b: number[]) => Math.sqrt(Math.max(1e-6, Math.hypot(b[0] - a[0], b[1] - a[1])))
  for (let i = 0; i < P.length - 1; i++) {
    const p1 = P[i]
    const p2 = P[i + 1]
    // phantom points mirrored past the ends keep the end segments curved too
    const p0 = i > 0 ? P[i - 1] : [2 * p1[0] - p2[0], 2 * p1[1] - p2[1], p1[2]]
    const p3 = i + 2 < P.length ? P[i + 2] : [2 * p2[0] - p1[0], 2 * p2[1] - p1[1], p2[2]]
    const d = Math.hypot(p2[0] - p1[0], p2[1] - p1[1])
    const segs = Math.max(1, Math.ceil(d / step))
    const t1 = tj(p0, p1)
    const t2 = t1 + tj(p1, p2)
    const t3 = t2 + tj(p2, p3)
    for (let k = 1; k <= segs; k++) {
      const t = t1 + ((t2 - t1) * k) / segs
      const pt = [0, 1].map((c) => {
        const A1 = ((t1 - t) / t1) * p0[c] + (t / t1) * p1[c]
        const A2 = ((t2 - t) / (t2 - t1)) * p1[c] + ((t - t1) / (t2 - t1)) * p2[c]
        const A3 = ((t3 - t) / (t3 - t2)) * p2[c] + ((t - t2) / (t3 - t2)) * p3[c]
        const B1 = ((t2 - t) / t2) * A1 + (t / t2) * A2
        const B2 = ((t3 - t) / (t3 - t1)) * A2 + ((t - t1) / (t3 - t1)) * A3
        return ((t2 - t) / (t2 - t1)) * B1 + ((t - t1) / (t2 - t1)) * B2
      })
      const pr = p1[2] + ((p2[2] - p1[2]) * k) / segs
      out.push(Number.isFinite(pt[0]) ? pt[0] : p2[0], Number.isFinite(pt[1]) ? pt[1] : p2[1], pr)
    }
  }
  return out
}

/**
 * Highlighter: if a stroke is roughly straight (no loops, not much sideways wobble), return it as a
 * perfectly straight line — snapped level when it is within 5° of horizontal (highlighting a line of
 * text). Otherwise null. Flat [x, y, p] points; `scale` = screen px per unit (tolerances are on screen).
 */
export function straightenStroke(points: number[], scale: number): number[] | null {
  const n = points.length / 3
  if (n < 2) return null
  const x0 = points[0]
  const y0 = points[1]
  const x1 = points[(n - 1) * 3]
  const y1 = points[(n - 1) * 3 + 1]
  const L = Math.hypot(x1 - x0, y1 - y0)
  if (L * scale < 14) return null
  let path = 0
  let dev = 0
  let pSum = 0
  let ySum = 0
  for (let i = 0; i < n; i++) {
    const x = points[i * 3]
    const y = points[i * 3 + 1]
    pSum += points[i * 3 + 2]
    ySum += y
    if (i) path += Math.hypot(x - points[(i - 1) * 3], y - points[(i - 1) * 3 + 1])
    dev = Math.max(dev, Math.abs((x1 - x0) * (y0 - y) - (x0 - x) * (y1 - y0)) / L)
  }
  if (path > L * 1.2) return null // went back and forth or curled
  if (dev * scale > Math.max(7, 0.1 * L * scale)) return null
  const p = pSum / n
  const ax = x0
  let ay = y0
  const bx = x1
  let by = y1
  const angle = Math.abs(Math.atan2(y1 - y0, x1 - x0))
  if (angle < (5 * Math.PI) / 180 || angle > Math.PI - (5 * Math.PI) / 180) {
    ay = by = ySum / n // level
  }
  const steps = Math.max(2, Math.ceil(L / 2))
  const out: number[] = []
  for (let i = 0; i <= steps; i++) out.push(ax + ((bx - ax) * i) / steps, ay + ((by - ay) * i) / steps, p)
  return out
}
