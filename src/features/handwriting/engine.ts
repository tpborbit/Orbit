/**
 * Typed text → the person's handwriting as strokes (see docs/handwriting.md).
 *
 * - Text is read as clusters: a base character with the Thai marks that sit on it (vowels above, tone marks,
 *   vowels below). "ำ" is ํ on the consonant plus า after it.
 * - Each letter uses one of its written versions, chosen by `seed` (the same text and seed always look the same),
 *   never the same version twice in a row when there are more. The choice looks only at the few letters before it
 *   (contextIds), so what's written keeps its shape while more is typed, also when words are added in the middle.
 * - `messiness` (0…1) adds small differences in size, slant, height and spacing, so repeated letters don't look stamped.
 * - Marks are placed by their ink, not by where in the box they were written: ending at the consonant's right edge,
 *   just above (or below) it, a tone mark above a vowel. A ก written along with a mark is left out (tidyMark).
 *   ป ฝ ฟ ฬ (tall stroke on the right) move marks left.
 *   ญ ฐ use their "nofoot" version when ุ ู sits below.
 * - Lines wrap at word ends (Thai words through Intl.Segmenter when there is one, else between clusters); a word too
 *   long for a line is split between clusters. Newlines are kept.
 * - Characters the handwriting doesn't have leave a gap and are listed in `missing` (never dropped silently).
 */
import type { Glyph, Handwriting, HandwriteOptions, Handwritten, LetterPlace, Places } from './types'

/** vowels written above the consonant */
export const ABOVE_VOWELS = new Set(['\u0E31', '\u0E34', '\u0E35', '\u0E36', '\u0E37', '\u0E47', '\u0E4D'])
/** tone marks and the like (above; higher when a vowel is above too) */
export const TONE_MARKS = new Set(['\u0E48', '\u0E49', '\u0E4A', '\u0E4B', '\u0E4C', '\u0E4E'])
/** vowels written below */
export const BELOW_VOWELS = new Set(['\u0E38', '\u0E39', '\u0E3A'])
const SARA_AM = '\u0E33'
const NIKHAHIT = '\u0E4D'
const SARA_AA = '\u0E32'
/** consonants with a tall stroke on the right: marks above move left */
export const TALL = new Set(['ป', 'ฝ', 'ฟ', 'ฬ'])
/** consonants whose foot is left off when a vowel sits below */
export const FOOTED = new Set(['ญ', 'ฐ'])

export const isMark = (c: string) => ABOVE_VOWELS.has(c) || TONE_MARKS.has(c) || BELOW_VOWELS.has(c)

/** between a consonant and the mark above or below it (em) */
export const MARK_GAP = 0.07
/**
 * How far a mark reaches past the consonant's right leg (em), as in Thai type (Sarabun, measured): the flick of ั ้ ์
 * goes over it, ่ ี ื stand on it. Ending every mark at the leg put ั and ์ too far left.
 */
export const OVERHANG: Record<string, number> = { '\u0E31': 0.12, '\u0E49': 0.08, '\u0E4A': 0.07, '\u0E4B': 0.06, '\u0E4C': 0.06, '\u0E4D': 0.05, '\u0E36': 0.03, '\u0E47': -0.03 }
/** between a vowel above and the tone mark over it (em) */
export const TONE_GAP = 0.05
/** how far marks move left on ป ฝ ฟ ฬ (em) */
export const TALL_SHIFT = 0.16
/** gap left for a character the handwriting doesn't have (em) */
export const MISSING_ADVANCE = 0.55
/** a space when the handwriting has none (em) */
export const SPACE_ADVANCE = 0.32
/** pen width as a share of the letter size, when the handwriting doesn't say */
export const DEFAULT_THICKNESS = 0.055

export interface Cluster {
  base: string
  above: string[]
  tones: string[]
  below: string[]
  /** index of the base in the text */
  at: number
}

/** how many letters before a letter have a say in how it looks */
const CONTEXT = 6
/**
 * What each letter's look is chosen by: itself and the few letters before it. Not its place in the text: a word added
 * in the middle would change every letter after it.
 */
export function contextIds(bases: string[]): number[] {
  const code = bases.map((b) => b.codePointAt(0) ?? 0)
  let run = 0
  return code.map((c, i) => {
    run = i > 0 && code[i - 1] === c ? run + 1 : 0
    let h = mix(run, c)
    for (let k = Math.max(0, i - CONTEXT); k < i; k++) h = mix(h, code[k])
    return h
  })
}

