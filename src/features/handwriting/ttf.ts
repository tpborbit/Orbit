/**
 * One handwriting → a real TrueType font (.ttf), to install or use in Word, Pages, Goodnotes, Canva…
 *
 * - Every written letter becomes a glyph: its strokes turned into outlines with Samut's own ink (strokeOutline), so the
 *   font looks like the ink on the page. Overlapping strokes all turn the same way and fill (non-zero).
 * - Thai vowels and tone marks sit where the engine puts them: the same places (legOf, OVERHANG, MARK_GAP…) are written
 *   as anchors (GPOS mark, mkmk). ญ ฐ lose their foot above ุ ู (GSUB ccmp).
 * - Letters written more than once take turns (GSUB calt), and neighbours get the engine's natural spacing (GPOS kern).
 * - A letter that isn't written yet is left out: apps draw it in another font.
 */
import { strokeOutline } from '../../canvas/ink'
import type { Glyph, Handwriting } from './types'
import {
  ABOVE_VOWELS, BELOW_VOWELS, DEFAULT_THICKNESS, FOOTED, LETTER_GAP, MARK_GAP, OVERHANG, SPACE_ADVANCE, TALL, TALL_SHIFT, TONE_GAP, TONE_MARKS,
  fitGlyph, inkOf, isMark, kern, legOf,
} from './engine'

/** units per em */
export const UPM = 1000
const ASCENT = 1080
const DESCENT = 380

type Pt = [number, number]
type Anchor = [number, number]
interface G {
  name: string
  unicode: number[]
  contours: Pt[][]
  advance: number
  /** the letter it was made from (spacing) */
  letter?: Glyph
  kind: 'base' | 'mark' | 'other'
  /** marks: where it is held, and by what; bases and vowels above: where the next one goes */
  mark?: { at: Anchor; below: boolean }
  above?: Anchor
  below?: Anchor
  tone?: Anchor
}

// ---- outlines

/** the corners that matter (Ramer–Douglas–Peucker), in font units */
function thin(p: Pt[], tol: number): Pt[] {
  if (p.length < 4) return p
  const keep = new Uint8Array(p.length)
  keep[0] = keep[p.length - 1] = 1
  const todo: Array<[number, number]> = [[0, p.length - 1]]
  while (todo.length) {
    const [a, b] = todo.pop()!
    const [ax, ay] = p[a]
    const dx = p[b][0] - ax
    const dy = p[b][1] - ay
    const l = Math.hypot(dx, dy)
    let far = 0
    let at = -1
    for (let i = a + 1; i < b; i++) {
      const d = l < 1e-6 ? Math.hypot(p[i][0] - ax, p[i][1] - ay) : Math.abs(dy * (p[i][0] - ax) - dx * (p[i][1] - ay)) / l
      if (d > far) [far, at] = [d, i]
    }
    if (far > tol) {
      keep[at] = 1
      todo.push([a, at], [at, b])
    }
  }
  return p.filter((_, i) => keep[i])
}

/** a letter's strokes as closed outlines: y up, all turning clockwise (TrueType's way to say "filled") */
function outlines(strokes: number[][], pen: number, dx = 0, dy = 0): Pt[][] {
  const out: Pt[][] = []
  // (the ink is made at 100 points, as on a page, then brought to the font's units)
  const S = 100
  for (const s of strokes) {
    if (s.length < 3) continue
    const pts = s.map((v, i) => (i % 3 === 2 ? v : v * S))
    const poly = strokeOutline(pts, { tool: 'ballpoint', size: pen * S, pressure: false } as Parameters<typeof strokeOutline>[1])
    const raw = poly.map(([x, y]) => [((x / S) + dx) * UPM, -((y / S) + dy) * UPM] as Pt).filter(([x, y]) => Number.isFinite(x) && Number.isFinite(y))
    const c: Pt[] = []
    for (const [x, y] of thin(raw, 0.6)) {
      const p: Pt = [Math.round(x), Math.round(y)]
      const q = c[c.length - 1]
      if (!q || q[0] !== p[0] || q[1] !== p[1]) c.push(p)
    }
    while (c.length > 1 && c[0][0] === c[c.length - 1][0] && c[0][1] === c[c.length - 1][1]) c.pop()
    if (c.length < 3) continue
    let area = 0
    for (let i = 0; i < c.length; i++) {
      const [x1, y1] = c[i]
      const [x2, y2] = c[(i + 1) % c.length]
      area += x1 * y2 - x2 * y1
    }
    if (Math.abs(area) < 2) continue
    out.push(area > 0 ? c.reverse() : c)
  }
  return out
}

