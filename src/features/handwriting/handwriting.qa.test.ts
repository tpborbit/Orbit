// My handwriting, QA: Thai mark placement, mixed text, wrapping, determinism, and that a handwriting survives
// backup and is synced. Engine checks run once the engine is built (the stub throws "not built yet").
import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it } from 'vitest'
import { db } from '../../db/db'
import { exportBackup, importBackup } from '../../lib/backup'
import { SYNCED_TABLES } from '../../sync/engine'
import { handwrite } from './engine'
import type { Glyph, Handwriting, HandwriteOptions } from './types'

const now = '2026-12-21T00:00:00.000Z'

/* Each glyph is one stroke: a box outline, so its extent is known. The pressure value tags which key it came from
 * (the engine keeps [x, y, pressure] triples; it scales x and y only). */
const keys: string[] = []
function box(key: string, x0: number, y0: number, x1: number, y1: number, advance: number): Glyph {
  if (!keys.includes(key)) keys.push(key)
  const p = (keys.indexOf(key) + 1) / 1000
  return { strokes: [[x0, y0, p, x1, y0, p, x1, y1, p, x0, y1, p, x0, y0, p]], advance }
}
const tagOf = (key: string) => (keys.indexOf(key) + 1) / 1000

// consonants sit on the baseline (x-height ≈ 0.48); tall ones (ป ฝ ฟ ฬ) rise on the right to ≈ 0.72
const cons = (k: string, tall = false) => box(k, 0.04, tall ? -0.72 : -0.48, 0.5, 0, 0.56)
// marks are drawn left of x = 0 (the consonant's right edge)
const glyphs: Record<string, Glyph[]> = {
  'ก': [cons('ก')], 'น': [cons('น')], 'ต': [cons('ต')], 'ส': [cons('ส')], 'ช': [cons('ช')], 'ภ': [cons('ภ')], 'ง': [cons('ง')], 'ญ': [cons('ญ')], 'ฐ': [cons('ฐ')], 'ฎ': [cons('ฎ')],
  'ป': [cons('ป', true)], 'ฟ': [cons('ฟ', true)],
  'ญ.nofoot': [box('ญ.nofoot', 0.04, -0.48, 0.5, -0.02, 0.56)],
  'ฐ.nofoot': [box('ฐ.nofoot', 0.04, -0.48, 0.5, -0.02, 0.56)],
  'า': [box('า', 0.04, -0.48, 0.36, 0, 0.42)],
  'เ': [box('เ', 0.04, -0.48, 0.22, 0, 0.28)],
  'ิ': [box('ิ', -0.4, -0.64, -0.06, -0.54, 0)], 'ี': [box('ี', -0.4, -0.66, -0.06, -0.54, 0)], 'ั': [box('ั', -0.4, -0.62, -0.08, -0.54, 0)],
  '่': [box('่', -0.18, -0.84, -0.12, -0.72, 0)], '้': [box('้', -0.24, -0.86, -0.08, -0.72, 0)],
  'ุ': [box('ุ', -0.3, 0.06, -0.16, 0.24, 0)], 'ู': [box('ู', -0.32, 0.06, -0.14, 0.26, 0)],
  'ํ': [box('ํ', -0.16, -0.64, -0.08, -0.56, 0)],
  'H': [box('H', 0.04, -0.72, 0.5, 0, 0.56)], 'i': [box('i', 0.04, -0.6, 0.12, 0, 0.18)], ' ': [{ 'strokes': [], advance: 0.3 }],
  'a': [box('a', 0.04, -0.48, 0.44, 0, 0.5), box('a', 0.05, -0.47, 0.43, 0, 0.5)],
}
const hw: Handwriting = { id: 'hw1', name: 'Neat', glyphs, createdAt: now, updatedAt: now } as Handwriting
const opts: HandwriteOptions = { size: 100, color: '#123456', width: Infinity, lineHeight: 140, messiness: 0, seed: 1 }

let built = true
try {
  handwrite('ก', hw, opts)
} catch (e) {
  if (String(e).includes('not built')) built = false
}

