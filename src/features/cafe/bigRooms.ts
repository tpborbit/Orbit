/* The big rooms of the iPad's Focus page (full screen): the café, the kitchen, the view from the window (Timer) and
 * the study (Study with me). All original, drawn in code as one SVG for the exact size of the screen, so nothing is
 * cropped when the iPad is turned. The parts that live (the cup, the cookie and the oven's light, the dial, the video)
 * are drawn by the iPad on top (Shell/FocusBig.swift); `base` is the line they stand on. */
import { PATRONS, type Patron } from './people'

export type BigRoom = 'timer' | 'cookie' | 'cafe' | 'study'
export type DayPart = 'morning' | 'day' | 'sunset' | 'night'
export const dayPart = (h: number): DayPart => (h >= 5 && h < 10 ? 'morning' : h >= 10 && h < 17 ? 'day' : h >= 17 && h < 19 ? 'sunset' : 'night')

export interface BigRoomSpec {
  room: BigRoom
  w: number
  h: number
  /** where the cup, the oven's window or the screen stands */
  base: number
  part: DayPart
  rain?: boolean
}

const SKY: Record<DayPart, [string, string, string]> = {
  morning: ['#ffd3a8', '#ffe9d2', '#cfe8f7'],
  day: ['#7fbdf2', '#b9dcf7', '#eaf6ff'],
  sunset: ['#6d5a9c', '#f0876a', '#ffd48a'],
  night: ['#0b1433', '#1b2a5c', '#3a4a86'],
}

/** the same picture every time: a small seeded random */
function seeded(seed: number) {
  let s = seed
  return () => {
    s = (s * 16807) % 2147483647
    return s / 2147483647
  }
}
const n = (v: number) => Math.round(v * 10) / 10
const rect = (x: number, y: number, w: number, h: number, fill: string, r = 0, more = '') => `<rect x="${n(x)}" y="${n(y)}" width="${n(Math.max(0, w))}" height="${n(Math.max(0, h))}" ${r ? `rx="${n(r)}" ` : ''}fill="${fill}" ${more}/>`
const oval = (x: number, y: number, rx: number, ry: number, fill: string, more = '') => `<ellipse cx="${n(x)}" cy="${n(y)}" rx="${n(rx)}" ry="${n(ry)}" fill="${fill}" ${more}/>`
const path = (d: string, fill: string, more = '') => `<path d="${d}" fill="${fill}" ${more}/>`
const at = (x: number, y: number, k: number, inside: string, more = '') => `<g transform="translate(${n(x)} ${n(y)}) scale(${Math.round(k * 1000) / 1000}${more})">${inside}</g>`
const vertical = (id: string, stops: string[]) => `<linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1">${stops.map((c, i) => `<stop offset="${i / (stops.length - 1)}" stop-color="${c}"/>`).join('')}</linearGradient>`
const halo = (id: string, color: string, a: number) => `<radialGradient id="${id}"><stop offset="0" stop-color="${color}" stop-opacity="${a}"/><stop offset="1" stop-color="${color}" stop-opacity="0"/></radialGradient>`