// ---- writing bytes

class W {
  b: number[] = []
  get length() { return this.b.length }
  u8(v: number) { this.b.push(v & 255); return this }
  u16(v: number) { this.b.push((v >> 8) & 255, v & 255); return this }
  i16(v: number) { return this.u16(v < 0 ? v + 65536 : v) }
  u32(v: number) { this.b.push((v >>> 24) & 255, (v >>> 16) & 255, (v >>> 8) & 255, v & 255); return this }
  tag(t: string) { for (const c of t) this.u8(c.charCodeAt(0)); return this }
  add(o: number[] | W) { const x = o instanceof W ? o.b : o; for (const v of x) this.b.push(v); return this }

  pad() { while (this.b.length % 4) this.b.push(0); return this }
}


const coverage = (ids: number[]) => {
  const s = [...new Set(ids)].sort((a, b) => a - b)
  const w = new W().u16(1).u16(s.length)
  s.forEach((g) => w.u16(g))
  return w
}
const anchor = (a: Anchor) => new W().u16(1).i16(Math.round(a[0])).i16(Math.round(a[1]))

/** GSUB / GPOS: the same features for every script */
function layoutTable(features: Array<{ tag: string; lookups: number[] }>, lookups: Array<{ type: number; flag: number; subs: W[] }>, extension: number): W {
  const fs = [...features].sort((a, b) => (a.tag < b.tag ? -1 : 1))
  const langSys = () => {
    const w = new W().u16(0).u16(0xffff).u16(fs.length)
    fs.forEach((_, i) => w.u16(i))
    return w
  }
  const scripts = ['DFLT', 'latn', 'thai']
  const script = () => {
    const w = new W().u16(4).u16(0)
    return w.add(langSys())
  }
  const sl = new W().u16(scripts.length)
  let at = 2 + scripts.length * 6
  const bodies = scripts.map(script)
  scripts.forEach((t, i) => { sl.tag(t).u16(at); at += bodies[i].length })
  bodies.forEach((x) => sl.add(x))
  const fl = new W().u16(fs.length)
  at = 2 + fs.length * 6
  const fb = fs.map((f) => { const w = new W().u16(0).u16(f.lookups.length); f.lookups.forEach((l) => w.u16(l)); return w })
  fs.forEach((f, i) => { fl.tag(f.tag).u16(at); at += fb[i].length })
  fb.forEach((x) => fl.add(x))
  // every subtable goes through an extension (32-bit offset): spacing alone can be bigger than 64 KB
  const ll = new W().u16(lookups.length)
  let size = 2 + lookups.length * 2
  const heads = lookups.map((l) => { const s = 6 + l.subs.length * 2 + l.subs.length * 8; const o = size; size += s; return o })
  heads.forEach((o) => ll.u16(o))
  let data = size
  const later: W[] = []
  lookups.forEach((l, i) => {
    ll.u16(extension).u16(l.flag).u16(l.subs.length)
    l.subs.forEach((_, k) => ll.u16(6 + l.subs.length * 2 + k * 8))
    l.subs.forEach((s, k) => {
      const here = heads[i] + 6 + l.subs.length * 2 + k * 8
      ll.u16(1).u16(l.type).u32(data - here)
      data += s.length
      later.push(s)
    })
  })
  later.forEach((s) => ll.add(s))
  const w = new W().u16(1).u16(0).u16(10).u16(10 + sl.length).u16(10 + sl.length + fl.length)
  return w.add(sl).add(fl).add(ll)
}

// ---- the letters

