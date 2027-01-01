/* The focus rooms' pictures, all original and drawn in code, the same as on the iPad and iPhone
 * (Shell/FocusScenes.swift, ShellCafe.swift, FocusBig.swift): the Timer's dial, the Cookie oven, the Café and the
 * study's screen. Every room is seen through the same round window (a 1000 × 1000 box); on a big room (full screen)
 * only the parts that live are drawn, on top of the room's own picture (features/cafe/bigRooms.ts). */
import { drawCookie } from './cookie'
import { alpha, box, css, ellipse, hx, light, lines, mix, poly, rect, roundRect, shade, stroke, white, type RGBA } from './paint'
import type { Phase, Room } from './logic'

export interface Scene {
  room: Room
  phase: Phase
  /** 0…1 of the session gone */
  progress: number
  cookie: string
  sprinkles: number
  seed: number
  drink: string
  name: string
  rain: boolean
  fire: boolean
  hour: number
  /** Study with me: the video's picture (when it has arrived) and whether it plays */
  picture?: HTMLImageElement | null
  playing: boolean
}
export interface Look {
  text: RGBA
  bg: RGBA
  dark: boolean
  /** the Timer's ring: the chosen colour or the theme's */
  ring: RGBA
}

const isBreak = (p: Phase) => p === 'onBreak' || p === 'breakPaused'
const out = (s: Scene) => s.phase === 'finished' || isBreak(s.phase)

/** the Timer's dial: 60 fine ticks and an even ring of the time that's left */
function dial(c: CanvasRenderingContext2D, s: Scene, t: Look) {
  const col = isBreak(s.phase) ? hx(t.dark ? 0x60be8c : 0x469669) : t.ring
  const at = (a: number, r: number): [number, number] => [500 + Math.cos(a) * r, 500 + Math.sin(a) * r]
  for (let i = 0; i < 60; i++) {
    const a = (i / 60) * Math.PI * 2 - Math.PI / 2
    const big = i % 5 === 0
    stroke(c, alpha(t.text, big ? 0.42 : 0.18), big ? 5 : 3.5)
    lines(c, [at(a, big ? 372 : 384), at(a, 402)])
  }
  stroke(c, alpha(t.text, 0.08), 26)
  c.beginPath()
  c.arc(500, 500, 470, 0, Math.PI * 2)
  c.stroke()
  const done = s.phase === 'finished'
  const left = done ? 1 : Math.max(0, Math.min(1, 1 - s.progress))
  const from = -Math.PI / 2
  const to = from + Math.PI * 2 * left
  if (!done && left > 0.001) {
    c.fillStyle = css(alpha(col, 0.13))
    c.beginPath()
    if (left > 0.999) c.arc(500, 500, 350, 0, Math.PI * 2)
    else {
      c.moveTo(500, 500)
      c.arc(500, 500, 350, from, to)
      c.closePath()
    }
    c.fill()
  }
  stroke(c, col, 26)
  if (left > 0.0005) {
    c.beginPath()
    c.arc(500, 500, 470, from, left > 0.999 ? from + Math.PI * 2 : to)
    c.stroke()
  }
  if (done) {
    stroke(c, col, 34)
    c.lineJoin = 'round'
    lines(c, [[385, 510], [465, 590], [625, 420]])
  } else {
    stroke(c, col, 9)
    lines(c, [[500, 500], at(to, 330)])
    ellipse(c, 500, 500, 22, 22, col)
    ellipse(c, 500, 500, 8, 8, t.bg)
  }
}

/** the round window every room is seen through */
function windowed(c: CanvasRenderingContext2D, rim: RGBA, inside: () => void) {
  ellipse(c, 500, 500, 500, 500, rim)
  c.save()
  c.beginPath()
  c.arc(500, 500, 462, 0, Math.PI * 2)
  c.clip()
  inside()
  c.restore()
  const ring = (r: number, col: RGBA, w: number) => {
    stroke(c, col, w)
    c.beginPath()
    c.arc(500, 500, r, 0, Math.PI * 2)
    c.stroke()
  }
  ring(460, white(0, 0.18), 10)
  ring(498, white(1, 0.35), 3)
}

