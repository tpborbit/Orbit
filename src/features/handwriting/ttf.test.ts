import { describe, expect, it } from 'vitest'
import { handwritingFont, UPM } from './ttf'
import { testHandwriting } from './testHand'

const view = (b: Uint8Array) => new DataView(b.buffer, b.byteOffset, b.byteLength)
const tables = (b: Uint8Array) => {
  const v = view(b)
  const out: Record<string, { at: number; length: number; sum: number }> = {}
  for (let i = 0; i < v.getUint16(4); i++) {
    const at = 12 + i * 16
    out[String.fromCharCode(...b.slice(at, at + 4))] = { sum: v.getUint32(at + 4), at: v.getUint32(at + 8), length: v.getUint32(at + 12) }
  }
  return out
}
const sum = (b: Uint8Array, from: number, to: number) => {
  let s = 0
  for (let i = from; i < to; i += 4) s = (s + ((b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | (b[i + 3] ?? 0))) >>> 0
  return s
}
/** character → glyph, from the font's own cmap */
const glyphOf = (b: Uint8Array, code: number) => {
  const v = view(b)
  const at = tables(b).cmap.at + 20
  const n = v.getUint16(at + 6) / 2
  for (let i = 0; i < n; i++) {
    const end = v.getUint16(at + 14 + i * 2)
    const start = v.getUint16(at + 16 + n * 2 + i * 2)
    if (code >= start && code <= end) return (code + v.getUint16(at + 16 + n * 4 + i * 2)) & 0xffff
  }
  return 0
}

describe('a handwriting as a .ttf', () => {
  const f = handwritingFont(testHandwriting(), new Date('2027-01-01T00:00:00Z'))

  it('is a TrueType file with every table, and its sums add up', () => {
    expect([...f.bytes.slice(0, 4)]).toEqual([0, 1, 0, 0])
    const t = tables(f.bytes)
    expect(Object.keys(t).sort()).toEqual(['GDEF', 'GPOS', 'GSUB', 'OS/2', 'cmap', 'glyf', 'head', 'hhea', 'hmtx', 'loca', 'maxp', 'name', 'post'])
    expect(sum(f.bytes, 0, f.bytes.length)).toBe(0xb1b0afba)
    expect(view(f.bytes).getUint16(t.head.at + 18)).toBe(UPM)
    expect(t.hmtx.length).toBe(view(f.bytes).getUint16(t.maxp.at + 4) * 4)
  })

  it('has the letters that are written, Thai too, and none that are not', () => {
    for (const c of ['a', 'Z', '7', 'ก', 'ี', '่', 'ำ', ' ']) expect(glyphOf(f.bytes, c.codePointAt(0)!), c).toBeGreaterThan(0)
    const less = handwritingFont(testHandwriting({ skip: ['q', 'ฮ'] }))
    expect(glyphOf(less.bytes, 0x71)).toBe(0)
    expect(glyphOf(less.bytes, 'ฮ'.codePointAt(0)!)).toBe(0)
    expect(less.glyphs).toBeLessThan(f.glyphs)
  })

  it('a vowel takes no room, a dot is not lost', () => {
    const v = view(f.bytes)
    expect(v.getUint16(tables(f.bytes).hmtx.at + glyphOf(f.bytes, 0x0e35) * 4)).toBe(0)
    const h = testHandwriting()
    h.glyphs = { i: [{ advance: 0.2, strokes: [[0.1, -0.5, 0.5, 0.1, 0, 0.5], [0.1, -0.68, 0.5]] }] }
    const d = handwritingFont(h)
    const t = tables(d.bytes)
    const g = glyphOf(d.bytes, 0x69)
    expect(view(d.bytes).getInt16(t.glyf.at + view(d.bytes).getUint32(t.loca.at + g * 4))).toBe(2)
  })

  it('keeps a Thai name for people and gives apps a plain one; hardly anything written still makes a font', () => {
    const h = testHandwriting()
    h.name = 'ลายมือ/ของฉัน'
    h.glyphs = { a: h.glyphs.a }
    const n = handwritingFont(h)
    expect(n.family).toBe('ลายมือ/ของฉัน')
    expect(n.file).toBe('ลายมือ ของฉัน.ttf')
    expect(n.glyphs).toBe(2)
  })
})
