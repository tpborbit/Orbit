// Learn my spacing: lines written with a known spacing give that spacing back.
import { describe, expect, it } from 'vitest'
import { handwrite } from './engine'
import { learn, withLearned, type WrittenLine } from './learn'
import { testHandwriting } from './testHand'
import type { Handwriting } from './types'

/** "written" by the engine itself with the given spacing, at `scale` of the grid's size */
function write(hw: Handwriting, text: string, scale = 1): WrittenLine {
  const r = handwrite(text, hw, { size: 100, color: '#000', width: Infinity, lineHeight: 130, messiness: 0, seed: 3, firstBaseline: 0 })
  return { text, strokes: r.strokes.map((s) => s.points.map((v, i) => (i % 3 === 2 ? v : (v / 100) * scale))) }
}
const EN = ['the quick brown fox', 'jumps over a lazy dog', 'mast cells and blood']
const TH = ['กินยา หลังอาหาร', 'ปวดหัว มีไข้ต่ำ', 'น้ำตาล ในเลือด']

describe('learn my spacing', () => {
  it('finds every letter and gives the letter spacing back', () => {
    const base = testHandwriting()
    const tight = learn(EN.map((t) => write({ ...base, letterGap: 0.06 }, t)), base)
    const wide = learn(EN.map((t) => write({ ...base, letterGap: 0.2 }, t)), base)
    expect(tight.lines).toEqual([{ found: 16, of: 16 }, { found: 17, of: 17 }, { found: 17, of: 17 }])
    expect(tight.letterGap).toBeGreaterThan(0.03)
    expect(tight.letterGap).toBeLessThan(0.1)
    expect(wide.letterGap).toBeGreaterThan(0.16)
    expect(wide.letterGap).toBeLessThan(0.24)
  })
  it('measures on the grid’s scale when written smaller', () => {
    const base = testHandwriting()
    const hw = { ...base, letterGap: 0.18, wordGap: 0.5 }
    const a = learn(EN.map((t) => write(hw, t)), base)
    const b = learn(EN.map((t) => write(hw, t, 0.5)), base)
    expect(b.letterGap).toBeCloseTo(a.letterGap!, 1)
    expect(b.wordGap).toBeCloseTo(a.wordGap!, 1)
    expect(a.wordGap).toBeGreaterThan(0.38)
    expect(a.wordGap).toBeLessThan(0.62)
  })
  it('Thai: marks stay with their consonant, and their height is learned', () => {
    const base = testHandwriting()
    const l = learn(TH.map((t) => write({ ...base, markGap: 0.15 }, t)), base)
    for (const x of l.lines) expect(x.found).toBe(x.of)
    expect(l.markGap).toBeGreaterThan(0.1)
    expect(l.markGap).toBeLessThan(0.2)
  })
  it('joined-up writing is left out, not guessed', () => {
    const l = learn([{ text: 'the quick brown fox', strokes: [[0, 0, 0.5, 5, -0.4, 0.5, 9, 0, 0.5]] }], testHandwriting())
    expect(l.lines).toEqual([{ found: 0, of: 16 }])
    expect(l.letterGap).toBeUndefined()
    expect(l.versions).toEqual([])
  })
  it('keeps letters as extra versions, never more than three', () => {
    const base = testHandwriting({ versions: 2 })
    const l = learn(EN.map((t) => write(base, t)), base)
    const n = withLearned(base, l, true)
    expect(n.glyphs.o.length).toBe(3)
    expect(withLearned(base, l, false).glyphs.o.length).toBe(2)
  })
})
