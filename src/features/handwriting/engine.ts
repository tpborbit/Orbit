/**
 * Typed text → the person's handwriting as strokes (see docs/handwriting.md).
 *
 * - Text is read as clusters: a base character with the Thai marks that sit on it (vowels above, tone marks,
 *   vowels below). "ำ" is ํ on the consonant plus า after it.
 * - Each letter uses one of its written versions, chosen by `seed` (the same text and seed always look the same),
 *   never the same version twice in a row when there are more.
 * - `messiness` (0…1) adds small differences in size, slant, height and spacing, so repeated letters don't look stamped.
 * - Marks: written over a faint ก, their consonant column ending at x = 0; placed at the consonant's right edge.
 *   A tone mark goes higher when a vowel is above too. ป ฝ ฟ ฬ (tall stroke on the right) move marks left.
 *   ญ ฐ use their "nofoot" version when ุ ู sits below.
 * - Lines wrap at word ends (Thai words through Intl.Segmenter when there is one, else between clusters); a word too
 *   long for a line is split between clusters. Newlines are kept.
 * - Characters the handwriting doesn't have leave a gap and are listed in `missing` (never dropped silently).
 */
import type { Glyph, Handwriting, HandwriteOptions, Handwritten } from './types'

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

/** how far a tone mark goes up when a vowel is above too (em) */
export const TONE_LIFT = 0.2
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
  /** index of the base in the text (for stable randomness) */
  at: number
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
interface LaidCluster {
  /** em */
  advance: number
  parts: Placed[]
  missing: string[]
  space: boolean
  at: number
  /** em, before this letter: closer to or further from the one before it */
  kern?: number
  /** not (all) written yet: this cluster's text, drawn in the Text tool's font instead of ink */
  fallback?: string
}

