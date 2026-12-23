// The handwriting engine: layout, wrapping, versions by seed, missing letters, Thai marks.
import { describe, expect, it } from 'vitest'
import { clusters, fitGlyph, handwrite, inkOf, legOf, kern, LETTER_GAP, DEFAULT_THICKNESS, MARK_GAP, OVERHANG, TALL_SHIFT, tidyMark, TONE_GAP } from './engine'
import { testHandwriting } from './testHand'
import type { Glyph, Handwriting, HandwriteOptions } from './types'

const opts = (o: Partial<HandwriteOptions> = {}): HandwriteOptions => ({ size: 20, color: '#111', width: Infinity, lineHeight: 30, messiness: 0, seed: 1, ...o })
const now = '2026-12-21T00:00:00.000Z'
/** a handwriting where each glyph is one point, so positions can be read exactly */
function dots(map: Record<string, { adv: number; x?: number; y?: number }[]>): Handwriting {
  const glyphs: Record<string, Glyph[]> = {}
  for (const [k, vs] of Object.entries(map)) glyphs[k] = vs.map((v) => ({ advance: v.adv, strokes: [[v.x ?? 0, v.y ?? 0, 0.5]] }))
  return { id: 'h', name: 'dots', glyphs, createdAt: now, updatedAt: now }
}

describe('handwrite: English', () => {
  it('writes each letter at its place on the baseline, in page points', () => {
    const hw = dots({ a: [{ adv: 0.5 }], b: [{ adv: 0.4 }] })
    const r = handwrite('ab', hw, opts())
    expect(r.strokes).toHaveLength(2)
    expect(r.strokes[0].points.slice(0, 2)).toEqual([0, 16]) // baseline 0.8 × 20
    expect(r.strokes[1].points[0]).toBeCloseTo(10) // after a's 0.5 em
    expect(r.width).toBeCloseTo(18)
    expect(r.missing).toEqual([])
    expect(r.lines).toBe(1)
    expect(r.strokes[0].color).toBe('#111')
  })
  it('wraps at word ends and keeps newlines', () => {
    const hw = testHandwriting()
    const one = handwrite('hello world again', hw, opts({ width: 1e9 }))
    expect(one.lines).toBe(1)
    const wrapped = handwrite('hello world again', hw, opts({ width: 120 }))
    expect(wrapped.lines).toBeGreaterThan(1)
    expect(wrapped.width).toBeLessThanOrEqual(120)
    expect(handwrite('a\nb\n\nc', hw, opts()).lines).toBe(4)
    // line 2's strokes sit one line height lower
    const two = handwrite('a\na', dots({ a: [{ adv: 0.5 }] }), opts())
    expect(two.strokes[1].points[1] - two.strokes[0].points[1]).toBeCloseTo(30)
  })
  it('splits a word longer than the line', () => {
    const r = handwrite('aaaaaaaaaaaaaaaaaaaa', dots({ a: [{ adv: 0.5 }] }), opts({ width: 50 }))
    expect(r.lines).toBe(4)
  })
  it('the same seed always looks the same; another seed picks other versions', () => {
    const hw = testHandwriting({ versions: 3 })
    const a = JSON.stringify(handwrite('banana banana', hw, opts({ seed: 7, messiness: 0.6 })).strokes)
    expect(JSON.stringify(handwrite('banana banana', hw, opts({ seed: 7, messiness: 0.6 })).strokes)).toBe(a)
    expect(JSON.stringify(handwrite('banana banana', hw, opts({ seed: 8, messiness: 0.6 })).strokes)).not.toBe(a)
  })
  it('never uses the same version twice in a row when there are more', () => {
    const hw = dots({ a: [{ adv: 0.5, y: 0 }, { adv: 0.5, y: -0.1 }] })
    const ys = handwrite('aaaaaa', hw, opts()).strokes.map((s) => s.points[1])
    for (let i = 1; i < ys.length; i++) expect(ys[i]).not.toBe(ys[i - 1])
  })
  it('messiness moves letters a little, tidy does not', () => {
    const hw = dots({ a: [{ adv: 0.5 }] })
    const tidy = handwrite('aaaa', hw, opts()).strokes.map((s) => s.points[1])
    expect(new Set(tidy).size).toBe(1)
    const messy = handwrite('aaaa', hw, opts({ messiness: 1 })).strokes.map((s) => s.points[1])
    expect(new Set(messy).size).toBeGreaterThan(1)
    for (const y of messy) expect(Math.abs(y - 16)).toBeLessThan(2)
  })
  it('a letter it doesn’t have leaves a gap and is listed', () => {
    const r = handwrite('a€b', dots({ a: [{ adv: 0.5 }], b: [{ adv: 0.5 }] }), opts())
    expect(r.missing).toEqual(['€'])
    expect(r.strokes[1].points[0]).toBeGreaterThan(10)
  })
  it('pen width follows the size', () => {
    expect(handwrite('a', dots({ a: [{ adv: 0.5 }] }), opts({ size: 40 })).strokes[0].size).toBeCloseTo(2.2)
  })
})