function letters(hw: Handwriting): G[] {
  const pen = hw.thickness ?? DEFAULT_THICKNESS
  const gap = hw.markGap ?? MARK_GAP + pen * 0.7
  const next = TONE_GAP + pen * 0.6
  const out: G[] = []
  const box: Pt[][] = [[[60, 0], [60, 700], [440, 700], [440, 0]], [[110, 50], [390, 50], [390, 650], [110, 650]]]
  out.push({ name: '.notdef', unicode: [], contours: box, advance: 500, kind: 'other' })
  const space = hw.wordGap || hw.glyphs[' ']?.[0]?.advance || SPACE_ADVANCE
  out.push({ name: 'space', unicode: [0x20, 0xa0], contours: [], advance: Math.round(space * UPM), kind: 'other' })
  out.push({ name: 'uni200B', unicode: [0x200b], contours: [], advance: 0, kind: 'other' })
  const hex = (c: string) => 'uni' + c.codePointAt(0)!.toString(16).toUpperCase().padStart(4, '0')
  const keys = Object.keys(hw.glyphs).filter((k) => k !== ' ' && hw.glyphs[k]?.some((g) => g.strokes.some((s) => s.length >= 3))).sort((a, b) => (a < b ? -1 : 1))
  for (const key of keys) {
    const c = key.replace('.nofoot', '')
    if (Array.from(c).length !== 1) continue
    const versions = hw.glyphs[key].filter((g) => g.strokes.some((s) => s.length >= 3))
    if (isMark(key)) {
      const g = fitGlyph(key, versions[0])
      const b = inkOf(g.strokes)
      if (!Number.isFinite(b.top)) continue
      const below = BELOW_VOWELS.has(key)
      const over = OVERHANG[key] ?? 0
      // where it stands without any help from the app (no anchors): over a flat letter, a tone mark one step higher
      const dx = over - 0.07
      const dy = below ? gap - b.top : -(0.54 + gap + (TONE_MARKS.has(key) ? 0.2 + next : 0)) - b.bottom
      out.push({
        name: hex(key), unicode: [key.codePointAt(0)!], contours: outlines(g.strokes, pen, dx, dy), advance: 0, kind: 'mark',
        mark: { at: [(dx - (below ? 0 : over)) * UPM, -((below ? b.top : b.bottom) + dy) * UPM], below },
        ...(ABOVE_VOWELS.has(key) ? { tone: [(dx - over) * UPM, (-(b.top + dy) + next) * UPM] as Anchor } : {}),
      })
      continue
    }
    versions.slice(0, 4).forEach((raw, i) => {
      const g = fitGlyph(key, raw)
      const ink = inkOf(g.strokes)
      const solid = Number.isFinite(ink.right) && ink.right > ink.left
      const right = solid ? legOf(g.strokes) : g.advance * 0.92
      const top = TALL.has(c) || !solid ? -0.52 : Math.min(-0.3, Math.max(-0.75, ink.top))
      const foot = key.endsWith('.nofoot')
      out.push({
        name: hex(c) + (foot ? '.nofoot' : '') + (i ? `.alt${i}` : ''), unicode: i || foot ? [] : [c.codePointAt(0)!],
        contours: outlines(g.strokes, pen), advance: Math.max(1, Math.round(g.advance * UPM)), letter: g, kind: 'base',
        above: [(right - (TALL.has(c) ? TALL_SHIFT : 0)) * UPM, -(top - gap) * UPM],
        below: [right * UPM, -(Math.max(0, Math.min(0.3, solid ? ink.bottom : 0)) + gap) * UPM],
      })
    })
  }
  // ำ: apps take it apart (ํ on the consonant, then า). For those that don't: both in one
  const find = (u: number) => out.find((g) => g.unicode.includes(u))
  const nik = find(0x0e4d)
  const aa = find(0x0e32)
  if (nik && aa && !find(0x0e33)) out.push({ ...aa, name: 'uni0E33', unicode: [0x0e33], contours: [...nik.contours, ...aa.contours] })
  return out
}

// ---- the tables

