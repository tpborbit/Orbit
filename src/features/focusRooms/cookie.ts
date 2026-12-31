/* The Cookie oven's cookies, drawn the way the iPad draws them (Shell/ShellCookie.swift): raw dough spreads and
 * browns, chips melt, the top crackles; on a break it gets sprinkles. Same numbers, same colours. */
import { css, hx, light, mix, roundRect, white, type RGBA } from './paint'

export const COOKIES = [
  { id: 'chip', name: 'Choc chip', unlockAt: 0 },
  { id: 'heart', name: 'Heart choc chip', unlockAt: 0 },
  { id: 'bear', name: 'Teddy bear', unlockAt: 0 },
  { id: 'snow', name: 'Snowflake sugar', unlockAt: 3 },
  { id: 'ginger', name: 'Gingerbread', unlockAt: 6 },
  { id: 'linzer', name: 'Linzer heart', unlockAt: 10 },
  { id: 'tree', name: 'Iced tree', unlockAt: 15 },
  { id: 'walnut', name: 'Walnut', unlockAt: 20 },
]

const rgb = (r: number, g: number, b: number, a = 1): RGBA => [r * 255, g * 255, b * 255, a]
const RAW = rgb(0.95, 0.88, 0.72)
const GOLDEN = rgb(0.86, 0.66, 0.38)
const DONE = rgb(0.7, 0.45, 0.21)

function dough(p: number, edge: boolean): RGBA {
  const q = Math.max(0, Math.min(1, edge ? p * 1.35 : p * 0.95))
  return q < 0.55 ? mix(RAW, GOLDEN, q / 0.55) : mix(GOLDEN, DONE, (q - 0.55) / 0.45)
}
const darker = (c: RGBA, k: number): RGBA => [c[0] * k, c[1] * k, c[2] * k, c[3]]

/** the same numbers every time for one cookie (its cracks and chips don't jump about while it bakes) */
export function seeded(seed: number) {
  const M = (1n << 64n) - 1n
  let s = BigInt.asUintN(64, BigInt(Math.trunc(seed)) * 2654435761n + 1n)
  return () => {
    s = (s * 6364136223846793005n + 1442695040888963407n) & M
    return Number((s >> 33n) % 1000000n) / 1000000
  }
}

function heartPath(p: Path2D, cx: number, cy: number, r: number) {
  p.moveTo(cx, cy + r)
  p.bezierCurveTo(cx - r * 1.9, cy - r * 0.2, cx - r * 0.75, cy - r * 1.5, cx, cy - r * 0.45)
  p.bezierCurveTo(cx + r * 0.75, cy - r * 1.5, cx + r * 1.9, cy - r * 0.2, cx, cy + r)
  p.closePath()
}

const oval = (p: Path2D, x: number, y: number, w: number, h: number) => {
  p.moveTo(x + w, y + h / 2)
  p.ellipse(x + w / 2, y + h / 2, w / 2, h / 2, 0, 0, Math.PI * 2)
}