/** pick a written version of a key: by seed, avoiding the one used last time for the same key */
function pick(hw: Handwriting, key: string, r: () => number, last: Map<string, number>): Glyph | null {
  const vs = hw.glyphs[key]
  if (!vs || vs.length === 0) return null
  let k = Math.floor(r() * vs.length)
  if (vs.length > 1 && last.get(key) === k) k = (k + 1) % vs.length
  last.set(key, k)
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
export function kern(a: Glyph, b: Glyph): number {
  const pa = profile(a)
  const pb = profile(b)
  if (!pa || !pb) return 0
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
  if (!n) return 0
  const seen = min + Math.min(0.12, Math.max(0, sum / n - min) * 0.4)
  return Math.max(-0.22, Math.min(0.12, LETTER_GAP - seen))
}

function layCluster(c: Cluster, hw: Handwriting, seed: number, last: Map<string, number>, measure?: (text: string) => number): LaidCluster {
  const r = rng(mix(seed, c.at))
  const missing: string[] = []
  if (c.base === ' ' || c.base === '\t') {
    const g = pick(hw, ' ', r, last)
    return { advance: (g?.advance || SPACE_ADVANCE) * (c.base === '\t' ? 4 : 1), parts: [], missing, space: true, at: c.at }
  }
  const parts: Placed[] = []
  // ญ ฐ with a vowel below: their version without the foot, when written
  let baseKey = c.base
  if (FOOTED.has(c.base) && c.below.length && hw.glyphs[`${c.base}.nofoot`]?.length) baseKey = `${c.base}.nofoot`
  const base = pick(hw, baseKey, r, last)
  let advance: number
  if (base) {
    parts.push({ glyph: base, dx: 0, dy: 0 })
    advance = base.advance
  } else {
    missing.push(c.base)
    advance = MISSING_ADVANCE
  }
  // marks sit at the consonant's right edge (the advance includes a little spacing: 8% of it)
  const edge = advance * 0.92 - (TALL.has(c.base) ? TALL_SHIFT : 0)
  for (const m of c.above) {
    const g = pick(hw, m, r, last)
    if (g) parts.push({ glyph: g, dx: edge, dy: 0 })
    else missing.push(m)
  }
  const lift = c.above.length ? -TONE_LIFT : 0
  for (const m of c.tones) {
    const g = pick(hw, m, r, last)
    if (g) parts.push({ glyph: g, dx: edge, dy: lift })
    else missing.push(m)
  }
  const belowEdge = advance * 0.92
  for (const m of c.below) {
    const g = pick(hw, m, r, last)
    if (g) parts.push({ glyph: g, dx: belowEdge, dy: 0 })
    else missing.push(m)
  }
  if (missing.length) {
    // something here isn't written yet: the whole cluster in the plain font (never half ink, half gap)
    const text = c.base + c.above.join('') + c.below.join('') + c.tones.join('')
    const em = measure ? measure(text) : estimateWidth(text)
    return { advance: em + 0.06, parts: [], missing, space: false, at: c.at, fallback: text }
  }
  return { advance, parts, missing, space: false, at: c.at }
}

/** words (and the spaces between them) of one paragraph, as runs of clusters */
function words(cs: Cluster[], text: string): Cluster[][] {
  // boundaries: at spaces, and (Thai) where Intl.Segmenter puts word breaks
  const breaks = new Set<number>()
  const Seg = (Intl as unknown as { Segmenter?: new (l: string, o: { granularity: string }) => { segment: (t: string) => Iterable<{ index: number }> } }).Segmenter
  if (Seg && /[\u0E00-\u0E7F]/.test(text)) {
    try {
      // indexes in UTF-16 → in code points (Array.from)
      const cp: number[] = []
      let n = 0
      for (const ch of text) {
        cp.push(n)
        n += ch.length
      }
      const byUnit = new Map(cp.map((u, i) => [u, i]))
      for (const s of new Seg('th', { granularity: 'word' }).segment(text)) {
        const i = byUnit.get(s.index)
        if (i !== undefined) breaks.add(i)
      }
    } catch {
      /* no Thai segmentation here: clusters only */
    }
  }
  const out: Cluster[][] = []
  let cur: Cluster[] = []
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
  const last = new Map<string, number>()
  const missing = new Set<string>()
  const strokes: Handwritten['strokes'] = []
  const texts: NonNullable<Handwritten['texts']> = []
  // lines of laid-out clusters
  const lines: LaidCluster[][] = []
  let offset = 0
  for (const para of text.replace(/\r\n?/g, '\n').split('\n')) {
    const cs = clusters(para).map((c) => ({ ...c, at: c.at + offset }))
    offset += Array.from(para).length + 1
    let line: LaidCluster[] = []
    let lineW = 0
    let before: LaidCluster | null = null
    const flush = () => {
      // no spaces at the end of a line
      while (line.length && line[line.length - 1].space) line.pop()
      lines.push(line)
      line = []
      lineW = 0
    }
    for (const w of words(cs, para)) {
      const laid = w.map((c) => layCluster(c, hw, opts.seed, last, opts.measure))
      for (const l of laid) {
        if (before?.parts.length && l.parts.length) l.kern = kern(before.parts[0].glyph, l.parts[0].glyph)
        // the person's own spacing on top (between letters in the normal font it would break up the word)
        if (before && !(before.fallback && l.fallback)) l.kern = (l.kern ?? 0) + (opts.spacing ?? 0)
        before = l
      }
      const ww = laid.reduce((s, l) => s + l.advance + (l.kern ?? 0), 0) * size
      if (laid.length === 1 && laid[0].space) {
        if (line.length) {
          line.push(laid[0])
          lineW += (laid[0].advance + (laid[0].kern ?? 0)) * size
        }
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
  }
  let maxW = 0
  const lineWidths: number[] = []
  lines.forEach((line, n) => {
    const lr = rng(mix(opts.seed ^ 0x51ed27, n))
    // the whole line drifts a little up or down, and slopes a touch
    const lineDrift = (lr() - 0.5) * 0.06 * mess * size
    const lineSlope = (lr() - 0.5) * 0.012 * mess
    const baseY = firstBaseline + n * opts.lineHeight + lineDrift
    let x = 0
    for (const [i, l] of line.entries()) {
      if (i > 0) x += (l.kern ?? 0) * size
      for (const m of l.missing) missing.add(m)
      if (l.fallback) {
        // merged with the previous fallback on this line when they touch, so a word comes out as one piece of text
        const prev = texts[texts.length - 1]
        if (prev && prev.line === n && Math.abs(prev.x + prev.width - x) < 0.5) {
          prev.text += l.fallback
          prev.width += l.advance * size
        } else texts.push({ text: l.fallback, x, y: baseY, size, color: opts.color, line: n, width: l.advance * size })
      }
      if (!l.space && l.parts.length) {
        const r = rng(mix(opts.seed ^ 0x2545f491, l.at))
        const scale = size * (1 + (r() - 0.5) * 0.12 * mess)
        const slant = (r() - 0.5) * 0.14 * mess // shear: x += y * slant
        const dy = (r() - 0.5) * 0.06 * mess * size + x * lineSlope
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
      }
      const jitter = l.space ? 0 : (rng(mix(opts.seed ^ 0x1b873593, l.at))() - 0.5) * 0.06 * mess
      x += (l.advance + jitter) * size
    }
    lineWidths.push(x)
    maxW = Math.max(maxW, x)
  })
  const height = lines.length ? firstBaseline + (lines.length - 1) * opts.lineHeight + size * 0.35 : 0
  return { strokes, texts, width: maxW, height, missing: [...missing], lines: lines.length, lineWidths }
}

/** which keys a handwriting still needs, for a set of characters (the grid's progress) */
export function missingKeys(hw: Pick<Handwriting, 'glyphs'>, keys: string[]): string[] {
  return keys.filter((k) => !hw.glyphs[k]?.length)
}