const ENAMEL = hx(0xeadfd0)

function tray(y: number) {
  const p = new Path2D()
  p.moveTo(212, y - 230)
  p.quadraticCurveTo(190, y - 230, 184, y - 210)
  p.lineTo(112, y - 26)
  p.quadraticCurveTo(104, y, 136, y)
  p.lineTo(864, y)
  p.quadraticCurveTo(896, y, 888, y - 26)
  p.lineTo(816, y - 210)
  p.quadraticCurveTo(810, y - 230, 788, y - 230)
  p.closePath()
  return p
}

/** through the oven's door: the cookie on its tray, the light warmer while it bakes */
function oven(c: CanvasRenderingContext2D, s: Scene) {
  const lit = s.phase === 'running' ? 1 : s.phase === 'paused' ? 0.55 : 0.35
  windowed(c, ENAMEL, () => {
    shade(c, box(0, 0, 1000, 1000), 0, 1000, [[0, mix(hx(0x211712), hx(0x4d2614), lit)], [0.6, mix(hx(0x33211a), hx(0x85401c), lit)], [1, mix(hx(0x291a14), hx(0x9e4517), lit)]])
    roundRect(c, 170, 150, 660, 430, 40, [255, 184, 107, 0.05 + 0.07 * lit])
    const lamp: RGBA = [255, 209, 133, 1]
    light(c, 500, 120, 620, [[0, alpha(lamp, 0.34 * lit + 0.1)], [1, alpha(lamp, 0)]])
    stroke(c, [255, 219, 179, 0.13], 7)
    for (const y of [330, 470]) {
      lines(c, [[40, y + 40], [172, y]])
      lines(c, [[960, y + 40], [828, y]])
    }
    const heat: RGBA = [255, 128, 41, 1]
    light(c, 500, 985, 560, [[0, alpha(heat, 0.75 * lit)], [1, alpha(heat, 0)]])
    stroke(c, mix(hx(0x593326), hx(0xff8c33), lit), 16)
    lines(c, [[230, 892], [770, 892]])
    stroke(c, [224, 204, 186, 0.45], 7)
    for (let i = 0; i < 13; i++) {
      const x = i * 70 - 420
      lines(c, [[500 + x * 0.86, 560], [500 + x * 1.2, 842]])
    }
    stroke(c, [235, 217, 199, 0.6], 10)
    lines(c, [[0, 846], [1000, 846]])
    c.fillStyle = css(hx(0x4e4640))
    c.fill(tray(826))
    c.fillStyle = css(hx(0x857a71))
    c.fill(tray(806))
    shade(c, poly([[232, 594], [768, 594], [836, 782], [164, 782]]), 594, 782, [[0, mix(hx(0xb89e80), hx(0xf2c78c), lit)], [1, mix(hx(0xccb394), hx(0xffdea8), lit)]])
    drawCookie(c, s.cookie, s.progress, 500, 668, 214, { seed: s.seed, squash: 0.56 })
    c.save()
    c.translate(230, 210)
    c.rotate(-0.62)
    roundRect(c, -150, -34, 300, 40, 20, white(1, 0.1))
    roundRect(c, -95, 28, 190, 20, 10, white(1, 0.07))
    c.restore()
  })
}

/** out of the oven, cooling on a plate (on a break a tap decorates it) */
function counter(c: CanvasRenderingContext2D, s: Scene) {
  windowed(c, ENAMEL, () => {
    shade(c, box(0, 0, 1000, 1000), 0, 600, [[0, hx(0xf6e7d2)], [1, hx(0xf0d9bb)]])
    stroke(c, [191, 150, 110, 0.2], 4, 'butt')
    for (let r = 0; r < 5; r++) {
      const y = 80 + r * 96
      lines(c, [[0, y], [1000, y]])
      for (let x = r % 2 === 0 ? 80 : 0; x < 1000; x += 160) lines(c, [[x, y], [x, y + 96]])
    }
    shade(c, box(0, 560, 1000, 440), 560, 1000, [[0, hx(0xb98254)], [1, hx(0x8f5c37)]])
    rect(c, 0, 560, 1000, 7, [255, 235, 204, 0.35])
    ellipse(c, 500, 742, 352, 172, [61, 31, 10, 0.28])
    ellipse(c, 500, 724, 344, 164, hx(0xfbf7f0))
    ellipse(c, 500, 722, 270, 126, hx(0xece3d5))
    ellipse(c, 500, 727, 264, 121, hx(0xf8f3ea))
    drawCookie(c, s.cookie, 1, 500, 690, 206, { sprinkles: isBreak(s.phase) ? s.sprinkles : 0, seed: s.seed, squash: 0.6 })
  })
}