type Box = { x0: number; y0: number; x1: number; y1: number }
/** boxes of the drawn strokes, by the key their pressure tags (in order of appearance) */
function drawn(text: string, o: Partial<HandwriteOptions> = {}) {
  const out = handwrite(text, hw, { ...opts, ...o })
  const byKey: Record<string, Box[]> = {}
  for (const s of out.strokes) {
    const xs: number[] = [], ys: number[] = []
    let tag = 0
    for (let i = 0; i + 2 < s.points.length; i += 3) (xs.push(s.points[i]), ys.push(s.points[i + 1]), (tag = s.points[i + 2]))
    const key = keys.find((k) => Math.abs(tagOf(k) - tag) < 1e-4) ?? '?'
    ;(byKey[key] ??= []).push({ x0: Math.min(...xs), y0: Math.min(...ys), x1: Math.max(...xs), y1: Math.max(...ys) })
  }
  return { out, byKey }
}
const overlapsX = (a: Box, b: Box) => a.x0 < b.x1 && b.x0 < a.x1
const above = (a: Box, b: Box) => a.y1 <= b.y0 + 0.5 // a sits above b (page y grows downwards)

describe.skipIf(!built)('My handwriting engine: Thai', () => {
  it('กี่: vowel above the consonant, tone mark above the vowel, both over it', () => {
    const { byKey } = drawn('กี่')
    const [k] = byKey['ก'], [v] = byKey['ี'], [t] = byKey['่']
    expect(above(v, k) && above(t, v)).toBe(true)
    expect(overlapsX(v, k) && overlapsX(t, k)).toBe(true)
  })
  it('ก่ (no vowel): the tone mark sits lower than in กี่', () => {
    const lone = drawn('ก่').byKey['่'][0]
    const stacked = drawn('กี่').byKey['่'][0]
    expect(lone.y1).toBeGreaterThan(stacked.y1)
    expect(above(lone, drawn('ก่').byKey['ก'][0])).toBe(true)
  })
  it('ปู่: ู below the baseline, tone mark above; on ป marks move left of the tall stroke', () => {
    const { byKey } = drawn('ปู่')
    const [p] = byKey['ป'], [u] = byKey['ู'], [t] = byKey['่']
    expect(u.y0).toBeGreaterThan(p.y1 - 1)
    expect(above(t, p) || t.x1 <= p.x1).toBe(true)
    // left shift compared with the same mark on a short consonant
    const gk = drawn('ก่').byKey
    const offP = drawn('ป่').byKey['่'][0].x1 - drawn('ป่').byKey['ป'][0].x1
    const offK = gk['่'][0].x1 - gk['ก'][0].x1
    expect(offP).toBeLessThan(offK - 1)
  })
  it('ฟ้า: tone shifted on ฟ, then า after it', () => {
    const { byKey } = drawn('ฟ้า')
    expect(byKey['า'][0].x0).toBeGreaterThanOrEqual(byKey['ฟ'][0].x1 - 1)
    expect(byKey['้'][0].x1).toBeLessThanOrEqual(byKey['ฟ'][0].x1 + 1)
  })
  it('ญาติ: ิ sits on ต, not on ญ', () => {
    const { byKey } = drawn('ญาติ')
    expect(overlapsX(byKey['ิ'][0], byKey['ต'][0])).toBe(true)
    expect(overlapsX(byKey['ิ'][0], byKey['ญ'][0])).toBe(false)
  })
  it('ฐาน: letters left to right, nothing missing', () => {
    const { out, byKey } = drawn('ฐาน')
    expect(out.missing).toEqual([])
    expect(byKey['ฐ'][0].x1 <= byKey['า'][0].x0 + 1 && byKey['า'][0].x1 <= byKey['น'][0].x0 + 1).toBe(true)
  })
  it('ฐุ / ญุ use the glyph without the foot', () => {
    expect(drawn('ฐุ').byKey['ฐ.nofoot']).toHaveLength(1)
    expect(drawn('ญุ').byKey['ญ.nofoot']).toHaveLength(1)
  })
  it('น้ำ: ำ is ํ + า, the tone mark above ํ, nothing missing', () => {
    const { out, byKey } = drawn('น้ำ')
    expect(out.missing).toEqual([])
    expect(byKey['ํ']).toHaveLength(1)
    expect(byKey['า']).toHaveLength(1)
    expect(above(byKey['้'][0], byKey['ํ'][0])).toBe(true)
  })
  it('เภสัช: เ first, ั on ส', () => {
    const { byKey } = drawn('เภสัช')
    expect(byKey['เ'][0].x1).toBeLessThanOrEqual(byKey['ภ'][0].x0 + 1)
    expect(overlapsX(byKey['ั'][0], byKey['ส'][0])).toBe(true)
  })
  it('สั่ง and ปั้น: tone mark above ั', () => {
    for (const w of ['สั่ง', 'ปั้น']) {
      const { byKey } = drawn(w)
      const t = byKey['่'] ?? byKey['้']
      expect(above(t[0], byKey['ั'][0])).toBe(true)
    }
  })
  it('ฎีกา: ี on ฎ', () => {
    const { byKey } = drawn('ฎีกา')
    expect(overlapsX(byKey['ี'][0], byKey['ฎ'][0])).toBe(true)
  })
})