/** the street outside: sky, sun or moon, houses, trees and rain, inside a box */
function street(x: number, y: number, w: number, h: number, u: number, part: DayPart, rain: boolean) {
  const night = part === 'night'
  const r = seeded(4217)
  let o = rect(x, y, w, h, 'url(#sky)')
  if (night) {
    for (let i = 0; i < 46; i++) o += oval(x + r() * w, y + r() * h * 0.6, (0.8 + r() * 1.5) * u, (0.8 + r() * 1.5) * u, '#fff', `opacity="${n(0.4 + r() * 0.5)}"`)
    o += oval(x + w * 0.78, y + h * 0.2, 90 * u, 90 * u, 'url(#moonlight)') + path(`M${n(x + w * 0.78)} ${n(y + h * 0.2 - 26 * u)} a${n(26 * u)} ${n(26 * u)} 0 1 0 ${n(24 * u)} ${n(36 * u)} a${n(21 * u)} ${n(21 * u)} 0 1 1 ${n(-24 * u)} ${n(-36 * u)} z`, '#fbf3cf')
  } else {
    const sx = part === 'sunset' ? 0.26 : part === 'morning' ? 0.2 : 0.76, sy = part === 'day' ? 0.18 : 0.46
    o += oval(x + w * sx, y + h * sy, 150 * u, 150 * u, 'url(#sunlight)') + oval(x + w * sx, y + h * sy, 36 * u, 36 * u, '#fff6cf')
    for (const [cx, cy, k] of [[0.18, 0.16, 1], [0.55, 0.1, 0.7], [0.88, 0.32, 0.8]] as const) o += at(x + w * cx, y + h * cy, u * k, path('M-60 14 a22 22 0 0 1 10 -40 a34 34 0 0 1 62 -8 a26 26 0 0 1 40 48 z', '#fff', `opacity="${part === 'sunset' ? 0.35 : 0.75}"`))
  }
  // two rows of houses, the far one paler
  const far = night ? '#1c2a58' : part === 'sunset' ? '#b06f7c' : part === 'morning' ? '#c3cbd8' : '#a9c4db'
  const near = night ? '#141d3f' : part === 'sunset' ? '#7d4a61' : part === 'morning' ? '#93a3b8' : '#7f9cb8'
  for (const [color, low, high, back] of [[far, 0.38, 0.62, true], [near, 0.2, 0.42, false]] as const) {
    let bx = x - 20 * u
    while (bx < x + w) {
      const bw = (64 + r() * 70) * u, bh = h * (low + r() * (high - low))
      o += rect(bx, y + h - bh, bw + 1, bh, color)
      if (r() > 0.6) o += path(`M${n(bx)} ${n(y + h - bh)} l${n(bw / 2)} ${n(-22 * u)} l${n(bw / 2 + 1)} ${n(22 * u)} z`, color)
      const cols = Math.max(1, Math.floor(bw / (22 * u))), rows = Math.floor(bh / (28 * u))
      for (let a = 0; a < rows; a++) for (let b = 0; b < cols; b++) {
        const lit = r() > (back ? 0.55 : 0.42)
        o += rect(bx + (7 + b * 22) * u, y + h - bh + (10 + a * 28) * u, 9 * u, 13 * u, night ? (lit ? '#ffd673' : '#25305c') : '#fff', 1.5 * u, `opacity="${night ? (lit ? (back ? 0.6 : 0.9) : 0.7) : 0.32}"`)
      }
      bx += bw + (r() > 0.7 ? 10 * u : 0)
    }
  }
  const leaf = night ? ['#17352b', '#1f4537'] : part === 'sunset' ? ['#5d6b48', '#76834f'] : ['#5b9a6b', '#74b582']
  for (let tx = x + 50 * u; tx < x + w; tx += (150 + r() * 90) * u) {
    const s = (0.8 + r() * 0.5) * u
    o += rect(tx - 4 * s, y + h - 60 * s, 8 * s, 60 * s, night ? '#120d0a' : '#6b4a33') + oval(tx, y + h - 72 * s, 36 * s, 40 * s, leaf[0]) + oval(tx + 22 * s, y + h - 56 * s, 26 * s, 28 * s, leaf[1]) + oval(tx - 20 * s, y + h - 52 * s, 24 * s, 25 * s, leaf[1])
  }
  if (rain) {
    o += rect(x, y, w, h, '#52627a', 0, 'opacity="0.28"')
    for (let i = 0; i < 130; i++) {
      const rx = x + r() * w, ry = y + r() * h, l = (12 + r() * 16) * u
      o += `<line x1="${n(rx)}" y1="${n(ry)}" x2="${n(rx - l * 0.28)}" y2="${n(ry + l)}" stroke="#e6eff8" stroke-opacity="${n(0.3 + r() * 0.35)}" stroke-width="${n(1.6 * u)}" stroke-linecap="round"/>`
    }
  }
  return o
}

/** a string of small lights that hangs in bows */
function lights(x0: number, x1: number, y: number, u: number, night: boolean, sag = 34) {
  const step = 150 * u, count = Math.max(2, Math.round((x1 - x0) / step)), w = (x1 - x0) / count
  let line = `M${n(x0)} ${n(y)}`, bulbs = ''
  for (let i = 0; i < count; i++) {
    const a = x0 + i * w
    line += ` Q${n(a + w / 2)} ${n(y + sag * 2 * u)} ${n(a + w)} ${n(y)}`
    for (const t of [0.17, 0.5, 0.83]) {
      const bx = a + w * t, by = y + sag * 2 * u * 2 * t * (1 - t)
      if (night) bulbs += oval(bx, by + 8 * u, 26 * u, 26 * u, 'url(#lamp)')
      bulbs += oval(bx, by + 8 * u, 5 * u, 7 * u, '#ffdf94')
    }
  }
  return path(line, 'none', `stroke="${night ? '#20140d' : '#8a6a4c'}" stroke-width="${n(2 * u)}"`) + bulbs
}

/** a pot plant, its foot at (x, y) */
function plant(x: number, y: number, k: number, night: boolean, kind = 0) {
  const a = night ? '#2c6a48' : '#3f8f5a', b = night ? '#37805a' : '#58ab70'
  const pot = path('M-24 0 L24 0 L30 -44 L-30 -44 Z', kind ? '#d9cbb8' : '#c2664b') + rect(-33, -52, 66, 11, kind ? '#e6dac9' : '#d2775b', 3)
  if (kind === 1) return at(x, y, k, [-58, -36, -14, 10, 34, 56].map((t, i) => path(`M0 -50 Q${t * 0.5} -120 ${t} ${-118 - (i % 2) * 34} Q${t * 0.9 + 12} -96 0 -50`, i % 2 ? a : b)).join('') + pot)
  let o = ''
  for (const [dx, dy, r] of [[-34, -96, -38], [32, -100, 34], [-14, -132, -14], [16, -136, 12], [-44, -66, -66], [44, -68, 62]] as const) o += `<g transform="translate(${dx} ${dy}) rotate(${r})">${oval(0, 0, 17, 34, dx > 0 ? b : a)}<path d="M0 -26 L0 30" stroke="#ffffff" stroke-opacity="0.18" stroke-width="2"/></g>`
  return at(x, y, k, path('M0 -50 Q-6 -90 -14 -126 M0 -50 Q8 -92 16 -130 M0 -50 L-40 -68 M0 -50 L40 -70', 'none', `stroke="${a}" stroke-width="5" stroke-linecap="round"`) + o + pot)
}