/** what the café's window looks out on, by the real time of day */
function sky(hour: number) {
  if (hour >= 5 && hour < 10) return { top: hx(0xffd9b0), low: hx(0xcfe6f5), night: false, dusk: false }
  if (hour >= 10 && hour < 17) return { top: hx(0xa9d3f2), low: hx(0xeaf5fb), night: false, dusk: false }
  if (hour >= 17 && hour < 19) return { top: hx(0xf59a78), low: hx(0xffdc9a), night: false, dusk: true }
  return { top: hx(0x131d3f), low: hx(0x35447a), night: true, dusk: false }
}

function street(c: CanvasRenderingContext2D, top: RGBA, low: RGBA, n: boolean, dusk: boolean, rain: boolean) {
  shade(c, box(110, 120, 780, 470), 120, 590, [[0, top], [1, low]])
  if (n) {
    ellipse(c, 730, 210, 30, 30, hx(0xf6efcf))
    ellipse(c, 743, 202, 26, 26, top)
    for (let i = 0; i < 24; i++) {
      const r = i % 3 === 0 ? 3.2 : 2
      ellipse(c, 130 + ((i * 137) % 740), 140 + ((i * 53) % 190), r, r, white(1, 0.75))
    }
  } else ellipse(c, dusk ? 440 : 750, dusk ? 440 : 225, 44, 44, hx(0xfff8d6, 0.9))
  const far = n ? hx(0x232d57) : dusk ? hx(0xc98079) : hx(0xc3d2de)
  const near = n ? hx(0x1b2447) : dusk ? hx(0xa9636a) : hx(0xa9bccb)
  for (const [x, y, w] of [[110, 410, 120], [330, 380, 110], [560, 400, 130], [790, 370, 110]]) rect(c, x, y, w, 240, far)
  ;[[215, 450, 130], [440, 440, 125], [680, 455, 120]].forEach(([x, y, w], i) => {
    rect(c, x, y, w, 200, near)
    for (let r = 0; r < 3; r++)
      for (let q = 0; q < 4; q++) {
        const on = (r + q + i) % 3 !== 0
        rect(c, x + 14 + q * 28, y + 18 + r * 38, 13, 18, n ? (on ? hx(0xffd678, 0.85) : white(1, 0.06)) : white(1, 0.35))
      }
  })
  for (const [x, y, r] of [[180, 560, 64], [262, 580, 46], [770, 560, 70], [860, 585, 50]]) ellipse(c, x, y, r, r, n ? hx(0x1c3a30) : hx(0x7fae86))
  if (!rain) return
  stroke(c, [235, 245, 252, 0.55], 4)
  for (let i = 0; i < 60; i++) {
    const x = 110 + ((i * 97) % 780), y = 120 + ((i * 61) % 470)
    lines(c, [[x, y], [x - 9, y + 34]])
  }
}

function table(c: CanvasRenderingContext2D, n: boolean) {
  const p = new Path2D()
  p.moveTo(0, 668)
  p.quadraticCurveTo(500, 610, 1000, 668)
  p.lineTo(1000, 1000)
  p.lineTo(0, 1000)
  p.closePath()
  shade(c, p, 630, 1000, [[0, n ? hx(0x7b5135) : hx(0xb9814f)], [1, n ? hx(0x4c2f1e) : hx(0x8a5835)]])
  stroke(c, [255, 224, 186, 0.35], 6)
  c.beginPath()
  c.moveTo(0, 670)
  c.quadraticCurveTo(500, 612, 1000, 670)
  c.stroke()
}