describe('handwrite: Thai', () => {
  it('reads clusters: marks sit on their consonant, ำ is ํ + า', () => {
    const c = clusters('กี่น้ำ')
    expect(c.map((x) => x.base)).toEqual(['ก', 'น', 'า'])
    expect(c[0].above).toEqual(['ี'])
    expect(c[0].tones).toEqual(['่'])
    expect(c[1].tones).toEqual(['้'])
    expect(c[1].above).toEqual(['\u0E4D'])
    expect(clusters('ปู่')[0].below).toEqual(['ู'])
  })
  const hw = dots({ ก: [{ adv: 0.5 }], ป: [{ adv: 0.5 }], 'ี': [{ adv: 0, x: -0.1, y: -0.6 }], '่': [{ adv: 0, x: -0.1, y: -0.75 }], 'ู': [{ adv: 0, x: -0.1, y: 0.15 }], ญ: [{ adv: 0.6, y: 0.2 }], 'ญ.nofoot': [{ adv: 0.6, y: 0 }], 'ุ': [{ adv: 0, x: -0.1, y: 0.15 }] })
  const at = (r: ReturnType<typeof handwrite>, i: number) => r.strokes[i].points.slice(0, 2)
  it('a tone mark goes straight above the consonant, or higher over a vowel', () => {
    const alone = handwrite('ก่', hw, opts())
    const gap = MARK_GAP + DEFAULT_THICKNESS * 0.7
    const toneGap = TONE_GAP + DEFAULT_THICKNESS * 0.6
    const withVowel = handwrite('กี่', hw, opts())
    // ก at 0; the mark ends at its right edge (0.5 × 0.92 em), wherever in the box it was written
    expect(at(alone, 1)[0]).toBeCloseTo(0.46 * 20)
    expect(at(alone, 1)[1]).toBeCloseTo(16 - (0.52 + gap) * 20)
    expect(at(withVowel, 1)[1]).toBeCloseTo(16 - (0.52 + gap) * 20) // ี
    expect(at(withVowel, 2)[1]).toBeCloseTo(16 - (0.52 + gap + toneGap) * 20) // ่ over it
    // marks take no room: the next letter follows the consonant
    expect(handwrite('กี่ก', hw, opts()).strokes[3].points[0]).toBeCloseTo(10)
  })
  it('a ก written along with a mark is left out, and where it was written doesn’t matter', () => {
    const ka = [1.4, 0, 0.5, 1.4, -0.45, 0.5, 1.8, -0.45, 0.5, 1.8, 0, 0.5]
    const g = tidyMark('่', { advance: 0, strokes: [ka, [1.8, -0.9, 0.5, 1.8, -0.7, 0.5]] })
    expect(g.strokes).toHaveLength(1)
    expect(g.strokes[0].map((v) => +v.toFixed(3))).toEqual([0, -0.9, 0.5, 0, -0.7, 0.5])
    const below = tidyMark('ุ', { advance: 0, strokes: [ka, [1.7, 0.1, 0.5, 1.8, 0.3, 0.5]] })
    expect(below.strokes).toHaveLength(1)
    // the foot in "ญ without its foot"
    expect(tidyMark('ญ.nofoot', { advance: 0.6, strokes: [ka, [1.5, 0.1, 0.5, 1.7, 0.25, 0.5]] }).strokes).toHaveLength(1)
  })
  it('letters written too small, too big or off the line come out the proper size', () => {
    const box = (x0: number, x1: number, y0: number, y1: number) => ({ advance: x1 - x0 + 0.16, strokes: [[x0, y0, 0.5, x1, y0, 0.5, x1, y1, 0.5, x0, y1, 0.5]] })
    const small = fitGlyph('ก', box(0.04, 0.24, -0.45, -0.2))
    const b = inkOf(small.strokes)
    expect(b.bottom - b.top).toBeCloseTo(0.5, 1)
    expect(Math.abs(b.bottom)).toBeLessThan(0.06)
    expect(b.right - b.left).toBeCloseTo(0.4, 1) // its shape is kept
    expect(small.advance - (b.right - b.left)).toBeCloseTo(0.16)
    const big = inkOf(fitGlyph('a', box(0.04, 0.9, -0.9, 0)).strokes)
    expect(big.bottom - big.top).toBeLessThan(0.53)
    // near enough stays exactly as written, and so do commas and dashes
    const fine = box(0.04, 0.5, -0.5, 0)
    expect(fitGlyph('a', fine)).toBe(fine)
    const dash = box(0.04, 0.3, -0.3, -0.26)
    expect(fitGlyph('-', dash)).toBe(dash)
  })
  it('ุ and ี line up with the leg of ส, not the end of its tail', () => {
    const p = (...v: number[]) => v.flatMap((n, i) => (i % 2 ? [n, 0.5] : [n]))
    const leg = [p(0.04, -0.3, 0.2, -0.5, 0.45, -0.46, 0.46, 0)]
    const tail = p(0.44, -0.44, 0.75, -0.66)
    expect(legOf([...leg, tail])).toBeCloseTo(0.455, 1)
    expect(legOf([...leg, tail])).toBeLessThan(0.48)
    // a loop at the foot of น
    expect(legOf([...leg, p(0.46, -0.05, 0.6, -0.12, 0.46, -0.18)])).toBeLessThan(0.48)
    // too little to measure: its ink
    expect(legOf([p(0.1, -0.02, 0.4, 0)])).toBeCloseTo(0.4)
  })
  it('every vowel and tone mark ends at the leg of ส, wherever in the box it was written', () => {
    const p = (...v: number[]) => v.flatMap((n, i) => (i % 2 ? [n, 0.5] : [n]))
    const so = { advance: 0.72, strokes: [p(0.04, -0.3, 0.2, -0.5, 0.45, -0.46, 0.45, 0), p(0.44, -0.44, 0.75, -0.66)] }
    const marks = Array.from('\u0E31\u0E34\u0E35\u0E36\u0E37\u0E47\u0E48\u0E49\u0E4A\u0E4B\u0E4C\u0E4D\u0E38\u0E39')
    marks.forEach((m, i) => {
      const low = m === '\u0E38' || m === '\u0E39'
      const x = i * 0.1 - 0.5
      const mark = { advance: 0, strokes: [low ? p(x, 0.06, x + 0.2, 0.26) : p(x, -0.66, x + 0.2, -0.82)] }
      const hw = { id: 'x', name: 'x', createdAt: '', updatedAt: '', glyphs: { ส: [so], [m]: [mark] } }
      const r = handwrite('ส' + m, hw, { size: 100, color: '#000', width: 500, lineHeight: 130, messiness: 0, seed: 1 })
      const xs = r.strokes[2].points.filter((_, k) => k % 3 === 0)
      const leg = Math.max(...r.strokes[0].points.filter((_, k) => k % 3 === 0))
      // ั ้ ์ reach a little past it, as in type
      expect(Math.abs(Math.max(...xs) - leg - (OVERHANG[m] ?? 0) * 100)).toBeLessThan(3)
    })
  })
  it('ป moves marks above to the left of its tall stroke, not the ones below', () => {
    const ka = handwrite('กี', hw, opts())
    const pa = handwrite('ปี', hw, opts())
    expect(at(ka, 1)[0] - at(pa, 1)[0]).toBeCloseTo(TALL_SHIFT * 20)
    expect(at(handwrite('ปู', hw, opts()), 1)[0]).toBeCloseTo(at(handwrite('กู', hw, opts()), 1)[0])
  })
  it('ญ uses its version without the foot when ุ sits below', () => {
    expect(at(handwrite('ญ', hw, opts()), 0)[1]).toBeCloseTo(16 + 0.2 * 20)
    expect(at(handwrite('ญุ', hw, opts()), 0)[1]).toBeCloseTo(16)
  })
  it('mixed Thai and English, and a full synthetic hand has no gaps', () => {
    const r = handwrite('Histamine ยาต้านฮิสตามีน รุ่นที่ 2 ง่วงน้อยกว่า เภสัช ฟ้า ญาติ ฐาน น้ำ', testHandwriting(), opts({ width: 400 }))
    expect(r.missing).toEqual([])
    expect(r.strokes.length).toBeGreaterThan(40)
    expect(r.width).toBeLessThanOrEqual(400)
  })
  it('wraps Thai between words, not inside a cluster', () => {
    const r = handwrite('ยาต้านฮิสตามีนรุ่นที่สองง่วงน้อยกว่ารุ่นแรก', testHandwriting(), opts({ width: 120 }))
    expect(r.lines).toBeGreaterThan(1)
    expect(r.width).toBeLessThanOrEqual(120)
  })
})