function hanging(x: number, y: number, k: number, night: boolean) {
  const a = night ? '#2c6a48' : '#4a9a63', b = night ? '#37805a' : '#66b67d'
  let o = path('M0 -400 L0 -30', 'none', 'stroke="#6b5a4a" stroke-width="3"')
  for (const [dx, l] of [[-34, 120], [-18, 168], [0, 96], [18, 150], [34, 108]] as const) {
    o += path(`M${dx * 0.5} 0 Q${dx * 1.5} ${l * 0.4} ${dx} ${l}`, 'none', `stroke="${a}" stroke-width="4"`)
    for (let t = 0.2; t <= 1; t += 0.2) o += oval(dx * (0.7 + t * 0.35) + (Math.round(t * 10) % 4 ? 8 : -8), l * t, 10, 8, t * 10 > 5 ? b : a)
  }
  return at(x, y, k, o + path('M-34 -34 L34 -34 Q34 16 0 16 Q-34 16 -34 -34 Z', '#e8ddcd'))
}

function person(p: Patron, x: number, y: number, k: number, flip: boolean) {
  let o = rect(28, 70, 70, 130, '#4d3424', 14) + path('M38 176 Q36 110 70 104 Q104 110 102 176 Z', p.shirt) + oval(70, 80, 24, 24, p.skin)
  o += path('M60 84 q4 3 8 0 M76 84 q4 3 8 0', 'none', 'stroke="#3a2a22" stroke-width="2" stroke-linecap="round"') + path('M66 94 q4 2.5 8 0', 'none', 'stroke="#a0524a" stroke-width="2" stroke-linecap="round"')
  o += oval(58, 90, 3, 3, '#ff8a7a', 'opacity="0.35"') + oval(86, 90, 3, 3, '#ff8a7a', 'opacity="0.35"') + path(p.long ? 'M44 118 Q42 52 70 52 Q98 52 96 118 Q88 112 90 78 Q84 66 70 65 Q54 66 50 80 Q52 112 44 118 Z' : 'M46 80 Q46 52 70 52 Q96 52 94 82 Q90 66 70 64 Q52 64 46 80 Z', p.hair)
  if (p.prop === 'headphones') o += path('M44 80 Q44 46 70 46 Q96 46 96 80', 'none', 'stroke="#2e2e38" stroke-width="5"') + rect(38, 74, 12, 18, '#2e2e38', 5) + rect(90, 74, 12, 18, '#2e2e38', 5)
  o += path('M92 130 Q118 140 128 150', 'none', `stroke="${p.shirt}" stroke-width="14" stroke-linecap="round"`) + rect(82, 148, 92, 9, '#8a5d3b', 3) + rect(124, 157, 7, 60, '#6d4a30')
  if (p.prop === 'laptop') o += path('M104 148 L150 148 L156 116 L114 116 Z', '#cfd4dd') + rect(100, 146, 58, 4, '#9aa1ad', 2)
  else if (p.prop === 'notebook') o += `<rect x="104" y="141" width="40" height="8" rx="1.5" fill="#fff" transform="rotate(-4 124 145)"/><path d="M140 130 L128 146" stroke="#333" stroke-width="3" stroke-linecap="round"/>`
  else o += path('M104 146 L126 140 L148 146 L148 150 L126 145 L104 150 Z', '#fefaf1') + rect(102, 148, 48, 3, p.prop === 'book' ? '#c24b4b' : '#4b6dc2')
  o += rect(158, 135, 11, 13, '#fff', 2)
  return flip ? `<g transform="translate(${n(x)} ${n(y)}) scale(${n(-k * 100) / 100} ${n(k * 100) / 100})">${o}</g>` : at(x, y, k, o)
}