function glyfTable(gs: G[]) {
  const glyf = new W()
  const loca: number[] = []
  let points = 0
  let contours = 0
  const boxes = gs.map((g) => {
    loca.push(glyf.length)
    if (!g.contours.length) return null
    const all = g.contours.flat()
    const box = [Math.min(...all.map((p) => p[0])), Math.min(...all.map((p) => p[1])), Math.max(...all.map((p) => p[0])), Math.max(...all.map((p) => p[1]))]
    points = Math.max(points, all.length)
    contours = Math.max(contours, g.contours.length)
    glyf.i16(g.contours.length)
    box.forEach((v) => glyf.i16(v))
    let n = -1
    g.contours.forEach((c) => glyf.u16((n += c.length)))
    glyf.u16(0)
    const xs = new W()
    const ys = new W()
    let px = 0
    let py = 0
    all.forEach(([x, y], i) => {
      const dx = x - px
      const dy = y - py
      ;[px, py] = [x, y]
      // on the curve; the first also says the outlines may overlap
      let f = 1 | (i === 0 ? 0x40 : 0)
      if (dx === 0) f |= 0x10
      else if (Math.abs(dx) < 256) { f |= 2 | (dx > 0 ? 0x10 : 0); xs.u8(Math.abs(dx)) } else xs.i16(dx)
      if (dy === 0) f |= 0x20
      else if (Math.abs(dy) < 256) { f |= 4 | (dy > 0 ? 0x20 : 0); ys.u8(Math.abs(dy)) } else ys.i16(dy)
      glyf.u8(f)
    })
    glyf.add(xs).add(ys).pad()
    return box
  })
  loca.push(glyf.length)
  return { glyf, loca, boxes, points, contours }
}

function cmapTable(gs: G[]): W {
  const map = gs.flatMap((g, id) => g.unicode.map((u) => [u, id] as const)).filter(([u]) => u < 0xffff).sort((a, b) => a[0] - b[0])
  const segs: Array<[number, number, number]> = []
  for (const [u, id] of map) {
    const s = segs[segs.length - 1]
    if (s && s[1] + 1 === u && s[2] === id - u) s[1] = u
    else segs.push([u, u, id - u])
  }
  segs.push([0xffff, 0xffff, 1])
  const n = segs.length
  const p = 2 ** Math.floor(Math.log2(n))
  const t = new W().u16(4).u16(16 + n * 8).u16(0).u16(n * 2).u16(p * 2).u16(Math.log2(p)).u16((n - p) * 2)
  segs.forEach((s) => t.u16(s[1]))
  t.u16(0)
  segs.forEach((s) => t.u16(s[0]))
  segs.forEach((s) => t.u16(s[2] & 0xffff))
  segs.forEach(() => t.u16(0))
  return new W().u16(0).u16(2).u16(0).u16(3).u32(20).u16(3).u16(1).u32(20).add(t)
}

/** a name apps accept: letters and digits only */
const psName = (s: string) => s.normalize('NFKD').replace(/[^A-Za-z0-9]/g, '').slice(0, 40) || 'SamutHandwriting'

function nameTable(family: string, ps: string, version: string, id: string): W {
  const ascii = /^[\x20-\x7e]+$/.test(family) ? family : ps
  const names: Array<[number, string, string]> = [[1, family, ascii], [2, 'Regular', 'Regular'], [3, `Samut:${ps}:${id}`, `Samut:${ps}:${id}`], [4, family, ascii], [5, `Version ${version}`, `Version ${version}`], [6, `${ps}-Regular`, `${ps}-Regular`]]
  const data = new W()
  const recs: number[][] = []
  for (const [n, , a] of names) { recs.push([1, 0, 0, n, a.length, data.length]); for (const c of a) data.u8(c.charCodeAt(0)) }
  for (const [n, u] of names) { recs.push([3, 1, 0x409, n, u.length * 2, data.length]); for (let i = 0; i < u.length; i++) data.u16(u.charCodeAt(i)) }
  const w = new W().u16(0).u16(recs.length).u16(6 + recs.length * 12)
  recs.forEach((r) => r.forEach((v) => w.u16(v)))
  return w.add(data)
}