describe('handwrite: letters not written yet use the plain font', () => {
  it('a missing letter becomes text in the plain font at its place; neighbours merge into one piece', () => {
    const hw = dots({ a: [{ adv: 0.5 }], ' ': [{ adv: 0.3 }] })
    const r = handwrite('a bcd a', hw, opts({ measure: (t) => t.length * 0.5 }))
    // only the two a's are ink
    expect(r.strokes).toHaveLength(2)
    expect(r.texts).toHaveLength(1)
    expect(r.texts?.[0].text).toBe('bcd')
    expect(r.texts?.[0].x).toBeCloseTo((0.5 + 0.3) * 20)
    expect(r.texts?.[0].y).toBeCloseTo(16) // on the baseline
    expect(r.missing.sort()).toEqual(['b', 'c', 'd'])
  })
  it('a Thai syllable with an unwritten mark comes out whole in the font, never half ink', () => {
    const hw = dots({ ก: [{ adv: 0.6 }], 'ี': [{ adv: 0 }] })
    const r = handwrite('กี่', hw, opts())
    expect(r.strokes).toHaveLength(0)
    expect(r.texts?.[0].text).toBe('กี่')
    expect(r.missing).toEqual(['่'])
  })
  it('a fully written text has no font parts', () => {
    const r = handwrite('hello', testHandwriting(), opts())
    expect(r.texts ?? []).toHaveLength(0)
  })
})

