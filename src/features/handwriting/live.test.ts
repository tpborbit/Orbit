// Typing in My handwriting: where letters and the caret are, letters that stay as they are, and the same ink at the end.
import 'fake-indexeddb/auto'
import { describe, expect, it } from 'vitest'
import { db } from '../../db/db'
import type { DocPage, OrbitDocument } from '../../db/types'
import { contextIds, handwrite } from './engine'
import { LiveHand, type LiveAnswer, type LiveRequest } from './live'
import { placeHandwriting } from './place'
import { testHandwriting } from './testHand'
import type { HandwriteOptions } from './types'

const hand = testHandwriting({ versions: 3 })
const opts = (o: Partial<HandwriteOptions> = {}): HandwriteOptions => ({ size: 20, color: '#111', width: Infinity, lineHeight: 30, messiness: 0.5, seed: 9, places: true, ...o })
const page = (template: 'lined' | 'blank'): DocPage => ({ id: 'p1', source: { kind: 'template', template }, width: 612, height: 792, rotation: 0 })
const box = { pad: 4, firstBaseline: 24, lineHeight: 26, lines: [], wrap: true }
const req = (text: string, more: Partial<LiveRequest> = {}): LiveRequest => ({ session: 's', seq: 1, pageId: 'p1', x: 100, y: 200, width: 220, text, size: 20, color: '#000', messiness: 0.5, seed: 2, box, ...more })
const thai = 'ยาต้านฮิสตามีนรุ่นที่สองง่วงน้อยกว่ารุ่นแรก น้ำ ปู่ ฟ้า'

describe('places', () => {
  const at = (text: string, o: Partial<HandwriteOptions> = {}) => handwrite(text, hand, opts(o)).places!
  it('the caret goes before each letter and after the last, also after a space', () => {
    const p = at('ab ')
    expect(p.carets).toHaveLength(4)
    expect(p.carets[0]).toEqual([0, 0])
    expect(p.carets[1][1]).toBeCloseTo(p.letters[1].x)
    expect(p.carets[3][1]).toBeGreaterThan(p.carets[2][1] + 3)
    expect(p.lineEnds[0]).toBe(p.carets[3][1])
  })
  it('Thai vowels and tone marks belong to their letter', () => {
    const p = at('กี่น้ำ')
    // ก ี ่ น ้ ำ: the caret inside a letter stands after it
    expect(p.carets[1]).toEqual(p.carets[3])
    expect(p.carets[2]).toEqual(p.carets[3])
    expect(p.carets[4]).toEqual(p.carets[5])
    expect(p.letters.map((l) => [l.at, l.end])).toEqual([[0, 3], [3, 5], [5, 6]])
  })
  it('new lines, empty lines and wrapped lines', () => {
    const p = at('a\n\nb')
    expect(p.carets.map((c) => c[0])).toEqual([0, 0, 1, 2, 2])
    expect(p.carets[2][1]).toBe(0)
    const w = at('hello world again', { width: 120 })
    const second = 'hello world '.length
    expect(w.carets[second]).toEqual([w.letters.find((l) => l.at === second)!.line, 0])
    expect(at('').carets).toEqual([[0, 0]])
  })
  it('counts in UTF-16, and letters not written yet have a place too', () => {
    const r = handwrite('a😀b', hand, opts())
    expect(r.places!.carets).toHaveLength(5)
    expect(r.texts![0]).toMatchObject({ at: 1, end: 3 })
    expect(r.places!.letters[1]).toMatchObject({ at: 3, end: 4 })
  })
  it('Thai on a later line wraps between words too', () => {
    const first = handwrite(thai, hand, opts({ width: 200 })).places!
    const later = handwrite('ab\n' + thai, hand, opts({ width: 200 })).places!
    expect(later.carets.slice(3).map((c) => c[0] - 1)).toEqual(first.carets.map((c) => c[0]))
  })
})