function pot(c: CanvasRenderingContext2D, n: boolean) {
  const p = new Path2D()
  p.moveTo(196, 712)
  p.lineTo(292, 712)
  p.lineTo(280, 800)
  p.quadraticCurveTo(244, 810, 208, 800)
  p.closePath()
  c.fillStyle = css(n ? hx(0xa8583f) : hx(0xc8694f))
  c.fill(p)
  ;[[-74, -120], [70, -112], [-24, -168], [34, -160], [-104, -56], [100, -52]].forEach(([dx, dy], i) => {
    const x = 244, y = 712
    c.beginPath()
    c.moveTo(x, y)
    c.quadraticCurveTo(x + dx * 0.1, y + dy * 0.9, x + dx, y + dy)
    c.quadraticCurveTo(x + dx * 0.9, y + dy * 0.25, x, y)
    c.fillStyle = css(i % 2 ? hx(0x4f9a63) : hx(0x3e8453))
    c.fill()
  })
}

function candle(c: CanvasRenderingContext2D) {
  light(c, 770, 716, 190, [[0, hx(0xffbe5a, 0.6)], [1, hx(0xffbe5a, 0)]])
  roundRect(c, 742, 730, 56, 74, 12, hx(0xfff0d7, 0.8))
  c.beginPath()
  c.moveTo(770, 672)
  c.quadraticCurveTo(796, 716, 770, 732)
  c.quadraticCurveTo(744, 716, 770, 672)
  c.fillStyle = css(hx(0xffc45a))
  c.fill()
}

function cafe(c: CanvasRenderingContext2D, s: Scene) {
  const k = sky(s.hour), n = k.night
  windowed(c, n ? hx(0x4a3529) : hx(0x8a5f41), () => {
    rect(c, 0, 0, 1000, 1000, n ? hx(0x4b382d) : hx(0xe9d6bd))
    const glass = new Path2D()
    glass.roundRect(110, 120, 780, 470, 26)
    c.save()
    c.clip(glass)
    street(c, k.top, k.low, n, k.dusk, s.rain)
    c.restore()
    stroke(c, n ? hx(0x2c1e17) : hx(0xfbf5ea), 24, 'butt')
    c.stroke(glass)
    c.lineWidth = 16
    lines(c, [[330, 120], [330, 590]])
    lines(c, [[670, 120], [670, 590]])
    stroke(c, hx(0x3a322c), 5, 'butt')
    lines(c, [[500, 0], [500, 120]])
    if (n || k.dusk) light(c, 500, 200, 420, [[0, hx(0xffd682, 0.55)], [1, hx(0xffd682, 0)]])
    const lamp = new Path2D()
    lamp.moveTo(420, 196)
    lamp.quadraticCurveTo(428, 104, 500, 104)
    lamp.quadraticCurveTo(572, 104, 580, 196)
    lamp.closePath()
    c.fillStyle = css(hx(0x3f4a43))
    c.fill(lamp)
    ellipse(c, 500, 196, 80, 14, n ? hx(0xffe9b0) : hx(0x566259))
    table(c, n)
    pot(c, n)
    if (s.fire) candle(c)
    drawCup(c, s.drink, out(s) ? 0 : 1 - s.progress, s.name, 520, 850)
  })
}

/* ---- the clear glass cup, so you can see how much is left (ShellCafe.swift) ---- */