describe.skipIf(!built)('My handwriting engine: layout', () => {
  it('mixed Thai and English on one line; unknown characters reported, never dropped', () => {
    const { out, byKey } = drawn('Hi กา Z')
    expect(byKey['H'][0].x1).toBeLessThanOrEqual(byKey['ก'][0].x0 + 1)
    expect(out.missing).toContain('Z')
    expect(out.width).toBeGreaterThan(byKey['า'][0].x1)
  })
  it('long text wraps by words within the width; newlines kept', () => {
    const one = handwrite('aa', hw, opts)
    const long = handwrite(Array(40).fill('aa').join(' '), hw, { ...opts, width: 600 })
    expect(long.height).toBeGreaterThan(one.height * 3)
    for (const s of long.strokes) for (let i = 0; i < s.points.length; i += 3) expect(s.points[i]).toBeLessThanOrEqual(600 + 1)
    expect(handwrite('a\na', hw, opts).height).toBeGreaterThanOrEqual(opts.lineHeight)
  })
  it('same seed → same strokes; another seed picks other versions when messy', () => {
    const a = JSON.stringify(handwrite('aaaa', hw, { ...opts, messiness: 0.8, seed: 5 }).strokes)
    expect(JSON.stringify(handwrite('aaaa', hw, { ...opts, messiness: 0.8, seed: 5 }).strokes)).toBe(a)
    expect(JSON.stringify(handwrite('aaaa', hw, { ...opts, messiness: 0.8, seed: 6 }).strokes)).not.toBe(a)
  })
  it('strokes use the given colour and scale with size', () => {
    const s = handwrite('a', hw, opts)
    expect(s.strokes.every((x) => x.color === '#123456')).toBe(true)
    expect(handwrite('a', hw, { ...opts, size: 200 }).width).toBeGreaterThan(s.width * 1.8)
  })
})

describe('My handwriting is kept', () => {
  beforeEach(async () => {
    await db.delete()
    await db.open()
  })
  it('is synced with the account', () => {
    expect(SYNCED_TABLES).toContain('handwritings')
  })
  it('comes back whole from a backup', async () => {
    await db.handwritings.add(hw)
    const backup = await exportBackup()
    await db.handwritings.clear()
    await importBackup(new File([backup], 'orbit-backup.zip'))
    const back = await db.handwritings.get('hw1')
    expect(back?.name).toBe('Neat')
    expect(back?.glyphs['ก'][0].strokes).toEqual(glyphs['ก'][0].strokes)
    expect(back?.glyphs['a']).toHaveLength(2)
    expect(Object.keys(back?.glyphs ?? {}).sort()).toEqual(Object.keys(glyphs).sort())
  })
  it('deleting goes to the Recycle Bin and restores whole', async () => {
    await db.handwritings.add(hw)
    const { deleteHandwriting } = await import('./store')
    await deleteHandwriting('hw1')
    expect(await db.handwritings.get('hw1')).toBeUndefined()
    const [t] = await db.trash.toArray()
    expect(t.kind).toBe('handwriting')
    const { restoreTrash } = await import('../../db/trash')
    await restoreTrash(t)
    expect((await db.handwritings.get('hw1'))?.glyphs['ก'][0].strokes).toEqual(glyphs['ก'][0].strokes)
    expect(await db.trash.count()).toBe(0)
  })
})
