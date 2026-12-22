/**
 * "Learn my spacing": a few lines the person wrote, whose words we know → how their letters sit together.
 *
 * The strokes of each word are gathered into as many letters as the word has (strokes above or below each other
 * belong together). Joined-up words can't be split that way and are left out rather than guessed.
 */
import { clusters, fitGlyph, inkOf, isMark, opticalGap, type Cluster, type Ink } from './engine'
import type { Glyph, Handwriting } from './types'

export interface WrittenLine {
  text: string
  /** strokes in em of the writing box, baseline y = 0, x from the box's left: [x, y, pressure, …] */
  strokes: number[][]
}

export interface Learned {
  letterGap?: number
  wordGap?: number
  markGap?: number
  /** per line: letters told apart, of how many */
  lines: Array<{ found: number; of: number }>
  /** letters seen, ready to keep as extra versions */
  versions: Array<{ key: string; glyph: Glyph }>
}

interface Group {
  strokes: number[][]
  ink: Ink
}

const median = (v: number[]) => {
  const s = [...v].sort((a, b) => a - b)
  return s.length ? (s.length % 2 ? s[(s.length - 1) / 2] : (s[s.length / 2 - 1] + s[s.length / 2]) / 2) : NaN
}
const clamp = (v: number, a: number, b: number) => Math.max(a, Math.min(b, v))
const join = (a: Group, b: Group): Group => {
  const strokes = [...a.strokes, ...b.strokes]
  return { strokes, ink: inkOf(strokes) }
}
/** how far b starts after a ends (below 0: they overlap) */
const between = (a: Group, b: Group) => b.ink.left - a.ink.right

/** strokes, left to right, merged until there are `n` groups; null when there are fewer to begin with */
function group(strokes: number[][], n: number): Group[] | null {
  const gs: Group[] = strokes.map((s) => ({ strokes: [s], ink: inkOf([s]) })).sort((a, b) => a.ink.left + a.ink.right - b.ink.left - b.ink.right)
  while (gs.length > n) {
    let at = 0
    let best = Infinity
    for (let i = 0; i + 1 < gs.length; i++) {
      const w = Math.max(0.02, Math.min(gs[i].ink.right - gs[i].ink.left, gs[i + 1].ink.right - gs[i + 1].ink.left))
      // overlapping by most of the narrower one counts most (a t's bar, an i's dot, a mark over its consonant)
      const d = between(gs[i], gs[i + 1])
      const score = d < 0 ? Math.max(-1, d / w) - 1 : d
      if (score < best) {
        best = score
        at = i
      }
    }
    gs.splice(at, 2, join(gs[at], gs[at + 1]))
  }
  return gs.length === n ? gs : null
}

/** one line's strokes shared out over its words, by the widest gaps */
function splitWords(strokes: number[][], count: number): Group[] | null {
  const gs = strokes.map((s) => ({ strokes: [s], ink: inkOf([s]) })).sort((a, b) => a.ink.left - b.ink.left)
  if (!gs.length) return null
  // runs of ink with nothing over the gap
  const runs: Group[] = []
  for (const g of gs) {
    const last = runs[runs.length - 1]
    if (last && g.ink.left <= last.ink.right) runs[runs.length - 1] = join(last, g)
    else runs.push(g)
  }
  if (runs.length < count) return null
  const cuts = runs
    .slice(1)
    .map((r, i) => ({ i, d: between(runs[i], r) }))
    .sort((a, b) => b.d - a.d)
    .slice(0, count - 1)
    .map((c) => c.i)
  const out: Group[] = []
  runs.forEach((r, i) => {
    if (i === 0 || cuts.includes(i - 1)) out.push(r)
    else out[out.length - 1] = join(out[out.length - 1], r)
  })
  return out
}

/** the consonant (or letter) and the mark strokes above it, apart */
function parts(c: Cluster, g: Group) {
  const isUp = (s: number[]) => {
    const b = inkOf([s])
    return (b.top + b.bottom) / 2 < -0.42
  }
  const isDown = (s: number[]) => inkOf([s]).top > -0.03
  const up = c.above.length + c.tones.length ? g.strokes.filter(isUp) : []
  const down = c.below.length ? g.strokes.filter((s) => !up.includes(s) && isDown(s)) : []
  const body = g.strokes.filter((s) => !up.includes(s) && !down.includes(s))
  return { body: body.length ? body : g.strokes, up: body.length ? up : [] }
}