function gposTable(gs: G[], letterGap: number): W | null {
  const ids = (f: (g: G) => unknown) => gs.flatMap((g, i) => (f(g) ? [i] : []))
  const lookups: Array<{ type: number; flag: number; subs: W[] }> = []
  const features: Array<{ tag: string; lookups: number[] }> = []
  // spacing between neighbours, letters of one script at a time; marks between them don't count
  const thai = (g: G) => /^uni0E/.test(g.name)
  const pairs: W[] = []
  for (const side of [false, true]) {
    const list = ids((g) => g.letter && g.kind === 'base' && g.name !== 'uni0E33' && thai(g) === side)
    const rows: Array<[number, Array<[number, number]>]> = []
    for (const a of list) {
      const row: Array<[number, number]> = []
      for (const b of list) {
        const v = Math.round(kern(gs[a].letter!, gs[b].letter!, letterGap) * UPM)
        if (Math.abs(v) >= 8) row.push([b, v])
      }
      if (row.length) rows.push([a, row])
    }
    for (let i = 0; i < rows.length; ) {
      const part: typeof rows = []
      let size = 0
      while (i < rows.length && size + rows[i][1].length * 4 < 50000) { size += rows[i][1].length * 4 + 6; part.push(rows[i++]) }
      const cov = coverage(part.map((r) => r[0]))
      const sets = part.map(([, row]) => { const w = new W().u16(row.length); row.forEach(([b, v]) => w.u16(b).i16(v)); return w })
      const w = new W().u16(1)
      const head = 10 + sets.length * 2
      w.u16(head).u16(4).u16(0).u16(sets.length)
      let at = head + cov.length
      sets.forEach((s) => { w.u16(at); at += s.length })
      w.add(cov)
      sets.forEach((s) => w.add(s))
      pairs.push(w)
    }
  }
  if (pairs.length) { features.push({ tag: 'kern', lookups: [lookups.length] }); lookups.push({ type: 2, flag: 8, subs: pairs }) }
  // vowels and tone marks on letters
  const attach = (marks: number[], cls: (g: G) => number, classes: number, bases: number[], at: (g: G, c: number) => Anchor | undefined) => {
    const head = new W().u16(1)
    const markCov = coverage(marks)
    const baseCov = coverage(bases)
    const markArr = new W().u16(marks.length)
    let o = 2 + marks.length * 4
    marks.forEach((m) => { markArr.u16(cls(gs[m])).u16(o); o += 6 })
    marks.forEach((m) => markArr.add(anchor(gs[m].mark!.at)))
    const baseArr = new W().u16(bases.length)
    o = 2 + bases.length * classes * 2
    const as: W[] = []
    bases.forEach((b) => { for (let c = 0; c < classes; c++) { const a = at(gs[b], c); if (a) { baseArr.u16(o); o += 6; as.push(anchor(a)) } else baseArr.u16(0) } })
    as.forEach((a) => baseArr.add(a))
    head.u16(12).u16(12 + markCov.length).u16(classes).u16(12 + markCov.length + baseCov.length).u16(12 + markCov.length + baseCov.length + markArr.length)
    return head.add(markCov).add(baseCov).add(markArr).add(baseArr)
  }
  const marks = ids((g) => g.mark)
  const bases = ids((g) => g.above)
  if (marks.length && bases.length) {
    features.push({ tag: 'mark', lookups: [lookups.length] })
    lookups.push({ type: 4, flag: 0, subs: [attach(marks, (g) => (g.mark!.below ? 1 : 0), 2, bases, (g, c) => (c ? g.below : g.above))] })
  }
  const tones = ids((g) => g.mark && TONE_MARKS.has(String.fromCodePoint(g.unicode[0])))
  const vowels = ids((g) => g.tone)
  if (tones.length && vowels.length) {
    features.push({ tag: 'mkmk', lookups: [lookups.length] })
    lookups.push({ type: 6, flag: 0, subs: [attach(tones, () => 0, 1, vowels, (g) => g.tone)] })
  }
  return lookups.length ? layoutTable(features, lookups, 9) : null
}