type Shape = 'glass' | 'mug' | 'cup'
interface Drink { shape: Shape; layers: [number, number][]; top: number }
function drinkOf(id: string): Drink {
  switch (id) {
    case 'americano': return { shape: 'mug', layers: [[0x3b2416, 1]], top: 0x8a5a34 }
    case 'matcha': return { shape: 'glass', layers: [[0x7fae62, 0.62], [0xd5e7bd, 1]], top: 0xeaf3da }
    case 'cappuccino': return { shape: 'cup', layers: [[0x7a4a2b, 0.6], [0xd9b48c, 1]], top: 0xfbf1e3 }
    case 'mocha': return { shape: 'mug', layers: [[0x43251a, 0.7], [0x7c4c33, 1]], top: 0xfff6ec }
    case 'thaitea': return { shape: 'glass', layers: [[0xc8581f, 0.7], [0xf2c79a, 1]], top: 0xfbe9d3 }
    case 'cocoa': return { shape: 'mug', layers: [[0x5a3322, 1]], top: 0xf7e6d4 }
    case 'bluepea': return { shape: 'glass', layers: [[0x3b4fb8, 0.45], [0x7a62c9, 0.72], [0xd9a6d8, 1]], top: 0xf0ddf2 }
    case 'strawberry': return { shape: 'glass', layers: [[0xe4586b, 0.35], [0xf6a9b6, 0.7], [0xfdebec, 1]], top: 0xfff5f6 }
    case 'lemontea': return { shape: 'glass', layers: [[0xb0561c, 0.6], [0xe39a3b, 1]], top: 0xf6c871 }
    case 'blacktea': return { shape: 'cup', layers: [[0xb05a1e, 1]], top: 0xc9742f }
    default: return { shape: 'glass', layers: [[0x5f3a22, 0.26], [0xc4966a, 0.55], [0xecd6ba, 1]], top: 0xfdf6ea }
  }
}
export const coldDrink = (id: string) => ['thaitea', 'bluepea', 'strawberry', 'lemontea'].includes(id)
const CUPS = { glass: { w: 112, b: 80, h: 300, k: 1.02 }, mug: { w: 128, b: 112, h: 236, k: 1.14 }, cup: { w: 158, b: 84, h: 178, k: 1.12 } }
export const cupHeight = (id: string) => CUPS[drinkOf(id).shape].h * CUPS[drinkOf(id).shape].k

function cupBody(shape: Shape, z: (typeof CUPS)['glass'], inset: number) {
  const w = z.w - inset, b = z.b - inset, top = -z.h, foot = -inset * 1.3
  const p = new Path2D()
  p.moveTo(-w, top)
  if (shape === 'cup') {
    p.bezierCurveTo(-w, foot - z.h * 0.35, -b * 1.15, foot, -b * 0.7, foot)
    p.lineTo(b * 0.7, foot)
    p.bezierCurveTo(b * 1.15, foot, w, foot - z.h * 0.35, w, top)
  } else {
    p.lineTo(-b, foot - 26)
    p.quadraticCurveTo(-b, foot, -b + 26, foot)
    p.lineTo(b - 26, foot)
    p.quadraticCurveTo(b, foot, b, foot - 26)
    p.lineTo(w, top)
  }
  p.closePath()
  return p
}

