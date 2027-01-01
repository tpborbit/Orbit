/* The few drawing helpers the focus rooms' pictures are written in (the same words as Shell/FocusScenes.swift). */
export type RGBA = [number, number, number, number]
export const hx = (v: number, a = 1): RGBA => [(v >> 16) & 255, (v >> 8) & 255, v & 255, a]
export const white = (w: number, a = 1): RGBA => [w * 255, w * 255, w * 255, a]
export const mix = (a: RGBA, b: RGBA, t: number): RGBA => [0, 1, 2, 3].map((i) => a[i] + (b[i] - a[i]) * t) as RGBA
export const css = (c: RGBA) => `rgba(${Math.round(c[0])},${Math.round(c[1])},${Math.round(c[2])},${Math.round(c[3] * 1000) / 1000})`
export const alpha = (c: RGBA, a: number): RGBA => [c[0], c[1], c[2], a]
/** "#rgb", "#rrggbb" or "rgb(a)(…)" from a CSS variable */
export function parseColor(s: string, or: RGBA): RGBA {
  const t = s.trim()
  if (t.startsWith('#')) {
    const h = t.length === 4 ? t.slice(1).replace(/./g, '$&$&') : t.slice(1, 7)
    return hx(parseInt(h, 16))
  }
  const m = t.match(/rgba?\(([^)]+)\)/)
  if (!m) return or
  const p = m[1].split(/[\s,/]+/).filter(Boolean).map(Number)
  return [p[0], p[1], p[2], p[3] ?? 1]
}

export type Stops = [number, RGBA][]
const grad = (g: CanvasGradient, stops: Stops) => {
  for (const [at, col] of stops) g.addColorStop(at, css(col))
  return g
}

export function ellipse(c: CanvasRenderingContext2D, x: number, y: number, rx: number, ry: number, col: RGBA) {
  c.fillStyle = css(col)
  c.beginPath()
  c.ellipse(x, y, Math.max(0, rx), Math.max(0, ry), 0, 0, Math.PI * 2)
  c.fill()
}
export function roundRect(c: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number, col: RGBA) {
  c.fillStyle = css(col)
  c.beginPath()
  c.roundRect(x, y, w, h, Math.max(0, Math.min(r, w / 2, h / 2)))
  c.fill()
}
export function rect(c: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, col: RGBA) {
  c.fillStyle = css(col)
  c.fillRect(x, y, w, h)
}
/** a top to bottom shade inside a path */
export function shade(c: CanvasRenderingContext2D, path: Path2D, y0: number, y1: number, stops: Stops) {
  c.save()
  c.fillStyle = grad(c.createLinearGradient(0, y0, 0, y1), stops)
  c.fill(path)
  c.restore()
}
export const box = (x: number, y: number, w: number, h: number) => {
  const p = new Path2D()
  p.rect(x, y, w, h)
  return p
}
/** a round light (or shadow), fading out at its edge */
export function light(c: CanvasRenderingContext2D, x: number, y: number, r: number, stops: Stops) {
  if (r <= 0) return
  c.save()
  c.fillStyle = grad(c.createRadialGradient(x, y, 0, x, y, r), stops)
  c.beginPath()
  c.arc(x, y, r, 0, Math.PI * 2)
  c.fill()
  c.restore()
}
export function lines(c: CanvasRenderingContext2D, pts: [number, number][]) {
  c.beginPath()
  pts.forEach(([x, y], i) => (i ? c.lineTo(x, y) : c.moveTo(x, y)))
  c.stroke()
}
export function stroke(c: CanvasRenderingContext2D, col: RGBA, width: number, cap: CanvasLineCap = 'round') {
  c.strokeStyle = css(col)
  c.lineWidth = width
  c.lineCap = cap
}
export function poly(pts: [number, number][]) {
  const p = new Path2D()
  pts.forEach(([x, y], i) => (i ? p.lineTo(x, y) : p.moveTo(x, y)))
  p.closePath()
  return p
}