function cafe({ w, h, base, part, rain }: BigRoomSpec, u: number) {
  const night = part === 'night', wide = w > h
  const edge = base - 64 * u // the table's far edge
  const sill = edge - 150 * u
  const wx = w * 0.055, wy = h * (wide ? 0.115 : 0.105), ww = w - wx * 2
  const wood = night ? ['#6d452b', '#3c2416'] : ['#b9825a', '#7d5133']
  const frame = night ? '#2a1a11' : '#fbf5ea'
  let o = rect(0, 0, w, h, night ? '#40302a' : part === 'sunset' ? '#ecc9a8' : '#efe0cb')
  o += rect(0, sill + 26 * u, w, h, night ? '#2c1e18' : '#bd9470')
  for (let x = 0; x < w; x += 58 * u) o += rect(x, sill + 26 * u, 2.5 * u, 200 * u, night ? '#211510' : '#a87f5c')
  o += `<g clip-path="url(#pane)">${street(wx, wy, ww, sill - wy, u, part, !!rain)}</g>`
  const defs = `<clipPath id="pane"><rect x="${n(wx)}" y="${n(wy)}" width="${n(ww)}" height="${n(sill - wy)}" rx="${n(18 * u)}"/></clipPath>`
  o += rect(wx, wy, ww, sill - wy, 'none', 18 * u, `stroke="${frame}" stroke-width="${n(18 * u)}"`)
  const panes = wide ? 4 : 3
  for (let i = 1; i < panes; i++) o += rect(wx + (ww * i) / panes - 5 * u, wy, 10 * u, sill - wy, frame)
  o += rect(wx, wy + (sill - wy) * 0.24, ww, 8 * u, frame) + rect(wx - 22 * u, sill - 4 * u, ww + 44 * u, 24 * u, frame, 5 * u) + rect(wx - 22 * u, sill + 20 * u, ww + 44 * u, 6 * u, '#000', 0, 'opacity="0.12"')
  // on the sill
  o += plant(wx + ww * 0.08, sill - 2 * u, 0.82 * u, night) + plant(wx + ww * 0.93, sill - 2 * u, 0.86 * u, night, 1)
  if (wide) o += plant(wx + ww * 0.36, sill - 2 * u, 0.55 * u, night, 1)
  for (const [bx, bh, c] of [[0.2, 62, '#c9564b'], [0.222, 74, '#4f7a9c'], [0.246, 56, '#e0b054'], [0.268, 68, '#6b8f63']] as const) o += rect(wx + ww * bx, sill - bh * u, Math.min(ww * 0.02, 22 * u), bh * u, c, 2 * u)
  // the regulars
  const k = 1.42 * u, y = edge - 196 * k + 6 * u
  const seats: Array<[number, number, boolean]> = wide ? [[0.03, 0, false], [0.215, 2, false], [0.79, 3, true], [0.975, 1, true]] : [[0.02, 0, false], [0.985, 3, true]]
  for (const [fx, i, flip] of seats) o += person(PATRONS[i], w * fx, y, k, flip)
  // lamps
  for (const fx of wide ? [0.2, 0.5, 0.8] : [0.24, 0.76]) {
    const lx = w * fx, ly = h * (wide ? 0.2 : 0.17)
    if (night || rain) o += oval(lx, ly + 20 * u, 330 * u, 330 * u, 'url(#lamp)')
    o += rect(lx - 1.5 * u, 0, 3 * u, ly - 40 * u, '#2b2320') + path(`M${n(lx - 58 * u)} ${n(ly)} Q${n(lx - 50 * u)} ${n(ly - 62 * u)} ${n(lx)} ${n(ly - 62 * u)} Q${n(lx + 50 * u)} ${n(ly - 62 * u)} ${n(lx + 58 * u)} ${n(ly)} Z`, '#33433d') + oval(lx, ly, 58 * u, 10 * u, night || rain ? '#ffe9ad' : '#f1e3c2')
  }
  o += hanging(w * 0.015, h * 0.2, 0.9 * u, night) + hanging(w * 0.985, h * 0.24, 0.8 * u, night)
  o += lights(0, w, h * 0.028, u, night)
  // the table you sit at
  o += path(`M${n(-20 * u)} ${n(edge + 26 * u)} Q${n(w / 2)} ${n(edge - 30 * u)} ${n(w + 20 * u)} ${n(edge + 26 * u)} L${n(w + 20 * u)} ${n(h)} L${n(-20 * u)} ${n(h)} Z`, 'url(#wood)')
  o += path(`M${n(-20 * u)} ${n(edge + 26 * u)} Q${n(w / 2)} ${n(edge - 30 * u)} ${n(w + 20 * u)} ${n(edge + 26 * u)}`, 'none', `stroke="${night ? '#9c6b45' : '#dcb088'}" stroke-width="${n(5 * u)}" opacity="0.75"`)
  const r = seeded(77)
  for (let i = 0; i < 16; i++) {
    const gy = edge + (50 + r() * 0.9 * ((h - edge) / u)) * u, gx = r() * w
    o += path(`M${n(gx - 160 * u)} ${n(gy)} q${n(150 * u)} ${n(-14 * u)} ${n(330 * u)} 0`, 'none', `stroke="${night ? '#2b190f' : '#6d4429'}" stroke-width="${n(2.4 * u)}" opacity="0.28"`)
  }
  // your things on it: an open notebook and a pencil, a candle, a little plate
  const ty = base + 6 * u
  o += at(w / 2 - (wide ? 330 : 300) * u, ty, u, `<g transform="skewX(-14)">${rect(-96, -20, 94, 62, '#fffaf0', 4)}${rect(0, -20, 94, 62, '#fffdf6', 4)}${[0, 1, 2, 3].map((i) => rect(-84, -8 + i * 11, 68 - i * 9, 2.5, '#c9bda9') + (i < 2 ? rect(12, -8 + i * 11, 60, 2.5, '#c9bda9') : '')).join('')}</g><path d="M60 40 L132 8" stroke="#e8a33d" stroke-width="7" stroke-linecap="round"/>`)
  o += at(w / 2 + (wide ? 300 : 285) * u, ty + 14 * u, u, (night || rain ? oval(0, -52, 170, 150, 'url(#lamp)') : '') + oval(0, 6, 46, 12, '#00000033') + rect(-30, -50, 60, 54, '#f4e8d4', 9) + oval(0, -50, 30, 8, '#ffd98c') + path('M0 -56 q-11 -14 0 -34 q11 20 0 34 z', '#ffb445') + path('M0 -58 q-5 -8 0 -17 q5 9 0 17 z', '#fff3c4'))
  return { defs: defs + vertical('wood', wood), body: o }
}

/** the oven's size: the iPad draws the light and the cookie in its window (keep in step with FocusBig.oven) */
export function ovenPlaces(w: number, h: number, base: number, u: number) {
  const ow = Math.min(w * 0.66, 690 * u, (base - h * 0.37) * 1.5)
  const winW = ow * 0.86, winH = ow * 0.5
  return { ow, win: { x: w / 2 - winW / 2, y: base - winH, w: winW, h: winH }, top: base - winH - ow * 0.17 }
}