/** `fill` 1 full … 0 empty; it stands at (x, y), the middle of its foot */
export function drawCup(c: CanvasRenderingContext2D, id: string, fill: number, name: string, x: number, y: number, scale = 1) {
  const d = drinkOf(id), z = CUPS[d.shape]
  const isCup = d.shape === 'cup'
  const f = Math.max(0, Math.min(1, fill))
  c.save()
  c.translate(x, y)
  c.scale(z.k * scale, z.k * scale)
  c.save()
  c.translate(0, 4)
  c.scale(1, 30 / (z.w * 1.7))
  light(c, 0, 0, z.w * 1.7, [[0, hx(0x281206, 0.45)], [1, hx(0x281206, 0)]])
  c.restore()
  if (isCup) {
    ellipse(c, 0, 8, 210, 34, hx(0xd9cfc2))
    ellipse(c, 0, 0, 210, 34, hx(0xf8f3ea))
    ellipse(c, 0, 0, 120, 18, hx(0xe6ddcf))
  }
  if (d.shape !== 'glass') {
    const handle = new Path2D()
    handle.moveTo(z.w - 6, -z.h * 0.8)
    handle.bezierCurveTo(z.w + 92, -z.h * 0.86, z.w + 84, -z.h * 0.26, (z.w + z.b) / 2, -z.h * 0.26)
    stroke(c, white(1, 0.55), 22)
    c.stroke(handle)
    stroke(c, hx(0x785a46, 0.22), 6)
    c.stroke(handle)
  }
  const outer = cupBody(d.shape, z, 0), inner = cupBody(d.shape, z, 12)
  c.fillStyle = css(white(1, 0.34))
  c.fill(outer)
  c.save()
  c.clip(inner)
  const bottom = -15, full = z.h * 0.86
  const level = bottom - full * f
  let from = 0
  for (const [col, to] of d.layers) {
    const a = Math.max(bottom - full * to, level), e = bottom - full * from
    if (a < e) rect(c, -200, a, 400, e - a + 1, hx(col))
    from = to
  }
  const half = (yy: number) => {
    const t = -yy / z.h
    return isCup ? (z.w - 12) * Math.min(1, 0.62 + 0.5 * t) : z.b - 12 + (z.w - z.b) * t
  }
  if (f > 0.02) {
    ellipse(c, 0, level, half(level) + 4, 15, hx(d.top))
    ellipse(c, 0, level + 2, half(level) * 0.8, 9, white(1, 0.18))
  } else ellipse(c, 0, bottom, z.b * 0.5, 6, hx(d.layers[0][0], 0.5))
  if (f < 0.9) {
    stroke(c, hx(0x785032, 0.22), 3)
    c.beginPath()
    c.ellipse(0, bottom - full, half(bottom - full), 13, 0, 0, Math.PI * 2)
    c.stroke()
  }
  roundRect(c, -z.w * 0.76, -z.h * 0.92, 16, z.h * 0.72, 8, white(1, 0.34))
  c.restore()
  stroke(c, white(1, 0.75), 5)
  c.lineJoin = 'round'
  c.stroke(outer)
  c.strokeStyle = css(white(1, 0.9))
  c.beginPath()
  c.ellipse(0, -z.h, z.w, 15, 0, 0, Math.PI * 2)
  c.stroke()
  if (name) {
    // your name on the glass, in a white marker
    c.font = '700 38px "Noteworthy", "Mali", "Itim", cursive'
    c.textAlign = 'center'
    c.textBaseline = 'middle'
    c.fillStyle = css(white(1, 0.95))
    c.shadowColor = 'rgba(0,0,0,0.35)'
    c.shadowBlur = 3
    c.fillText(name.length > 11 ? name.slice(0, 10) + '…' : name, 0, -z.h * 0.46)
  }
  c.restore()
}

/* ---- the study's screen ---- */

/** the study's screen, with your video's picture until it plays */
export function drawScreen(c: CanvasRenderingContext2D, s: Scene, x: number, y: number, w: number, h: number) {
  const edge = w * 0.016
  const mid = x + w / 2
  roundRect(c, mid - w * 0.05, y + h, w * 0.1, w * 0.045, 2, hx(0x23212b))
  roundRect(c, mid - w * 0.15, y + h + w * 0.036, w * 0.3, w * 0.014, 4, hx(0x2d2a36))
  roundRect(c, x, y, w, h, edge * 1.6, hx(0x17151e))
  const ix = x + edge, iy = y + edge, iw = w - edge * 2, ih = h - edge * 2
  const cx = ix + iw / 2, cy = iy + ih / 2
  const inside = new Path2D()
  inside.roundRect(ix, iy, iw, ih, edge)
  c.save()
  c.clip(inside)
  const img = s.picture
  if (img && img.complete && img.naturalWidth > 0) {
    const k = Math.max(iw / img.naturalWidth, ih / img.naturalHeight)
    const pw = img.naturalWidth * k, ph = img.naturalHeight * k
    c.drawImage(img, cx - pw / 2, cy - ph / 2, pw, ph)
    rect(c, ix, iy, iw, ih, white(0, 0.28))
  } else shade(c, box(ix, iy, iw, ih), iy, iy + ih, [[0, hx(0x4a3f7a)], [1, hx(0x241d42)]])
  const k = Math.min(iw, ih) * 0.13
  ellipse(c, cx, cy, k, k, white(1, 0.92))
  if (s.playing) for (const dx of [-0.36, 0.1]) roundRect(c, cx + k * dx, cy - k * 0.42, k * 0.26, k * 0.84, k * 0.06, hx(0x2a2440))
  else {
    c.fillStyle = css(hx(0x2a2440))
    c.fill(poly([[cx - k * 0.3, cy - k * 0.46], [cx + k * 0.52, cy], [cx - k * 0.3, cy + k * 0.46]]))
  }
  c.restore()
}