function gsubTable(gs: G[]): W | null {
  const id = new Map(gs.map((g, i) => [g.name, i]))
  const lookups: Array<{ type: number; flag: number; subs: W[] }> = []
  const features: Array<{ tag: string; lookups: number[] }> = []
  const swap = (from: Array<[number, number]>) => {
    const s = [...from].sort((a, b) => a[0] - b[0])
    const w = new W().u16(2).u16(6 + s.length * 2).u16(s.length)
    s.forEach(([, b]) => w.u16(b))
    return w.add(coverage(s.map((x) => x[0])))
  }
  // [before] [this] [after]: this → its other shape (another lookup)
  const chain = (before: number[] | null, now: number[], after: number[] | null, lookup: number) => {
    const covs = [before, now, after]
    const w = new W().u16(3)
    const head = 2 + 2 + (before ? 2 : 0) + 2 + 2 + 2 + (after ? 2 : 0) + 2 + 4
    let at = head
    const parts = covs.map((c) => (c ? coverage(c) : null))
    const spot = parts.map((p) => { const o = at; at += p?.length ?? 0; return o })
    w.u16(before ? 1 : 0)
    if (before) w.u16(spot[0])
    w.u16(1).u16(spot[1]).u16(after ? 1 : 0)
    if (after) w.u16(spot[2])
    w.u16(1).u16(0).u16(lookup)
    parts.forEach((p) => p && w.add(p))
    return w
  }
  const feet = [...FOOTED].flatMap((c) => { const n = 'uni' + c.codePointAt(0)!.toString(16).toUpperCase().padStart(4, '0'); const a = id.get(n); const b = id.get(n + '.nofoot'); return a !== undefined && b !== undefined ? [[a, b] as [number, number]] : [] })
  const low = gs.flatMap((g, i) => (g.mark?.below ? [i] : []))
  if (feet.length && low.length) {
    const l = lookups.length
    lookups.push({ type: 6, flag: 0, subs: [chain(null, feet.map((x) => x[0]), low, l + 1)] }, { type: 1, flag: 0, subs: [swap(feet)] })
    features.push({ tag: 'ccmp', lookups: [l] })
  }
  // letters written more than once: the 2nd of two neighbours takes the other shape, so "ll" or "oo" isn't a stamp
  const alts = gs.flatMap((g, i) => { const b = id.get(g.name + '.alt1'); return b !== undefined ? [[i, b] as [number, number]] : [] })
  if (alts.length) {
    const firsts = gs.flatMap((g, i) => (g.kind === 'base' && !/\.alt/.test(g.name) ? [i] : []))
    const l = lookups.length
    lookups.push({ type: 6, flag: 8, subs: [chain(firsts, alts.map((x) => x[0]), null, l + 1)] }, { type: 1, flag: 0, subs: [swap(alts)] })
    features.push({ tag: 'calt', lookups: [l] })
  }
  return lookups.length ? layoutTable(features, lookups, 7) : null
}

/** which glyphs are letters and which are marks */
function gdefTable(gs: G[]): W {
  const w = new W().u16(1).u16(0).u16(12).u16(0).u16(0).u16(0)
  const ranges: Array<[number, number, number]> = []
  gs.forEach((g, i) => {
    const c = g.kind === 'mark' ? 3 : 1
    const r = ranges[ranges.length - 1]
    if (r && r[2] === c) r[1] = i
    else ranges.push([i, i, c])
  })
  w.u16(2).u16(ranges.length)
  ranges.forEach((r) => r.forEach((v) => w.u16(v)))
  return w
}

export interface FontFile {
  bytes: Uint8Array
  /** the name it shows in Word and Pages */
  family: string
  /** the file's name */
  file: string
  /** letters in it (without .notdef and the space) */
  glyphs: number
}