function kitchen({ w, h, base, part, rain }: BigRoomSpec, u: number) {
  const night = part === 'night'
  const { ow, win, top } = ovenPlaces(w, h, base, u)
  const wood = night ? '#7b5233' : '#b27d4f'
  let o = rect(0, 0, w, h, night ? '#5b463a' : part === 'sunset' ? '#f3d3b0' : '#f7e8d5')
  // tiles behind the counter
  const tileTop = top - 132 * u
  o += rect(0, tileTop, w, h - tileTop, night ? '#6b564a' : '#fdf5ea')
  const line = night ? '#58443a' : '#ead9c5'
  for (let y = tileTop, i = 0; y < base + 60 * u; y += 42 * u, i++) {
    o += rect(0, y, w, 2.5 * u, line)
    for (let x = (i % 2 ? -42 : 0) * u; x < w; x += 84 * u) o += rect(x, y, 2.5 * u, 42 * u, line)
  }
  // the window over the oven
  const ww = Math.min(ow * 0.62, 400 * u), wh = Math.max(120 * u, Math.min(ww * 0.74, tileTop - h * 0.155)), wx = w / 2 - ww / 2, wy = tileTop - wh - 18 * u
  const defs = `<clipPath id="pane"><rect x="${n(wx)}" y="${n(wy)}" width="${n(ww)}" height="${n(wh)}" rx="${n(16 * u)}"/></clipPath>`
  o += `<g clip-path="url(#pane)">${street(wx, wy, ww, wh, u * 0.72, part, !!rain)}</g>`
  const frame = night ? '#d9c3a8' : '#ffffff'
  o += rect(wx, wy, ww, wh, 'none', 16 * u, `stroke="${frame}" stroke-width="${n(14 * u)}"`) + rect(w / 2 - 4 * u, wy, 8 * u, wh, frame) + rect(wx - 22 * u, wy + wh, ww + 44 * u, 18 * u, frame, 4 * u)
  for (const s of [-1, 1]) o += path(`M${n(w / 2 + s * (ww / 2 + 24 * u))} ${n(wy - 22 * u)} Q${n(w / 2 + s * ww * 0.26)} ${n(wy + wh * 0.2)} ${n(w / 2 + s * (ww / 2 + 6 * u))} ${n(wy + wh * 0.72)} L${n(w / 2 + s * (ww / 2 + 30 * u))} ${n(wy + wh * 0.72)} Z`, night ? '#b7574a' : '#e98473')
  o += rect(wx - 40 * u, wy - 30 * u, ww + 80 * u, 10 * u, wood, 5 * u) + plant(wx + ww * 0.14, wy + wh, 0.42 * u, night) + plant(wx + ww * 0.87, wy + wh, 0.42 * u, night, 1)
  // shelves on both sides
  const side = (w - ow) / 2, sw = Math.max(110 * u, Math.min((w - ww) / 2 - 62 * u, 330 * u))
  const jar = (x: number, y: number, jw: number, jh: number, fill: string, lid = wood) => rect(x, y - jh, jw, jh, '#ffffff', jw * 0.22, 'opacity="0.55"') + rect(x + jw * 0.09, y - jh * 0.72, jw * 0.82, jh * 0.68, fill, jw * 0.16) + rect(x + jw * 0.08, y - jh - jw * 0.16, jw * 0.84, jw * 0.2, lid, 3 * u) + rect(x + jw * 0.16, y - jh * 0.92, jw * 0.1, jh * 0.7, '#fff', 3, 'opacity="0.6"')
  const cookie = (x: number, y: number, r: number) => oval(x, y, r, r, '#b9783c') + oval(x, y - r * 0.04, r * 0.9, r * 0.9, '#d2965a') + [[-0.4, -0.3], [0.3, -0.42], [0.05, 0.05], [-0.35, 0.36], [0.45, 0.28]].map(([a, b]) => oval(x + a * r, y + b * r, r * 0.14, r * 0.13, '#4a2a18')).join('')
  const rows = Math.max(1, Math.min(3, Math.floor((tileTop - h * 0.16) / (150 * u)) + 1))
  for (const left of [true, false]) {
    const x = left ? 28 * u : w - sw - 28 * u
    for (let i = 0; i < rows; i++) {
      const y = tileTop - 20 * u - i * 158 * u
      if (y - 130 * u < h * 0.06) break
      o += rect(x, y + 10 * u, sw, 8 * u, '#000', 3 * u, 'opacity="0.10"') + rect(x, y, sw, 13 * u, wood, 4 * u)
      for (const b of [0.12, 0.88]) o += path(`M${n(x + sw * b - 5 * u)} ${n(y + 13 * u)} h${n(10 * u)} l${n(-5 * u)} ${n(26 * u)} z`, night ? '#5a3a22' : '#8d5f39')
      const kind = (i + (left ? 0 : 2)) % 3, jw = Math.min(sw * 0.24, 62 * u)
      if (kind === 0) for (const [j, c, k] of [[0, '#f2a9bd', 1.45], [1, '#f7e3bb', 1.8], [2, '#b9d98f', 1.3], [3, '#e98f7c', 1.6]] as const) { if (sw * 0.04 + (j + 1) * (jw + 9 * u) < sw + 8 * u) o += jar(x + sw * 0.03 + j * (jw + 9 * u), y, jw, jw * k, c) }
      if (kind === 1) {
        o += plant(x + sw * 0.2, y, 0.56 * u, night, 1)
        for (const [j, bh, c] of [[0, 92, '#cf5d50'], [1, 78, '#5b88a8'], [2, 100, '#e3b356'], [3, 84, '#7a9c6c']] as const) if (sw * 0.42 + (j + 1) * 25 * u < sw) o += rect(x + sw * 0.42 + j * 25 * u, y - bh * u, 23 * u, bh * u, c, 3 * u) + rect(x + sw * 0.42 + (j * 25 + 5) * u, y - (bh - 16) * u, 13 * u, 4 * u, '#ffffffaa')
      }
      if (kind === 2) {
        const gw = Math.min(sw * 0.46, 132 * u)
        o += rect(x + sw * 0.06, y - gw * 0.92, gw, gw * 0.92, '#fff', gw * 0.2, 'opacity="0.5"')
        for (const [a, b] of [[0.26, 0.2], [0.55, 0.2], [0.8, 0.22], [0.38, 0.46], [0.67, 0.47], [0.5, 0.7]]) o += cookie(x + sw * 0.06 + gw * a, y - gw * b, gw * 0.15)
        o += rect(x + sw * 0.06 + gw * 0.12, y - gw * 1.06, gw * 0.76, gw * 0.17, '#d2775b', 5 * u) + jar(x + sw * 0.09 + gw + 8 * u, y, jw, jw * 1.4, '#8a5232')
      }
    }
  }
  o += lights(0, w, h * 0.028, u, night)
  // the counter, and what is on it
  const counter = top + ow * 0.02
  for (const left of [true, false]) {
    const x0 = left ? 0 : w / 2 + ow / 2, cw = side
    o += rect(x0, counter + 26 * u, cw, h, night ? '#8a7263' : '#e7d2bb') + rect(x0, counter, cw, 28 * u, night ? '#a07b5b' : '#c99a6b') + rect(x0, counter + 28 * u, cw, 10 * u, '#000', 0, 'opacity="0.10"')
    const dw = cw - 36 * u
    if (dw > 60 * u) o += rect(x0 + 18 * u, counter + 58 * u, dw, 96 * u, night ? '#7d6657' : '#f3e4d2', 10 * u) + rect(x0 + 18 * u + dw / 2 - 26 * u, counter + 98 * u, 52 * u, 9 * u, wood, 5 * u) + rect(x0 + 18 * u, counter + 172 * u, dw, h, night ? '#7d6657' : '#f3e4d2', 10 * u)
  }
  if (side > 110 * u) {
    // a mixing bowl with a whisk; flour and a rolling pin
    o += at(side * 0.5, counter, Math.min(1, side / (190 * u)) * u, `<path d="M30 -70 L64 -150" stroke="#b9bec6" stroke-width="7" stroke-linecap="round"/>` + path('M-74 -70 L74 -70 Q68 0 22 0 L-22 0 Q-68 0 -74 -70 Z', '#7fb3c4') + oval(0, -70, 74, 15, '#f6e6c6') + path('M-70 -52 Q0 -34 70 -52', 'none', 'stroke="#ffffff" stroke-width="6" opacity="0.6"'))
    o += at(w - side * 0.5, counter, Math.min(1, side / (190 * u)) * u, path('M-62 0 L-70 -104 Q-36 -120 -4 -104 L-12 0 Z', '#f7f0e4') + rect(-58, -70, 40, 26, '#d2775b', 4) + rect(4, -24, 74, 24, '#c68f58', 12) + rect(-6, -17, 94, 10, '#a56f3c', 5))
  }
  // the oven
  o += rect(w / 2 - ow / 2, top, ow, h, night ? '#a83c26' : '#d3502f', 26 * u) + rect(w / 2 - ow / 2, top, ow, ow * 0.055, night ? '#c1492f' : '#e8694a', 26 * u)
  const ky = top + ow * 0.108
  for (let i = 0; i < 4; i++) { const kx = win.x + ow * (0.05 + i * 0.085); o += oval(kx, ky + 3 * u, ow * 0.029, ow * 0.029, '#00000030') + oval(kx, ky, ow * 0.028, ow * 0.028, '#fbeee2') + rect(kx - 2.5 * u, ky - ow * 0.024, 5 * u, ow * 0.024, '#5b3322', 2 * u) }
  o += rect(w / 2 + ow * 0.13, ky - ow * 0.03, ow * 0.2, ow * 0.06, '#2a1611', 8 * u)
  o += rect(win.x - ow * 0.018, win.y - ow * 0.018, win.w + ow * 0.036, win.h + ow * 0.036, night ? '#8f2f1c' : '#b8401f', 26 * u) + rect(win.x, win.y, win.w, win.h, '#2a150c', 20 * u)
  o += rect(win.x + ow * 0.02, base + ow * 0.045, win.w - ow * 0.04, ow * 0.028, night ? '#e8d6c6' : '#fff4e8', ow * 0.014)
  // on the stove: a kettle and a small pan
  o += at(w / 2 - ow * 0.27, top + 2 * u, (ow / 690) * 1, path('M-56 0 Q-66 -76 0 -82 Q66 -76 56 0 Z', '#5f9ea8') + path('M50 -44 Q92 -56 96 -86 L82 -88 Q76 -68 46 -64 Z', '#5f9ea8') + path('M-42 -74 Q0 -132 42 -74', 'none', 'stroke="#3d2a20" stroke-width="10" stroke-linecap="round"') + oval(0, -84, 11, 8, '#3d2a20') + path('M-38 -14 Q-44 -56 -14 -66', 'none', 'stroke="#fff" stroke-width="6" opacity="0.4" stroke-linecap="round"'))
  o += at(w / 2 + ow * 0.26, top + 2 * u, ow / 690, rect(-62, -52, 124, 52, '#e2b04e', 12) + rect(-70, -60, 140, 13, '#c9973a', 6) + oval(0, -65, 12, 9, '#3d2a20') + rect(-86, -44, 26, 10, '#c9973a', 5) + rect(60, -44, 26, 10, '#c9973a', 5))
  if (night) o += rect(0, 0, w, h, '#1c0f12', 0, 'opacity="0.16"') + oval(w / 2, h * 0.1, w * 0.62, h * 0.4, 'url(#lamp)', 'opacity="0.55"')
  return { defs, body: o }
}