function study(c: CanvasRenderingContext2D, s: Scene) {
  windowed(c, hx(0x3b3352), () => {
    shade(c, box(0, 0, 1000, 1000), 0, 1000, [[0, hx(0x2a2146)], [1, hx(0x43305a)]])
    light(c, 500, 430, 560, [[0, hx(0x8f7bff, 0.55)], [1, hx(0x8f7bff, 0)]])
    shade(c, box(0, 730, 1000, 270), 730, 1000, [[0, hx(0x7a4f38)], [1, hx(0x412820)]])
    drawScreen(c, s, 170, 270, 660, 371)
    roundRect(c, 120, 770, 170, 34, 8, hx(0x5b86ad))
    roundRect(c, 134, 738, 150, 32, 8, hx(0xe0b25c))
    roundRect(c, 736, 716, 92, 92, 16, hx(0xf4eadb))
    ellipse(c, 782, 718, 44, 11, hx(0x6b4027))
  })
}

/** a whole round picture in a square of `size` at (x, y) */
export function drawScene(c: CanvasRenderingContext2D, s: Scene, t: Look, x: number, y: number, size: number) {
  c.save()
  c.translate(x, y)
  c.scale(size / 1000, size / 1000)
  if (s.room === 'timer') dial(c, s, t)
  else if (s.room === 'cookie') (out(s) ? counter : oven)(c, s)
  else if (s.room === 'cafe') cafe(c, s)
  else study(c, s)
  c.restore()
}

/* ---- the big rooms (FocusBig.swift) ---- */

export interface Big {
  /** the picture's box: its width, and the line the things stand on */
  w: number
  foot: number
  page: { w: number; h: number }
  /** the oven's window on the page's picture (features/cafe/bigRooms.ts ovenPlaces) */
  oven: { w: number; h: number }
}

/** the big screen of the study: 16 to 9 */
export function screenRect(w: number, foot: number) {
  const room = foot - 34
  const sw = Math.min(w - 24, (room * 16) / 9)
  const sh = (sw * 9) / 16
  return { x: w / 2 - sw / 2, y: foot - 26 - sh, w: sw, h: sh }
}

function bigOven(c: CanvasRenderingContext2D, s: Scene, wx: number, wy: number, ww: number, wh: number) {
  const isOut = out(s)
  const on = s.phase === 'running' || s.phase === 'paused'
  const glass = new Path2D()
  glass.roundRect(wx, wy, ww, wh, ww * 0.032)
  const mx = wx + ww / 2
  c.save()
  c.clip(glass)
  const warm = isOut ? 0 : on ? 0.65 + 0.35 * Math.min(1, s.progress * 2) : 0.35
  rect(c, wx, wy, ww, wh, mix(hx(0x24120b), hx(0x7a3614), warm))
  if (warm > 0) {
    light(c, mx, wy + wh, ww * 0.62, [[0, hx(0xffb45a, 0.75 * warm)], [1, hx(0xffb45a, 0)]])
    light(c, mx, wy, ww * 0.4, [[0, hx(0xffd79a, 0.45 * warm)], [1, hx(0xffd79a, 0)]])
  }
  stroke(c, hx(0xe6c9a8, isOut ? 0.25 : 0.5), Math.max(2, ww * 0.006))
  for (const f of [0.36, 0.8]) lines(c, [[wx, wy + wh * f], [wx + ww, wy + wh * f]])
  c.lineWidth = Math.max(1.5, ww * 0.003)
  for (let x = wx + ww * 0.05; x < wx + ww; x += ww * 0.05) {
    const y = wy + wh * 0.8
    lines(c, [[x, y], [x + (x - mx) * 0.06, y + wh * 0.07]])
  }
  if (!isOut) {
    const y = wy + wh * 0.8
    roundRect(c, mx - ww * 0.34, y - wh * 0.075, ww * 0.68, wh * 0.075, 5, hx(0xb9a898))
    ellipse(c, mx, y - wh * 0.07, ww * 0.33, wh * 0.055, hx(0xe9d9c4))
    drawCookie(c, s.cookie, s.phase === 'ready' ? 0 : s.progress, mx, y - wh * 0.17, wh * 0.38, { seed: s.seed })
  }
  c.fillStyle = css(white(1, 0.06))
  c.fill(poly([[wx + ww * 0.08, wy], [wx + ww * 0.26, wy], [wx + ww * 0.1, wy + wh], [wx - ww * 0.08, wy + wh]]))
  c.restore()
  if (!isOut) return
  const my = wy + wh * 0.6, r = wh * 0.38
  ellipse(c, mx, my + r * 0.62, r * 1.95, r * 0.86, hx(0x000000, 0.22))
  ellipse(c, mx, my + r * 0.46, r * 1.9, r * 0.84, hx(0xe9e2d8))
  ellipse(c, mx, my + r * 0.4, r * 1.9, r * 0.84, hx(0xfffdf8))
  ellipse(c, mx, my + r * 0.42, r * 1.45, r * 0.62, hx(0xf1eae0))
  drawCookie(c, s.cookie, 1, mx, my + r * 0.12, r, { sprinkles: s.sprinkles, seed: s.seed })
}