describe('natural spacing', () => {
  const g = (advance: number, ...strokes: number[][]): Glyph => ({ advance, strokes })
  const stem = g(0.2, [0.04, -0.7, 0.5, 0.04, 0, 0.5])
  const T = g(0.66, [0.04, -0.7, 0.5, 0.54, -0.7, 0.5], [0.29, -0.7, 0.5, 0.29, 0, 0.5])
  const o = g(0.56, [0.24, -0.45, 0.5, 0.04, -0.22, 0.5, 0.24, 0, 0.5, 0.44, -0.22, 0.5, 0.24, -0.45, 0.5])
  it('two upright strokes end up the usual distance apart', () => {
    expect(0.2 + kern(stem, stem)).toBeCloseTo(LETTER_GAP, 5)
  })
  it('a small o tucks in under the arm of a T; two stems don\'t', () => {
    expect(kern(T, o)).toBeLessThan(kern(stem, stem))
    expect(kern(T, o)).toBeLessThan(0)
  })
})

describe('adjustable spacing', () => {
  it('widens or tightens every gap by the same amount', () => {
    const hw = dots({ a: [{ adv: 0.5 }] })
    const x = (spacing: number) => handwrite('aaa', hw, opts({ spacing })).strokes.map((s) => s.points[0])
    expect(x(0)).toEqual([0, 10, 20])
    expect(x(0.1)[2]).toBeCloseTo(24)
    expect(x(-0.1)[2]).toBeCloseTo(16)
  })
  it('counts towards the line width when wrapping', () => {
    const r = handwrite('hello world again', testHandwriting(), opts({ width: 120, spacing: 0.2 }))
    expect(r.width).toBeLessThanOrEqual(120.01)
  })
})