function outline(id: string, cx: number, cy: number, r: number, p: number, seed: number): Path2D {
  const m = new Path2D()
  if (id === 'heart' || id === 'linzer') heartPath(m, cx, cy + r * 0.1, r * 0.95)
  else if (id === 'bear') {
    oval(m, cx - r * 0.85, cy - r * 0.8, r * 1.7, r * 1.6)
    oval(m, cx - r * 0.95, cy - r * 1.05, r * 0.6, r * 0.6)
    oval(m, cx + r * 0.35, cy - r * 1.05, r * 0.6, r * 0.6)
  } else if (id === 'ginger') {
    oval(m, cx - r * 0.32, cy - r, r * 0.64, r * 0.6)
    const rr = (x: number, y: number, w: number, h: number, c: number) => m.roundRect(x, y, w, h, c)
    rr(cx - r * 0.45, cy - r * 0.45, r * 0.9, r, r * 0.2)
    rr(cx - r * 0.85, cy - r * 0.4, r * 1.7, r * 0.28, r * 0.14)
    rr(cx - r * 0.45, cy + r * 0.4, r * 0.3, r * 0.6, r * 0.14)
    rr(cx + r * 0.15, cy + r * 0.4, r * 0.3, r * 0.6, r * 0.14)
  } else if (id === 'tree') {
    ;[0.45, 0.7, 0.95].forEach((w, i) => {
      const y = cy - r * 0.9 + i * r * 0.55
      m.moveTo(cx, y)
      m.lineTo(cx + r * w, y + r * 0.75)
      m.lineTo(cx - r * w, y + r * 0.75)
      m.closePath()
    })
    m.rect(cx - r * 0.14, cy + r * 0.9, r * 0.28, r * 0.25)
  } else if (id === 'walnut') oval(m, cx - r * 0.8, cy - r, r * 1.6, r * 2)
  else {
    // round: a wobbly rim that grows with the spread
    const rng = seeded(seed)
    const n = 36
    const wob = (0.012 + 0.022 * Math.min(1, p * 1.4)) * r
    const pts: [number, number][] = []
    for (let i = 0; i < n; i++) {
      const a = (i / n) * Math.PI * 2
      const rr = r + (rng() - 0.5) * 2 * wob
      pts.push([cx + Math.cos(a) * rr, cy + Math.sin(a) * rr])
    }
    m.moveTo((pts[n - 1][0] + pts[0][0]) / 2, (pts[n - 1][1] + pts[0][1]) / 2)
    for (let i = 0; i < n; i++) {
      const a = pts[i], b = pts[(i + 1) % n]
      m.quadraticCurveTo(a[0], a[1], (a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
    }
    m.closePath()
  }
  return m
}

const SPOTS = [[-0.45, -0.35], [0.1, -0.55], [0.52, -0.2], [-0.05, -0.05], [-0.6, 0.15], [0.3, 0.28], [-0.22, 0.5], [0.62, 0.32], [0.1, 0.72]]
function chips(c: CanvasRenderingContext2D, r: number, p: number, rng: () => number) {
  const melt = Math.max(0, Math.min(1, (p - 0.3) / 0.6))
  for (const [sx, sy] of SPOTS) {
    const w = r * (0.17 + 0.06 * rng()) * (1 + 0.3 * melt)
    const h = r * (0.17 + 0.05 * rng()) * (1 + 0.25 * melt)
    const x = sx * r * 0.95 - w / 2, y = sy * r * 0.95 - h / 2
    const corner = Math.min(w, h) * (0.3 + 0.2 * melt)
    roundRect(c, x, y + r * 0.03, w, h, corner, rgb(0.24, 0.12, 0.04, 0.35))
    roundRect(c, x, y, w, h, corner, rgb(0.23, 0.13, 0.075))
    c.fillStyle = css(white(1, 0.18 + 0.25 * melt))
    c.beginPath()
    c.ellipse(x + w * 0.34, y + h * 0.3, w * 0.17, h * 0.1, 0, 0, Math.PI * 2)
    c.fill()
  }
}

const dot = (c: CanvasRenderingContext2D, x: number, y: number, w: number, h: number) => {
  c.beginPath()
  c.ellipse(x + w / 2, y + h / 2, w / 2, h / 2, 0, 0, Math.PI * 2)
  c.fill()
}

/** what you see from above, around the middle */
function top(c: CanvasRenderingContext2D, id: string, p: number, r: number, sprinkles: number, seed: number) {
  const body = dough(p, false), rim = dough(p, true)
  c.save()
  c.clip(outline(id, 0, 0, r, p, seed))
  const g = c.createRadialGradient(-r * 0.1, -r * 0.15, 0, 0, 0, r * 1.1)
  g.addColorStop(0, css(mix(body, white(1), 0.1)))
  g.addColorStop(0.55, css(body))
  g.addColorStop(1, css(rim))
  c.fillStyle = g
  c.fillRect(-r * 2, -r * 2, r * 4, r * 4)
  const rng = seeded(seed)
  for (let i = 0; i < Math.floor(Math.min(150, 30 + r)); i++) {
    const a = rng() * Math.PI * 2, d = Math.sqrt(rng()) * r * 0.95
    const x = Math.cos(a) * d, y = Math.sin(a) * d
    c.fillStyle = css(white(rng() > 0.5 ? 1 : 0, 0.05 + 0.08 * p))
    const s = Math.max(1, r * 0.025)
    dot(c, x, y, s, s)
  }
  c.lineCap = 'round'
  if (p > 0.45 && id !== 'snow' && id !== 'tree' && id !== 'linzer') {
    const k = Math.min(1, (p - 0.45) / 0.45)
    c.strokeStyle = css([...darker(rim, 0.78).slice(0, 3), 0.55 * k] as RGBA)
    c.lineWidth = Math.max(1, r * 0.03)
    for (let j = 0; j < 6; j++) {
      const a = rng() * Math.PI * 2, d = r * (0.2 + 0.45 * rng())
      let x = Math.cos(a) * d, y = Math.sin(a) * d
      c.beginPath()
      c.moveTo(x, y)
      for (let i = 0; i < 3; i++) {
        x += (rng() - 0.5) * r * 0.35 * k
        y += (rng() - 0.5) * r * 0.35 * k
        c.lineTo(x, y)
      }
      c.stroke()
    }
  }
  const line = (pts: number[]) => {
    c.beginPath()
    c.moveTo(pts[0], pts[1])
    c.lineTo(pts[2], pts[3])
    c.stroke()
  }
  if (id === 'chip' || id === 'heart') chips(c, id === 'heart' ? r * 0.72 : r, p, rng)
  else if (id === 'bear') {
    c.fillStyle = css(rgb(0.42 - 0.12 * p, 0.25 - 0.08 * p, 0.13 - 0.04 * p))
    c.fillRect(0, -r * 1.6, r * 1.6, r * 3.2)
    c.fillStyle = css(dough(p * 0.6, false))
    dot(c, -r * 0.38, r * 0.05, r * 0.76, r * 0.52)
    c.fillStyle = css(rgb(0.18, 0.1, 0.06))
    for (const ex of [-r * 0.32, r * 0.32]) dot(c, ex - r * 0.08, -r * 0.27, r * 0.16, r * 0.18)
    dot(c, -r * 0.11, r * 0.1, r * 0.22, r * 0.15)
  } else if (id === 'snow' && p > 0.7) {
    const k = Math.min(1, (p - 0.7) / 0.3)
    c.fillStyle = css(white(0.97, 0.95 * k))
    dot(c, -r * 0.82, -r * 0.82, r * 1.64, r * 1.64)
    c.strokeStyle = css(rgb(0.75, 0.85, 0.95, k))
    c.lineWidth = Math.max(1, r * 0.05)
    for (let i = 0; i < 6; i++) {
      const a = (i * Math.PI) / 3
      line([0, 0, Math.cos(a) * r * 0.6, Math.sin(a) * r * 0.6])
    }
  } else if (id === 'ginger' && p > 0.6) {
    c.strokeStyle = css(white(1, Math.min(1, (p - 0.6) / 0.3)))
    c.lineWidth = Math.max(1, r * 0.05)
    for (const y of [-0.1, 0.15, 0.4]) line([-r * 0.3, r * y, r * 0.3, r * y])
    c.fillStyle = css(white(1, 0.9))
    dot(c, -r * 0.18, -r * 0.7, r * 0.1, r * 0.1)
    dot(c, r * 0.08, -r * 0.7, r * 0.1, r * 0.1)
  } else if (id === 'linzer') {
    const h = new Path2D()
    heartPath(h, 0, r * 0.05, r * 0.36)
    c.fillStyle = css(rgb(0.62, 0.08, 0.14))
    c.fill(h)
    c.fillStyle = css(white(1, 0.35))
    dot(c, -r * 0.16, -r * 0.12, r * 0.1, r * 0.06)
  } else if (id === 'tree' && p > 0.6) {
    const k = Math.min(1, (p - 0.6) / 0.3)
    c.fillStyle = css(rgb(0.55, 0.78, 0.4, k))
    c.fillRect(-r * 2, -r * 2, r * 4, r * 4)
    c.strokeStyle = css(white(1, k))
    c.lineWidth = Math.max(1, r * 0.05)
    for (const y of [-0.2, 0.15, 0.5]) {
      c.beginPath()
      c.moveTo(-r * (0.2 + y * 0.5), r * y)
      c.quadraticCurveTo(0, r * (y + 0.15), r * (0.2 + y * 0.5), r * y + r * 0.05)
      c.stroke()
    }
  } else if (id === 'walnut') {
    c.strokeStyle = css(darker(rim, 0.8))
    c.lineWidth = Math.max(1, r * 0.04)
    for (const x of [-0.45, -0.15, 0.15, 0.45]) {
      c.beginPath()
      c.moveTo(r * x, -r * 0.85)
      c.quadraticCurveTo(r * x * 1.4, 0, r * x, r * 0.85)
      c.stroke()
    }
  }
  if (sprinkles > 0) {
    const cols = [rgb(0.93, 0.58, 0.69), rgb(0.89, 0.29, 0.29), white(1), rgb(0.96, 0.75, 0.82)]
    const s = seeded(seed + 99)
    for (let i = 0; i < Math.floor(40 * sprinkles); i++) {
      const a = s() * Math.PI * 2, d = Math.sqrt(s()) * r * 0.85
      c.save()
      c.translate(Math.cos(a) * d, Math.sin(a) * d)
      c.rotate(s() * Math.PI)
      c.fillStyle = css(cols[i % cols.length])
      if (i % 5 === 0) {
        const h = new Path2D()
        heartPath(h, 0, 0, r * 0.07)
        c.fill(h)
      } else c.fillRect(-r * 0.06, -r * 0.018, r * 0.12, r * 0.036)
      c.restore()
    }
  }
  c.restore()
}

/** a cookie of kind `id`, baked `p` (0 raw … 1 well done), lying at (x, y), radius `baseR`, seen from above at an
 * angle (`squash` 1 = straight from above) */
export function drawCookie(c: CanvasRenderingContext2D, id: string, p: number, x: number, y: number, baseR: number, o: { sprinkles?: number; seed?: number; squash?: number } = {}) {
  const squash = o.squash ?? 0.6, seed = o.seed ?? 7
  const wide = baseR * (0.74 + 0.26 * Math.min(1, p * 1.6))
  const puff = Math.sin(Math.min(1, p * 1.2) * Math.PI * 0.6)
  const high = (baseR * (0.13 + 0.05 * puff)) / squash
  c.save()
  c.translate(x, y)
  c.scale(1, squash)
  light(c, 0, high + wide * 0.1, wide * 1.12, [[0, white(0, 0.45)], [0.8, white(0, 0.28)], [1, white(0, 0)]])
  const brown = rgb(0.32, 0.17, 0.06)
  for (let i = 10; i >= 0; i--) {
    const q = i / 10
    const round = Math.sin(Math.acos(1 - q))
    const k = 1 - 0.05 * (1 - round) - 0.03 * q
    c.fillStyle = css(mix(dough(p, true), brown, 0.08 + 0.3 * q))
    c.fill(outline(id, 0, high * q, wide * k, p, seed))
  }
  top(c, id, p, wide * 0.95, o.sprinkles ?? 0, seed)
  c.restore()
}

/** today's tray: one cookie for each focus session (pale when it was stopped early) */
export const trayHeight = (n: number, width: number) => (Math.max(1, Math.ceil(n / 4)) * ((width - 48) / 4) * 0.86 + 44)
export function drawTray(c: CanvasRenderingContext2D, cookies: { kind: string; done: boolean }[], width: number, height: number) {
  roundRect(c, 6, 9, width - 12, height - 12, 20, hx(0x5c534c))
  roundRect(c, 6, 6, width - 12, height - 12, 20, hx(0x9a8f85))
  roundRect(c, 16, 16, width - 32, height - 32, 12, hx(0xf2dfc2))
  const cell = (width - 48) / 4
  cookies.forEach((k, i) => drawCookie(c, k.kind, k.done ? 1 : 0.18, 24 + cell * ((i % 4) + 0.5), 20 + cell * 0.86 * (Math.floor(i / 4) + 0.5), cell * 0.38, { seed: i * 13 + 5, squash: 0.8 }))
}