/** text → clusters (one line, no newlines) */
export function clusters(text: string): Cluster[] {
  const out: Cluster[] = []
  const chars = Array.from(text)
  let i = 0
  for (const ch of chars) {
    const cur = out[out.length - 1]
    if (isMark(ch) && cur && cur.base !== ' ') {
      if (ABOVE_VOWELS.has(ch)) cur.above.push(ch)
      else if (TONE_MARKS.has(ch)) cur.tones.push(ch)
      else cur.below.push(ch)
    } else if (ch === SARA_AM) {
      // ำ: the circle on the consonant (after any tone mark), then า
      if (cur && cur.base !== ' ') cur.above.push(NIKHAHIT)
      out.push({ base: SARA_AA, above: [], tones: [], below: [], at: i })
    } else {
      // a mark with nothing to sit on stands alone
      out.push({ base: ch, above: [], tones: [], below: [], at: i })
    }
    i++
  }
  return out
}

/** a small fast random generator (same seed → same numbers) */
export function rng(seed: number) {
  let a = seed >>> 0 || 0x9e3779b9
  return () => {
    a = (a + 0x6d2b79f5) >>> 0
    let t = a
    t = Math.imul(t ^ (t >>> 15), t | 1)
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}

const mix = (a: number, b: number) => ((Math.imul(a ^ 0x5bd1e995, 2654435761) ^ Math.imul(b + 0x27d4eb2f, 0x165667b1)) >>> 0)

type Placed = { glyph: Glyph; dx: number; dy: number }
/** the version of each key used last, and when */
type LastUsed = Map<string, { version: number; n: number }>
interface LaidCluster {
  /** em */
  advance: number
  parts: Placed[]
  missing: string[]
  space: boolean
  at: number
  /** index after its last character */
  end: number
  /** what its look is chosen by (contextIds) */
  id: number
  /** which letter, which marks, which versions: the same look has the same strokes */
  look: string
  /** em, before this letter: closer to or further from the one before it */
  kern?: number
  /** not (all) written yet: this cluster's text, drawn in the Text tool's font instead of ink */
  fallback?: string
}

/** pick a written version of a key: by seed, avoiding the one used just before for the same key */
function pick(hw: Handwriting, key: string, r: () => number, last: LastUsed, n: number): Glyph | null {
  const vs = hw.glyphs[key]
  if (!vs || vs.length === 0) return null
  let k = Math.floor(r() * vs.length)
  const before = last.get(key)
  if (vs.length > 1 && before && before.version === k && n - before.n <= CONTEXT) k = (k + 1) % vs.length
  last.set(key, { version: k, n })
  return vs[k]
}

/** width of text in the plain font, in em, when the caller can't measure it */
export function estimateWidth(text: string): number {
  let w = 0
  for (const ch of Array.from(text)) {
    if (isMark(ch) || ch === NIKHAHIT) continue
    if (/[\u0E00-\u0E7F]/.test(ch)) w += 0.58
    else if (/[il.,:;'|!]/.test(ch)) w += 0.28
    else if (/[mwMW@%]/.test(ch)) w += 0.82
    else if (/[A-Z]/.test(ch)) w += 0.66
    else if (/[0-9]/.test(ch)) w += 0.56
    else w += 0.52
  }
  return Math.max(0.2, w)
}

/** how far apart neighbouring letters' ink should sit (em) */
export const LETTER_GAP = 0.13
const BAND = 0.08
const BANDS = 18
const BAND_TOP = -1
const profiles = new WeakMap<Glyph, { left: number[]; right: number[] } | { none: true }>()

/** a letter's left and right edge at each height */
function profile(g: Glyph) {
  const known = profiles.get(g)
  if (known) return 'none' in known ? null : known
  const left: number[] = new Array(BANDS).fill(Infinity)
  const right: number[] = new Array(BANDS).fill(-Infinity)
  let n = 0
  const mark = (x: number, y: number) => {
    const b = Math.max(0, Math.min(BANDS - 1, Math.floor((y - BAND_TOP) / BAND)))
    // a little of the bands above and below too: ink needs air on every side
    for (let k = Math.max(0, b - 1); k <= Math.min(BANDS - 1, b + 1); k++) {
      if (x < left[k]) left[k] = x
      if (x > right[k]) right[k] = x
    }
  }
  for (const s of g.strokes) {
    for (let i = 0; i + 2 < s.length; i += 3) {
      n++
      mark(s[i], s[i + 1])
      if (i + 5 >= s.length) continue
      const steps = Math.min(40, Math.ceil(Math.abs(s[i + 4] - s[i + 1]) / (BAND / 2)))
      for (let q = 1; q < steps; q++) mark(s[i] + ((s[i + 3] - s[i]) * q) / steps, s[i + 1] + ((s[i + 4] - s[i + 1]) * q) / steps)
    }
  }
  if (n < 2) {
    profiles.set(g, { none: true })
    return null
  }
  const p = { left, right }
  profiles.set(g, p)
  return p
}

/**
 * Natural spacing: move `b` so the ink of the two letters sits an even distance apart, judged by their shapes
 * (round letters and pairs like "To" or "AV" come closer; two upright strokes keep their room).
 */
export function kern(a: Glyph, b: Glyph, gap = LETTER_GAP): number {
  const d = opticalGap(a, b)
  return d === null ? 0 : Math.max(-0.22, Math.min(0.12, gap - d))
}

/** the distance the eye sees between two neighbouring letters (em); null when they can't be compared */
export function opticalGap(a: Glyph, b: Glyph): number | null {
  const pa = profile(a)
  const pb = profile(b)
  if (!pa || !pb) return null
  let min = Infinity
  let sum = 0
  let n = 0
  for (let k = 0; k < BANDS; k++) {
    if (pa.right[k] === -Infinity || pb.left[k] === Infinity) continue
    const d = a.advance - pa.right[k] + pb.left[k]
    min = Math.min(min, d)
    sum += Math.min(d, 0.5)
    n++
  }
  if (!n) return null
  return min + Math.min(0.12, Math.max(0, sum / n - min) * 0.4)
}

export interface Ink {
  left: number
  right: number
  top: number
  bottom: number
}
export function inkOf(strokes: number[][]): Ink {
  const b = { left: Infinity, right: -Infinity, top: Infinity, bottom: -Infinity }
  for (const s of strokes)
    for (let i = 0; i + 1 < s.length; i += 3) {
      b.left = Math.min(b.left, s[i])
      b.right = Math.max(b.right, s[i])
      b.top = Math.min(b.top, s[i + 1])
      b.bottom = Math.max(b.bottom, s[i + 1])
    }
  return b
}

/**
 * Where a consonant's right leg stands: what vowels and tone marks line up with. Measured across the letter at several
 * heights, so a tail at the top (ส ศ), a stroke through the leg (ษ) or a loop at the foot (น) doesn't move them.
 */
export function legOf(strokes: number[][]): number {
  const found: number[] = []
  for (let y = -0.4; y < -0.09; y += 0.05) {
    let x = -Infinity
    for (const s of strokes)
      for (let i = 0; i + 4 < s.length; i += 3) {
        const [x1, y1, x2, y2] = [s[i], s[i + 1], s[i + 3], s[i + 4]]
        if ((y1 <= y && y2 >= y) || (y2 <= y && y1 >= y)) x = Math.max(x, y1 === y2 ? Math.max(x1, x2) : x1 + ((x2 - x1) * (y - y1)) / (y2 - y1))
      }
    if (x > -Infinity) found.push(x)
  }
  if (found.length < 3) return inkOf(strokes).right
  return found.sort((a, b) => a - b)[Math.floor(found.length / 4)]
}

const tidied = new WeakMap<Glyph, Glyph>()
/**
 * A vowel or tone mark on its own: a consonant written with it (the box used to show a ก to write over) is left out,
 * and so is the foot in the "without its foot" boxes; the mark then ends at x = 0.
 */
export function tidyMark(key: string, g: Glyph): Glyph {
  const mark = isMark(key)
  if (!mark && !key.endsWith('.nofoot')) return g
  const known = tidied.get(g)
  if (known) return known
  const below = BELOW_VOWELS.has(key)
  const keep = g.strokes.filter((s) => {
    const b = inkOf([s])
    const mid = (b.top + b.bottom) / 2
    if (!mark) return mid < 0.06
    return below ? mid > -0.05 : mid < -0.42
  })
  let strokes = keep.length ? keep : g.strokes
  if (mark) {
    const { right } = inkOf(strokes)
    if (Number.isFinite(right) && Math.abs(right) > 0.0005) strokes = strokes.map((s) => s.map((v, i) => (i % 3 === 0 ? v - right : v)))
  }
  const out = strokes === g.strokes ? g : { ...g, strokes }
  tidied.set(g, out)
  return out
}

const set = (t: string) => new Set(Array.from(t))
const TALL_LATIN = set('bdfhklABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789')
const SMALL_LATIN = set('acemnorsuvwxz')
const TAIL_LATIN = set('gpqy')
const THAI_TALL = set('ปฝฟฬ')
const THAI_FOOT = set('ญฐฎฏฤฦ')
const THAI_HIGH = set('โใไ')
const THAI_FLAT = set('กขฃคฅฆงจฉชซฌฑฒณดตถทธนบผพภมยรลวศษสหอฮะาเแ')
const MARK_HEIGHT: Record<string, number> = { '\u0E31': 0.2, '\u0E34': 0.16, '\u0E35': 0.18, '\u0E36': 0.18, '\u0E37': 0.19, '\u0E47': 0.2, '\u0E4D': 0.13, '\u0E48': 0.15, '\u0E49': 0.17, '\u0E4A': 0.18, '\u0E4B': 0.18, '\u0E4C': 0.2, '\u0E4E': 0.2, '\u0E38': 0.2, '\u0E39': 0.22, '\u0E3A': 0.08 }

/** where a letter's ink should start and end (em; baseline 0, up is negative); null when its size says little (, - .) */
export function properSize(key: string): [number, number] | null {
  if (MARK_HEIGHT[key]) return [-MARK_HEIGHT[key], 0]
  const c = key.replace('.nofoot', '')
  if (TALL_LATIN.has(c)) return [-0.72, 0]
  if (SMALL_LATIN.has(c)) return [-0.48, 0]
  if (TAIL_LATIN.has(c)) return [-0.48, 0.28]
  if (c === 't' || c === 'i') return [-0.66, 0]
  if (c === 'j') return [-0.66, 0.28]
  if (THAI_TALL.has(c)) return [-0.76, 0]
  if (THAI_FOOT.has(c)) return [-0.54, key.endsWith('.nofoot') ? 0 : 0.24]
  if (THAI_HIGH.has(c)) return [-0.82, 0]
  if (THAI_FLAT.has(c)) return [-0.54, 0]
  return null
}

/** how much a letter may differ from its proper height and stay as written (marks more: they're small) */
const SIZE_ROOM = 0.08
const sized = new WeakMap<Glyph, Glyph>()
/**
 * The letter measured from its top to its bottom and brought to its proper size and place on the line, however big
 * or small it was written. Its shape is kept, and a little of its own height too.
 */
export function fitGlyph(key: string, raw: Glyph): Glyph {
  const known = sized.get(raw)
  if (known) return known
  const g = tidyMark(key, raw)
  const want = properSize(key)
  const b = inkOf(g.strokes)
  const h = b.bottom - b.top
  let out = g
  if (want && h > 0.03) {
    const mark = isMark(key)
    const room = mark ? 0.2 : SIZE_ROOM
    const full = (want[1] - want[0]) / h
    const k = full > 1 + room ? full / (1 + room) : full < 1 - room ? full / (1 - room) : 1
    // on the line again: its bottom within a hair of where it belongs (a mark is placed by its ink anyway)
    const bottom = mark ? b.bottom * k : clamp(b.bottom * k, want[1] - 0.05, want[1] + 0.05)
    const dy = bottom - b.bottom * k
    const x0 = mark ? 0 : b.left
    if (Math.abs(k - 1) > 0.001 || Math.abs(dy) > 0.001)
      out = {
        advance: mark ? 0 : g.advance + (b.right - b.left) * (k - 1),
        strokes: g.strokes.map((s) => s.map((v, i) => (i % 3 === 0 ? x0 + (v - x0) * k : i % 3 === 1 ? v * k + dy : v))),
      }
  }
  sized.set(raw, out)
  return out
}
const clamp = (v: number, a: number, b: number) => Math.max(a, Math.min(b, v))

type Spot = Cluster & { end: number; id: number; n: number }
function layCluster(c: Spot, hw: Handwriting, seed: number, last: LastUsed, measure?: (text: string) => number): LaidCluster {
  const r = rng(mix(seed, c.id))
  const place = { at: c.at, end: c.end, id: c.id }
  const missing: string[] = []
  if (c.base === ' ' || c.base === '\t') {
    const g = pick(hw, ' ', r, last, c.n)
    return { advance: (hw.wordGap || g?.advance || SPACE_ADVANCE) * (c.base === '\t' ? 4 : 1), parts: [], missing, space: true, look: '', ...place }
  }
  const parts: Placed[] = []
  // ญ ฐ with a vowel below: their version without the foot, when written
  let baseKey = c.base
  if (FOOTED.has(c.base) && c.below.length && hw.glyphs[`${c.base}.nofoot`]?.length) baseKey = `${c.base}.nofoot`
  const picked = pick(hw, baseKey, r, last, c.n)
  const base = picked && fitGlyph(baseKey, picked)
  let advance: number
  if (base) {
    parts.push({ glyph: base, dx: 0, dy: 0 })
    advance = base.advance
  } else {
    missing.push(c.base)
    advance = MISSING_ADVANCE
  }
  // marks end at the consonant's right leg, just clear of its ink
  const ink = base ? inkOf(base.strokes) : null
  const solid = ink && Number.isFinite(ink.right) && ink.right > ink.left
  const right = solid ? legOf(base!.strokes) : advance * 0.92
  // (the ink has a width: the gap is what's seen between two lines, not between their middles)
  const pen = hw.thickness ?? DEFAULT_THICKNESS
  const gap = hw.markGap ?? MARK_GAP + pen * 0.7
  let ceiling = (TALL.has(c.base) || !solid ? -0.52 : Math.min(-0.3, Math.max(-0.75, ink.top))) - gap
  const edge = right - (TALL.has(c.base) ? TALL_SHIFT : 0)
  const put = (m: string, above: boolean, next: number) => {
    const raw = pick(hw, m, r, last, c.n)
    if (!raw) {
      missing.push(m)
      return
    }
    const g = fitGlyph(m, raw)
    const b = inkOf(g.strokes)
    if (!Number.isFinite(b.top)) return
    if (above) {
      parts.push({ glyph: g, dx: edge + (OVERHANG[m] ?? 0), dy: ceiling - b.bottom })
      ceiling -= b.bottom - b.top + next
    } else parts.push({ glyph: g, dx: right, dy: Math.max(0, Math.min(0.3, solid ? ink.bottom : 0)) + gap - b.top })
  }
  for (const m of c.above) put(m, true, TONE_GAP + pen * 0.6)
  for (const m of c.tones) put(m, true, TONE_GAP + pen * 0.6)
  for (const m of c.below) put(m, false, 0)
  if (missing.length) {
    // something here isn't written yet: the whole cluster in the plain font (never half ink, half gap)
    const text = c.base + c.above.join('') + c.below.join('') + c.tones.join('')
    const em = measure ? measure(text) : estimateWidth(text)
    return { advance: em + 0.06, parts: [], missing, space: false, look: '', fallback: text, ...place }
  }
  const used = [baseKey, ...c.above, ...c.tones, ...c.below].map((k) => k + (last.get(k)?.version ?? 0)).join('')
  return { advance, parts, missing, space: false, look: `${c.id}${used}`, ...place }
}

type Segmenter = { segment: (t: string) => Iterable<{ index: number }> }
let thaiWords: Segmenter | undefined
function thaiSegmenter(): Segmenter | undefined {
  const Seg = (Intl as unknown as { Segmenter?: new (l: string, o: { granularity: string }) => Segmenter }).Segmenter
  return (thaiWords ??= Seg && new Seg('th', { granularity: 'word' }))
}

/** words (and the spaces between them) of one paragraph (which starts at `start` in the text), as runs of clusters */
function words<C extends Cluster>(cs: C[], text: string, start: number): C[][] {
  // boundaries: at spaces, and (Thai) where Intl.Segmenter puts word breaks
  const breaks = new Set<number>()
  if (/[\u0E00-\u0E7F]/.test(text)) {
    try {
      // indexes in UTF-16 → in code points (Array.from)
      const cp: number[] = []
      let n = 0
      for (const ch of text) {
        cp.push(n)
        n += ch.length
      }
      const byUnit = new Map(cp.map((u, i) => [u, i]))
      for (const s of thaiSegmenter()?.segment(text) ?? []) {
        const i = byUnit.get(s.index)
        if (i !== undefined) breaks.add(start + i)
      }
    } catch {
      /* no Thai segmentation here: clusters only */
    }
  }
  const out: C[][] = []
  let cur: C[] = []
  for (const c of cs) {
    const sp = c.base === ' ' || c.base === '\t'
    if (sp || (breaks.has(c.at) && cur.length && !(cur[cur.length - 1].base === ' '))) {
      if (cur.length) out.push(cur)
      cur = []
    }
    if (sp) {
      out.push([c])
      continue
    }
    cur.push(c)
  }
  if (cur.length) out.push(cur)
  return out
}

/** the text in the handwriting, as strokes in page points from the top-left */
export function handwrite(text: string, hw: Handwriting, opts: HandwriteOptions): Handwritten {
  const size = opts.size
  const width = opts.width > 0 ? opts.width : Infinity
  const mess = Math.max(0, Math.min(1, opts.messiness))
  const firstBaseline = opts.firstBaseline ?? size * 0.8
  const pen = (hw.thickness ?? DEFAULT_THICKNESS) * size * (opts.tool === 'pencil' ? 0.85 : 1)
  const last: LastUsed = new Map()
  const missing = new Set<string>()
  const strokes: Handwritten['strokes'] = []
  const texts: NonNullable<Handwritten['texts']> = []
  // lines of laid-out clusters; spaces that take no room (at a line's start or end) only matter to the caret
  const lines: LaidCluster[][] = []
  const heads: LaidCluster[][] = []
  const tails: LaidCluster[][] = []
  /** a paragraph's last line → the index where the paragraph ends */
  const ends = new Map<number, number>()
  const paras = text.replace(/\r\n?/g, '\n').split('\n')
  const read = paras.map((p) => clusters(p))
  const ids = contextIds(read.flatMap((cs, i) => (i ? ['\n', ...cs.map((c) => c.base)] : cs.map((c) => c.base))))
  let offset = 0
  let count = 0
  for (const [pi, para] of paras.entries()) {
    const start = offset
    const length = Array.from(para).length
    const cs: Spot[] = read[pi].map((c, i, all) => ({ ...c, at: c.at + start, end: start + (all[i + 1]?.at ?? length), id: ids[count + i], n: count + i }))
    count += cs.length + 1
    offset += length + 1
    let line: LaidCluster[] = []
    let head: LaidCluster[] = []
    let lineW = 0
    let before: LaidCluster | null = null
    const flush = () => {
      // no spaces at the end of a line
      const tail: LaidCluster[] = []
      while (line.length && line[line.length - 1].space) tail.unshift(line.pop()!)
      lines.push(line)
      heads.push(head)
      tails.push(tail)
      line = []
      head = []
      lineW = 0
    }
    for (const w of words(cs, para, start)) {
      const laid = w.map((c) => layCluster(c, hw, opts.seed, last, opts.measure))
      for (const l of laid) {
        if (before?.parts.length && l.parts.length) l.kern = kern(before.parts[0].glyph, l.parts[0].glyph, hw.letterGap ?? LETTER_GAP)
        // the person's own spacing on top (between letters in the normal font it would break up the word)
        if (before && !(before.fallback && l.fallback)) l.kern = (l.kern ?? 0) + (opts.spacing ?? 0)
        before = l
      }
      const ww = laid.reduce((s, l) => s + l.advance + (l.kern ?? 0), 0) * size
      if (laid.length === 1 && laid[0].space) {
        if (line.length) {
          line.push(laid[0])
          lineW += (laid[0].advance + (laid[0].kern ?? 0)) * size
        } else head.push(laid[0])
        continue
      }
      if (lineW + ww > width && line.length) flush()
      if (ww > width) {
        // a word longer than the line: split between clusters
        for (const l of laid) {
          const lw = (l.advance + (l.kern ?? 0)) * size
          if (lineW + lw > width && line.length) flush()
          line.push(l)
          lineW += lw
        }
        continue
      }
      line.push(...laid)
      lineW += ww
    }
    flush()
    ends.set(lines.length - 1, start + length)
  }
  let maxW = 0
  const lineWidths: number[] = []
  // where the caret goes before each character, and after the last
  const caret: Array<[line: number, x: number] | undefined> = opts.places ? new Array(offset) : []
  const lineEnds: number[] = []
  const letters: LetterPlace[] = []
  lines.forEach((line, n) => {
    const lr = rng(mix(opts.seed ^ 0x51ed27, n))
    // the whole line drifts a little up or down, and slopes a touch
    const lineDrift = (lr() - 0.5) * 0.06 * mess * size
    const lineSlope = (lr() - 0.5) * 0.012 * mess
    const baseY = firstBaseline + n * opts.lineHeight + lineDrift
    let x = 0
    for (const l of heads[n]) caret[l.at] = [n, 0]
    for (const [i, l] of line.entries()) {
      if (i > 0) x += (l.kern ?? 0) * size
      caret[l.at] = [n, x]
      for (const m of l.missing) missing.add(m)
      if (l.fallback) {
        // merged with the previous fallback on this line when they touch, so a word comes out as one piece of text
        const prev = texts[texts.length - 1]
        if (prev && prev.line === n && Math.abs(prev.x + prev.width - x) < 0.5) {
          prev.text += l.fallback
          prev.width += l.advance * size
          prev.end = l.end
        } else texts.push({ text: l.fallback, x, y: baseY, size, color: opts.color, line: n, width: l.advance * size, at: l.at, end: l.end })
      }
      if (!l.space && l.parts.length) {
        const r = rng(mix(opts.seed ^ 0x2545f491, l.id))
        const scale = size * (1 + (r() - 0.5) * 0.12 * mess)
        const slant = (r() - 0.5) * 0.14 * mess // shear: x += y * slant
        const dy = (r() - 0.5) * 0.06 * mess * size + x * lineSlope
        const from = strokes.length
        for (const p of l.parts) {
          for (const s of p.glyph.strokes) {
            const pts: number[] = new Array(s.length)
            for (let i = 0; i + 2 < s.length + 0; i += 3) {
              const gx = s[i] + p.dx
              const gy = s[i + 1] + p.dy
              pts[i] = x + (gx + gy * -slant) * scale
              pts[i + 1] = baseY + dy + gy * scale
              pts[i + 2] = s[i + 2]
            }
            strokes.push({ points: pts, size: pen, color: opts.color, line: n })
          }
        }
        if (opts.places) letters.push({ at: l.at, end: l.end, line: n, x, y: baseY + dy, look: l.look, from, to: strokes.length })
      }
      const jitter = l.space ? 0 : (rng(mix(opts.seed ^ 0x1b873593, l.id))() - 0.5) * 0.06 * mess
      x += (l.advance + jitter) * size
    }
    lineWidths.push(x)
    maxW = Math.max(maxW, x)
    if (!opts.places) return
    for (const l of tails[n]) {
      x += (l.kern ?? 0) * size
      caret[l.at] = [n, x]
      x += l.advance * size
    }
    lineEnds.push(x)
    const end = ends.get(n)
    if (end !== undefined) caret[end] = [n, x]
  })
  const height = lines.length ? firstBaseline + (lines.length - 1) * opts.lineHeight + size * 0.35 : 0
  const out: Handwritten = { strokes, texts, width: maxW, height, missing: [...missing], lines: lines.length, lineWidths }
  if (opts.places) out.places = inUnits(paras.join('\n'), caret, lineEnds, letters, texts)
  return out
}

/** places counted in characters → in UTF-16 units, as the apps' text boxes count */
function inUnits(text: string, caret: Array<[number, number] | undefined>, lineEnds: number[], letters: LetterPlace[], texts: NonNullable<Handwritten['texts']>): Places {
  const unit: number[] = []
  let u = 0
  for (const ch of text) {
    unit.push(u)
    u += ch.length
  }
  unit.push(u)
  // between a letter and its own mark: after both (the marks belong to the letter)
  const spots: Array<[number, number]> = new Array(u + 1)
  let next: [number, number] = caret[unit.length - 1] ?? [0, 0]
  for (let i = unit.length - 1; i >= 0; i--) {
    for (let k = (unit[i + 1] ?? u + 1) - 1; k > unit[i]; k--) spots[k] = next
    next = caret[i] ?? next
    spots[unit[i]] = next
  }
  for (const l of [...letters, ...texts]) {
    l.at = unit[l.at]
    l.end = unit[l.end]
  }
  return { carets: spots, lineEnds, letters }
}

/** which keys a handwriting still needs, for a set of characters (the grid's progress) */
export function missingKeys(hw: Pick<Handwriting, 'glyphs'>, keys: string[]): string[] {
  return keys.filter((k) => !hw.glyphs[k]?.length)
}