/** Timer: hills, water and the real sky */
function view({ w, h, base, part, rain }: BigRoomSpec, u: number) {
  const night = part === 'night', r = seeded(911)
  const water = base - 40 * u
  let o = rect(0, 0, w, h, 'url(#sky)')
  if (night) for (let i = 0; i < 170; i++) { const s = (0.7 + r() * 1.7) * u; o += oval(r() * w, r() * water * 0.8, s, s, '#fff', `opacity="${n(0.3 + r() * 0.6)}"`) }
  const sx = w * (part === 'day' ? 0.8 : part === 'night' ? 0.82 : 0.24), sy = h * (part === 'day' || night ? 0.17 : 0.34)
  o += oval(sx, sy, 330 * u, 330 * u, night ? 'url(#moonlight)' : 'url(#sunlight)') + oval(sx, sy, 52 * u, 52 * u, night ? '#fbf3d2' : '#fff7d6')
  if (night) o += oval(sx - 14 * u, sy - 12 * u, 9 * u, 9 * u, '#e6dcb4') + oval(sx + 17 * u, sy + 10 * u, 13 * u, 13 * u, '#e6dcb4')
  for (const [cx, cy, k] of [[0.14, 0.2, 1.5], [0.6, 0.12, 1.1], [0.42, 0.33, 0.9], [0.95, 0.38, 1.4]] as const) o += at(w * cx, h * cy, u * k, path('M-90 18 a26 26 0 0 1 8 -50 a44 44 0 0 1 80 -14 a34 34 0 0 1 58 26 a20 20 0 0 1 6 38 z', '#fff', `opacity="${night ? 0.07 : part === 'sunset' ? 0.28 : 0.6}"`))
  const hills = night ? ['#2f3f78', '#22305f', '#172347', '#0f1833'] : part === 'sunset' ? ['#b8697d', '#8f4f70', '#633c5f', '#43294a'] : part === 'morning' ? ['#c4d3dc', '#a3c0bf', '#7ea898', '#56836f'] : ['#a8cde0', '#86b9a8', '#5f9f7d', '#3f7f5d']
  hills.slice(0, 3).forEach((c, i) => {
    const y = water - (250 - i * 78) * u, a = (120 - i * 26) * u
    let d = `M0 ${n(water)} L0 ${n(y)}`
    for (let x = 0; x <= w + 40; x += 20 * u) d += ` L${n(x)} ${n(y + Math.sin(x / (210 * u) + i * 2.1) * a * 0.5 + Math.sin(x / (97 * u) + i) * a * 0.22)}`
    o += path(`${d} L${n(w)} ${n(water)} Z`, c)
  })
  o += rect(0, water, w, h - water, 'url(#sky)') + rect(0, water, w, h - water, hills[2], 0, 'opacity="0.62"')
  for (let i = 0; i < 34; i++) { const y = water + Math.pow(r(), 1.3) * (h - water), l = (40 + r() * 170) * u; o += rect(r() * w - l / 2, y, l, 2.6 * u, '#fff', 1.3 * u, `opacity="${n(0.08 + r() * 0.16)}"`) }
  for (let i = 0; i < 14; i++) { const y = water + (12 + i * 22) * u, l = (120 - i * 5) * u * (0.6 + r() * 0.6); o += rect(sx - l / 2, y, l, 5 * u, night ? '#fbf3d2' : '#fff3c4', 2.5 * u, `opacity="${n(0.5 - i * 0.032)}"`) }
  // trees on both banks
  for (let i = 0; i < 26; i++) {
    const left = i % 2 === 0, d = r(), x = left ? d * w * 0.24 : w - d * w * 0.24, s = (0.8 + r() * 0.9) * u * (1.15 - d * 0.5)
    o += at(x, water + (26 - d * 30) * u, s, path('M0 -190 L38 -104 L24 -104 L56 -42 L-56 -42 L-24 -104 L-38 -104 Z', hills[3]) + rect(-6, -46, 12, 46, hills[3]))
  }
  o += path(`M0 ${n(h)} L0 ${n(water - 6 * u)} Q${n(w * 0.16)} ${n(water + 16 * u)} ${n(w * 0.26)} ${n(water + 34 * u)} Q${n(w * 0.12)} ${n(water + 60 * u)} 0 ${n(water + 130 * u)} Z`, hills[3]) + path(`M${n(w)} ${n(h)} L${n(w)} ${n(water - 6 * u)} Q${n(w * 0.84)} ${n(water + 16 * u)} ${n(w * 0.74)} ${n(water + 34 * u)} Q${n(w * 0.88)} ${n(water + 60 * u)} ${n(w)} ${n(water + 130 * u)} Z`, hills[3])
  if (rain) { o += rect(0, 0, w, h, '#43526b', 0, 'opacity="0.35"'); for (let i = 0; i < 260; i++) { const x = r() * w, y = r() * h, l = (14 + r() * 22) * u; o += `<line x1="${n(x)}" y1="${n(y)}" x2="${n(x - l * 0.25)}" y2="${n(y + l)}" stroke="#e6eff8" stroke-opacity="${n(0.15 + r() * 0.25)}" stroke-width="${n(1.6 * u)}"/>` } }
  return { defs: '', body: o }
}

