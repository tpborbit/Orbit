/**
 * Underlines drawn on the iPad are ordinary shapes. A wave or a swoosh is stored as points along it and drawn
 * as a smooth curve through them (the same curve as native/orbit-ink/Sources/OrbitInk/Underline.swift).
 */

/** a wavy underline as it used to be stored: evenly spaced samples of a sine */
export function isSampledWave(p: number[]): boolean {
  const n = p.length / 2
  if (n < 9 || p.length % 2 !== 0) return false
  const dx = p[2] - p[0]
  const y0 = p[1]
  const d1 = p[3] - y0
  if (Math.abs(dx) < 0.0001 || Math.abs(d1) < 0.05) return false
  const c = (p[5] - y0) / (2 * d1)
  if (!(c > 0.3 && c < 0.99)) return false
  const amp = Math.abs(d1) / Math.sin(Math.acos(c))
  for (let i = 1; i < n - 1; i++) {
    if (Math.abs(p[(i + 1) * 2] - p[i * 2] - dx) > Math.abs(dx) * 0.001) return false
    const r = p[(i + 1) * 2 + 1] - y0 + (p[(i - 1) * 2 + 1] - y0) - 2 * c * (p[i * 2 + 1] - y0)
    if (Math.abs(r) > amp * 0.01) return false
  }
  return true
}

/** a swoosh as it used to be stored: 29 samples of its curve */
export function isSampledSwoosh(p: number[]): boolean {
  if (p.length !== 58) return false
  const y0 = p[1]
  const dx = p[2] - p[0]
  const f = (i: number) => {
    const t = i / 28
    return 6 * (1 - t) * t * (t - (1 - t))
  }
  const amp = (p[15] - y0) / f(7)
  if (Math.abs(dx) < 0.0001 || !(amp > 0.5)) return false
  for (let i = 1; i <= 28; i++) {
    if (Math.abs(p[i * 2] - p[i * 2 - 2] - dx) > Math.abs(dx) * 0.001) return false
    if (Math.abs(p[i * 2 + 1] - y0 - amp * f(i)) > amp * 0.01) return false
  }
  return true
}

export function isCurve(points: number[], flagged?: boolean): boolean {
  if (points.length < 6) return false
  return !!flagged || isSampledWave(points) || isSampledSwoosh(points)
}

/** cubic Béziers through the points: c1x, c1y, c2x, c2y, x, y for each segment after the first point */
export function bezierThrough(p: number[]): number[] {
  const n = Math.floor(p.length / 2)
  if (n < 2) return []
  const unit = (x: number, y: number): [number, number] => {
    const l = Math.hypot(x, y)
    return l > 0 ? [x / l, y / l] : [0, 0]
  }
  const t: [number, number][] = []
  for (let i = 0; i < n; i++) {
    const a = Math.max(0, i - 1)
    const b = Math.min(n - 1, i + 1)
    t.push(unit(p[b * 2] - p[a * 2], p[b * 2 + 1] - p[a * 2 + 1]))
  }
  if (n > 2) {
    // the ends: the curve carries on, rather than going flat along the first step
    const f = unit(p[2] - p[0], p[3] - p[1])
    t[0] = unit(2 * f[0] - t[1][0], 2 * f[1] - t[1][1])
    const l = unit(p[(n - 1) * 2] - p[(n - 2) * 2], p[(n - 1) * 2 + 1] - p[(n - 2) * 2 + 1])
    t[n - 1] = unit(2 * l[0] - t[n - 2][0], 2 * l[1] - t[n - 2][1])
  }
  const out: number[] = []
  for (let i = 0; i < n - 1; i++) {
    const [ax, ay, bx, by] = [p[i * 2], p[i * 2 + 1], p[i * 2 + 2], p[i * 2 + 3]]
    const h = Math.hypot(bx - ax, by - ay) / 3
    out.push(ax + t[i][0] * h, ay + t[i][1] * h, bx - t[i + 1][0] * h, by - t[i + 1][1] * h, bx, by)
  }
  return out
}