describe('letters keep their shape', () => {
  for (const text of ['The left side of the heart takes fresh blood, fresh blood', thai]) {
    it(`while “${text.slice(0, 8)}…” is typed letter by letter`, () => {
      const looks = (t: string) => handwrite(t, hand, opts()).places!.letters
      const whole = looks(text)
      for (let n = 1; n < text.length; n++) {
        // the last letter may still get its vowel or tone mark (and ำ gives the one before it a mark)
        const some = looks(text.slice(0, n)).slice(0, -2)
        some.forEach((l, i) => {
          expect(l.look).toBe(whole[i].look)
          expect(l.x).toBeCloseTo(whole[i].x, 6)
          expect(l.y).toBeCloseTo(whole[i].y, 6)
        })
      }
    })
  }
  it('a word added in the middle leaves the words after the next few letters alone', () => {
    const ids = (t: string) => contextIds([...t])
    expect(ids('one new two three four').slice(-9)).toEqual(ids('one two three four').slice(-9))
  })
})

describe('live ink', () => {
  /** what the iPad draws: each stroke's points on the page */
  const drawn = (a: LiveAnswer, shapes: Map<number, number[][]>, r: LiveRequest) => {
    for (const [id, s] of Object.entries(a.shapes!)) shapes.set(+id, s.strokes)
    return a.letters!.flatMap(([, , , x, y, id]) => shapes.get(id)!.map((s) => s.map((v, i) => (i % 3 === 0 ? v + x + r.x : i % 3 === 1 ? v + y + r.y : v))))
  }
  const variants: Array<[string, 'lined' | 'blank', Partial<LiveRequest>]> = [
    ['blank page', 'blank', {}],
    ['ruled lines', 'lined', {}],
    ['centred, with spacing', 'blank', { box: { ...box, align: 'center' }, spacing: 0.1 }],
  ]
  for (const [name, template, more] of variants) {
    it(`is the ink put on the page: ${name}`, async () => {
      const d = { id: `live-${name}`, title: 'Notes', kind: 'notebook', pages: [page(template)], favorite: false, createdAt: '', updatedAt: '' } as unknown as OrbitDocument
      await db.documents.put(d)
      const text = `Mast cells release histamine ${thai}\nend`
      const live = new LiveHand(d.id)
      const shapes = new Map<number, number[][]>()
      let last: number[][] = []
      for (let n = 1; n <= text.length; n++) last = drawn(live.layOut(req(text.slice(0, n), more), hand, d.pages[0]), shapes, req(''))
      const items = (await placeHandwriting(d, req(text, more), hand)).byPage.get('p1')!
      expect(items).toHaveLength(last.length)
      items.forEach((o, k) => {
        const points = (o.data as unknown as { points: number[] }).points
        expect(points).toHaveLength(last[k].length)
        for (let i = 0; i < points.length; i += 3) {
          expect(Math.abs(points[i] + o.x - last[k][i])).toBeLessThan(0.03)
          expect(Math.abs(points[i + 1] + o.y - last[k][i + 1])).toBeLessThan(0.03)
        }
      })
    })
  }
  it('sends each letter once, and starts over for another text box', () => {
    const live = new LiveHand('x')
    const p = page('blank')
    expect(Object.keys(live.layOut(req('hello'), hand, p).shapes!)).toHaveLength(5)
    expect(Object.keys(live.layOut(req('hello w'), hand, p).shapes!)).toHaveLength(1)
    expect(Object.keys(live.layOut(req('hello w', { size: 30 }), hand, p).shapes!)).toHaveLength(6)
  })
  it('says no without a handwriting, or for a page that is gone', async () => {
    await db.handwritings.clear()
    expect((await new LiveHand('live-blank page').answer(req('a'))).ok).toBe(false)
    await db.handwritings.put(hand)
    expect((await new LiveHand('live-blank page').answer(req('a'))).ok).toBe(true)
    expect((await new LiveHand('gone').answer(req('a'))).ok).toBe(false)
  })
})