export function drawBig(c: CanvasRenderingContext2D, s: Scene, t: Look, g: Big) {
  const u = Math.min(g.page.w, g.page.h) / 1000
  const mid = g.w / 2
  if (s.room === 'cafe') {
    const tall = Math.min(g.foot * 0.6, 390 * u)
    drawCup(c, s.drink, out(s) ? 0 : 1 - s.progress, s.name, mid, g.foot, tall / 306)
  } else if (s.room === 'cookie') bigOven(c, s, mid - g.oven.w / 2, g.foot - g.oven.h, g.oven.w, g.oven.h)
  else if (s.room === 'timer') {
    const d = Math.min(g.w, g.foot - 6)
    ellipse(c, mid, g.foot - d / 2, d / 2, d / 2, [10, 18, 41, 0.34])
    drawScene(c, s, t, mid - d / 2, g.foot - d, d)
  } else {
    const r = screenRect(g.w, g.foot)
    drawScreen(c, s, r.x, r.y, r.w, r.h)
  }
}

/** where steam rises (in the picture's own points), or null. `g` null: the round window of `size` */
export function steam(s: Scene, g: Big | null, size: number): { x: number; y: number; height: number; k: number } | null {
  if (s.room === 'timer' || s.room === 'video') return null
  if (!g) {
    const k = size / 1000
    const at = (x: number, y: number, height: number) => ({ x: x * k, y: y * k, height: height * k, k })
    if (s.room === 'cookie') {
      if (s.phase === 'finished' || (isBreak(s.phase) && s.sprinkles === 0)) return at(500, 580, 250)
      return s.phase === 'running' && s.progress > 0.03 ? at(500, 530, 200) : null
    }
    return s.phase === 'running' && s.progress < 0.92 ? at(520, 836 - cupHeight(s.drink), 170) : null
  }
  const u = Math.min(g.page.w, g.page.h) / 1000
  const x = g.w / 2
  if (s.room === 'cafe') {
    if (!(s.phase === 'running' || s.phase === 'ready') || s.progress >= 0.92 || coldDrink(s.drink)) return null
    const tall = Math.min(g.foot * 0.6, 390 * u)
    return { x, y: g.foot - (cupHeight(s.drink) * tall) / 306 - 8, height: 120 * u, k: u * 1.1 }
  }
  const top = g.foot - g.oven.h
  if (s.phase === 'finished' || (isBreak(s.phase) && s.sprinkles === 0)) return { x, y: top + g.oven.h * 0.32, height: 130 * u, k: u }
  return s.phase === 'running' && s.progress > 0.02 ? { x, y: top + g.oven.h * 0.42, height: 70 * u, k: u * 0.8 } : null
}

/** before the big room's picture is there: the room's own colour */
export function tint(room: Room, hour: number) {
  const night = hour < 5 || hour >= 19
  const t: Record<Room, [number, number]> = { timer: [0x1b2a5c, 0xb9dcf7], cookie: [0x5b463a, 0xf7e8d5], cafe: [0x40302a, 0xefe0cb], video: [0x2f2338, 0xe0d0b8] }
  return css(hx(t[room][night ? 0 : 1]))
}