export function handwritingFont(hw: Handwriting, now = new Date()): FontFile {
  const gs = letters(hw)
  const family = (hw.name || 'My handwriting').replace(/[\u0000-\u001f]/g, ' ').trim().slice(0, 31) || 'My handwriting'
  const ps = psName(family)
  const { glyf, loca, boxes, points, contours } = glyfTable(gs)
  const some = boxes.filter((b): b is number[] => !!b)
  const box = [0, 1, 2, 3].map((k) => (some.length ? (k < 2 ? Math.min : Math.max)(...some.map((b) => b[k])) : 0))
  const seconds = Math.floor(now.getTime() / 1000) + 2082844800
  const up = Math.max(ASCENT, box[3] + 20)
  const down = Math.max(DESCENT, -box[1] + 20)
  const tables: Record<string, W> = {}

  tables.head = new W().u16(1).u16(0).u32(0x00010000).u32(0).u32(0x5f0f3cf5).u16(0b1011).u16(UPM)
    .u32(Math.floor(seconds / 4294967296)).u32(seconds % 4294967296).u32(Math.floor(seconds / 4294967296)).u32(seconds % 4294967296)
  box.forEach((v) => tables.head.i16(v))
  tables.head.u16(0).u16(8).i16(2).i16(1).i16(0)

  const lsb = gs.map((_, i) => boxes[i]?.[0] ?? 0)
  const rights = gs.map((g, i) => (boxes[i] ? g.advance - boxes[i]![2] : 0))
  tables.hhea = new W().u16(1).u16(0).i16(up).i16(-down).i16(0).u16(Math.max(...gs.map((g) => g.advance))).i16(Math.min(...lsb)).i16(Math.min(...rights)).i16(box[2]).i16(1).i16(0).i16(0)
    .u16(0).u16(0).u16(0).u16(0).i16(0).u16(gs.length)
  tables.maxp = new W().u16(1).u16(0).u16(gs.length).u16(points).u16(contours).u16(0).u16(0).u16(2)
  for (let i = 0; i < 8; i++) tables.maxp.u16(0)
  tables.hmtx = new W()
  gs.forEach((g, i) => tables.hmtx.u16(g.advance).i16(lsb[i]))

  const codes = gs.flatMap((g) => g.unicode).sort((a, b) => a - b)
  const wide = gs.filter((g) => g.advance > 0)
  const thaiToo = codes.some((u) => u >= 0x0e00 && u < 0x0e80)
  tables['OS/2'] = new W().u16(4).i16(Math.round(wide.reduce((n, g) => n + g.advance, 0) / wide.length)).u16(400).u16(5).u16(0)
    .i16(650).i16(600).i16(0).i16(75).i16(650).i16(600).i16(0).i16(350).i16(50).i16(300).i16(10 * 256)
  for (let i = 0; i < 10; i++) tables['OS/2'].u8(0)
  // Basic Latin; Thai (bit 24)
  tables['OS/2'].u32(((thaiToo ? 1 << 24 : 0) | 1) >>> 0).u32(0).u32(0).u32(0).tag('SMUT').u16(0x40).u16(codes[0]).u16(Math.min(0xffff, codes[codes.length - 1]))
    .i16(up).i16(-down).i16(0).u16(up).u16(down).u32(((thaiToo ? 1 << 16 : 0) | 1) >>> 0).u32(0).i16(480).i16(720).u16(0).u16(32).u16(3)

  tables.cmap = cmapTable(gs)
  tables.loca = new W()
  loca.forEach((o) => tables.loca.u32(o))
  tables.glyf = glyf.length ? glyf : new W().u32(0)
  tables.name = nameTable(family, ps, '1.000', now.toISOString().slice(0, 19).replace(/[:T-]/g, ''))
  tables.post = new W().u16(2).u16(0).u32(0).i16(-100).i16(50).u32(0).u32(0).u32(0).u32(0).u32(0).u16(gs.length)
  const own: string[] = []
  gs.forEach((g) => { if (g.name === '.notdef') tables.post.u16(0); else if (g.name === 'space') tables.post.u16(3); else { tables.post.u16(258 + own.length); own.push(g.name) } })
  own.forEach((n) => { tables.post.u8(n.length).tag(n) })
  tables.GDEF = gdefTable(gs)
  const gpos = gposTable(gs, hw.letterGap ?? LETTER_GAP)
  const gsub = gsubTable(gs)
  if (gpos) tables.GPOS = gpos
  if (gsub) tables.GSUB = gsub

  return { bytes: file(tables), family, file: `${family.replace(/[\\/:*?"<>|#&]/g, ' ').trim() || ps}.ttf`, glyphs: gs.length - 3 }
}

function file(tables: Record<string, W>): Uint8Array {
  const tags = Object.keys(tables).sort((a, b) => (a < b ? -1 : 1))
  const p = 2 ** Math.floor(Math.log2(tags.length))
  const head = new W().u32(0x00010000).u16(tags.length).u16(p * 16).u16(Math.log2(p)).u16((tags.length - p) * 16)
  const total = 12 + tags.length * 16 + tags.reduce((n, t) => n + ((tables[t].length + 3) & ~3), 0)
  const out = new Uint8Array(total)
  let at = 12 + tags.length * 16
  let headAt = 0
  const sum = (from: number, to: number) => {
    let s = 0
    for (let i = from; i < to; i += 4) s = (s + ((out[i] << 24) | (out[i + 1] << 16) | (out[i + 2] << 8) | out[i + 3])) >>> 0
    return s
  }
  for (const t of tags) {
    const b = tables[t].b
    out.set(b, at)
    const end = at + ((b.length + 3) & ~3)
    if (t === 'head') headAt = at
    head.tag(t).u32(sum(at, end)).u32(at).u32(b.length)
    at = end
  }
  out.set(head.b, 0)
  const fix = (0xb1b0afba - sum(0, total)) >>> 0
  out.set([fix >>> 24, (fix >>> 16) & 255, (fix >>> 8) & 255, fix & 255], headAt + 8)
  return out
}