/** Study with me: an evening study; the screen in the middle is the iPad's (it shows your video) */
function study({ w, h, base, part, rain }: BigRoomSpec, u: number) {
  const day = part === 'day' || part === 'morning'
  const desk = base + 20 * u
  const wood = day ? ['#b98a62', '#80583a'] : ['#6a4431', '#371f17']
  let o = rect(0, 0, w, h, 'url(#wall)')
  for (let x = 0; x < w; x += 92 * u) o += rect(x, 0, 2.5 * u, desk, '#000', 0, 'opacity="0.07"')
  // the light behind the screen
  o += oval(w / 2, base - (base - h * 0.17) / 2, w * 0.66, (base - h * 0.1) * 0.62, 'url(#screenlight)')
  // a shelf along the top
  const sy = h * 0.165, r = seeded(63)
  for (const left of [true, false]) {
    const x0 = left ? 0 : w * (w > h ? 0.72 : 0.7), sw = w * (w > h ? 0.28 : 0.3)
    o += rect(x0, sy, sw, 13 * u, day ? '#9a6d49' : '#4a2f22', 3 * u) + rect(x0, sy + 13 * u, sw, 9 * u, '#000', 0, 'opacity="0.14"')
    let x = x0 + 16 * u
    while (x < x0 + sw - 74 * u) {
      const bw = (15 + r() * 15) * u, bh = (62 + r() * 44) * u, c = ['#c9615a', '#5b86ad', '#e0b25c', '#7ba077', '#a884c4', '#e8dcc8'][Math.floor(r() * 6)]
      o += rect(x, sy - bh, bw, bh, c, 2.5 * u, day ? '' : 'opacity="0.82"') + rect(x + bw * 0.2, sy - bh + 12 * u, bw * 0.6, 3 * u, '#ffffff88')
      x += bw + 2 * u
    }
    o += plant(x0 + sw - 38 * u, sy, 0.5 * u, !day, left ? 1 : 0)
  }
  if (rain) o += ''
  o += lights(0, w, h * 0.028, u, !day)
  // the desk
  o += path(`M0 ${n(desk)} H${n(w)} V${n(h)} H0 Z`, 'url(#wood)') + rect(0, desk, w, 6 * u, day ? '#d9ae86' : '#946347')
  // lamp, books, a mug
  const lx = Math.max(74 * u, w * 0.075)
  o += at(lx, desk + 8 * u, u, (day ? '' : oval(46, -190, 270, 250, 'url(#lamp)')) + oval(0, 0, 46, 11, '#2c2a33') + path('M0 -4 L-26 -124 L30 -214', 'none', 'stroke="#3b3945" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"') + `<g transform="translate(34 -214) rotate(28)">${path('M-22 -16 L22 -16 L46 36 L-46 36 Z', '#d9694f')}${oval(0, 36, 46, 9, '#ffeab0')}</g>`)
  o += at(w - Math.max(94 * u, w * 0.085), desk + 12 * u, u, rect(-66, -26, 132, 26, '#5b86ad', 4) + rect(-56, -50, 118, 24, '#e0b25c', 4) + rect(-62, -72, 108, 22, '#c9615a', 4) + path('M-30 -72 L-26 -126 L26 -126 L30 -72 Z', '#f4eadb') + path('M28 -112 Q52 -112 50 -94 Q48 -80 29 -82', 'none', 'stroke="#f4eadb" stroke-width="8"') + oval(0, -126, 26, 6, '#6b4027'))
  return { defs: vertical('wall', day ? ['#e9dcc9', '#d9c4a8'] : ['#241c38', '#3a2740']) + vertical('wood', wood) + halo('screenlight', day ? '#fff6df' : '#8f7bff', day ? 0.8 : 0.5), body: o }
}

/** the whole picture, as an SVG of w × h points */
export function bigRoomSvg(s: BigRoomSpec): string {
  const u = Math.min(s.w, s.h) / 1000
  const made = s.room === 'cafe' ? cafe(s, u) : s.room === 'cookie' ? kitchen(s, u) : s.room === 'study' ? study(s, u) : view(s, u)
  const shared = vertical('sky', SKY[s.part]) + halo('lamp', '#ffcf7a', 0.42) + halo('moonlight', '#dfe6ff', 0.35) + halo('sunlight', '#fff1b8', 0.75)
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${n(s.w)}" height="${n(s.h)}" viewBox="0 0 ${n(s.w)} ${n(s.h)}"><defs>${shared}${made.defs}</defs>${made.body}</svg>`
}