export function learn(lines: WrittenLine[], hw: Handwriting): Learned {
  const gaps: number[] = []
  const spaces: number[] = []
  const markGaps: number[] = []
  const versions: Learned['versions'] = []
  const report: Learned['lines'] = []
  for (const line of lines) {
    const wanted = line.text.split(/\s+/).filter(Boolean).map((w) => clusters(w))
    const of = wanted.reduce((n, w) => n + w.length, 0)
    let found = 0
    const words = splitWords(line.strokes.filter((s) => s.length >= 3), wanted.length)
    const done = words?.map((w, i) => {
      const gs = group(w.strokes, wanted[i].length)
      return gs?.map((g, k) => ({ c: wanted[i][k], ...parts(wanted[i][k], g) })) ?? null
    })
    if (words && done) {
      // written smaller or bigger than the letters in the grid: measured on the grid's scale
      const ratios: number[] = []
      const downs: number[] = []
      for (const l of done.flatMap((w) => w ?? [])) {
        const raw = hw.glyphs[l.c.base]?.[0]
        const known = raw && fitGlyph(l.c.base, raw)
        if (!known) continue
        const a = inkOf(known.strokes)
        const b = inkOf(l.body)
        if (b.bottom - b.top > 0.05 && a.bottom - a.top > 0.05) {
          ratios.push((a.bottom - a.top) / (b.bottom - b.top))
          downs.push(b.bottom - a.bottom / ratios[ratios.length - 1])
        }
      }
      const k = ratios.length ? clamp(median(ratios), 0.2, 5) : 1
      const drop = downs.length ? median(downs) : 0
      const scaled = (ss: number[][]) => ss.map((s) => s.map((v, i) => (i % 3 === 2 ? v : (i % 3 === 1 ? v - drop : v) * k)))
      for (const w of done) {
        if (!w) continue
        found += w.length
        const gl = w.map((l) => ({ advance: 0, strokes: scaled(l.body) }) as Glyph)
        gl.forEach((g, i) => {
          if (i > 0) {
            const d = opticalGap(gl[i - 1], g)
            if (d !== null) gaps.push(d)
          }
          const l = w[i]
          const b = inkOf(g.strokes)
          if (l.up.length && l.c.above.length + l.c.tones.length === 1) markGaps.push(b.top - inkOf(scaled(l.up)).bottom)
          // kept as another version when it looks like the letter in the grid
          const raw = hw.glyphs[l.c.base]?.[0]
        const known = raw && fitGlyph(l.c.base, raw)
          if (!known || isMark(l.c.base)) return
          const a = inkOf(known.strokes)
          const rw = (b.right - b.left) / Math.max(0.03, a.right - a.left)
          const rh = (b.bottom - b.top) / Math.max(0.03, a.bottom - a.top)
          if (rh < 0.7 || rh > 1.4 || (a.right - a.left > 0.12 && (rw < 0.6 || rw > 1.6))) return
          versions.push({
            key: l.c.base,
            glyph: { advance: +(b.right - b.left + 0.16).toFixed(3), strokes: g.strokes.map((s) => s.map((v, q) => +(q % 3 === 0 ? v - b.left + 0.04 : v).toFixed(3))) },
          })
        })
      }
      for (let i = 1; i < words.length; i++) spaces.push(between(words[i - 1], words[i]) * k)
    }
    report.push({ found, of })
  }
  const out: Learned = { lines: report, versions }
  // a handful of gaps at least: one slip shouldn't set the spacing
  if (gaps.length >= 6) out.letterGap = +clamp(median(gaps), -0.02, 0.32).toFixed(3)
  // the engine's space sits between two letters that already bring about 0.16 of their own
  if (spaces.length >= 2) out.wordGap = +clamp(median(spaces) - 0.12, 0.12, 0.8).toFixed(3)
  if (markGaps.length >= 2) out.markGap = +clamp(median(markGaps), 0.02, 0.22).toFixed(3)
  return out
}

/** the handwriting with what was learned (and, if asked, the new versions: up to 3 of each letter) */
export function withLearned(hw: Handwriting, l: Learned, keepVersions: boolean): Handwriting {
  const glyphs = { ...hw.glyphs }
  if (keepVersions) for (const v of l.versions) if ((glyphs[v.key]?.length ?? 0) < 3) glyphs[v.key] = [...(glyphs[v.key] ?? []), v.glyph]
  return {
    ...hw,
    glyphs,
    ...(l.letterGap !== undefined ? { letterGap: l.letterGap } : {}),
    ...(l.wordGap !== undefined ? { wordGap: l.wordGap } : {}),
    ...(l.markGap !== undefined ? { markGap: l.markGap } : {}),
  }
}

