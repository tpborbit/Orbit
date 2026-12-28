import { describe, expect, it } from 'vitest'
import type { CanvasObject } from '../db/types'
import { covers, needsPicture, tapeLabel, withPictures, withTapes } from './tapes'

const obj = (id: string, z: number, data: Record<string, unknown>, type = 'shape') => ({ id, ownerId: 'd:p', type, x: 0, y: 0, width: 10, height: 10, rotation: 0, z, locked: false, data }) as unknown as CanvasObject
const page = () => [obj('open', 3, { kind: 'washi', revealed: true, opacity: 0.6 }), obj('text', 1, { text: 'answer' }, 'text'), obj('locked', 2, { kind: 'tape', revealed: false }), obj('box', 4, { kind: 'rect' })]
const data = (o?: CanvasObject) => o?.data as unknown as Record<string, unknown>

describe('tapes in an exported file', () => {
  it('leaves the page alone unless asked', () => {
    const objs = page()
    expect(withTapes(objs, 'as')).toBe(objs)
    expect(needsPicture(objs, 'as') || needsPicture(objs, 'removed')).toBe(false)
  })
  it('covers every tape, see-through ones too, and never changes the notebook’s own items', () => {
    const objs = page()
    const before = JSON.stringify(objs)
    const out = withTapes(objs, 'covered')
    expect(out.map((o) => o.id)).toEqual(['text', 'locked', 'open', 'box'])
    expect(data(out.find((o) => o.id === 'open'))).toMatchObject({ revealed: false, opacity: 1, solid: true })
    expect(out.filter(covers)).toHaveLength(2)
    expect(JSON.stringify(objs)).toBe(before)
    expect(needsPicture(objs, 'covered')).toBe(true)
  })
  it('takes tapes out for an answer sheet and nothing else', () => {
    const objs = page()
    expect(withTapes(objs, 'removed').map((o) => o.id)).toEqual(['text', 'box'])
    expect(objs).toHaveLength(4)
  })
  it('keeps a tape on a higher layer above what it covers', () => {
    const objs = [obj('text', 9, { text: 'answer' }, 'text'), obj('tape', 1, { kind: 'washi', layer: 'L2' })]
    const out = withTapes(objs, 'covered', [{ id: 'L2', name: 'Two' }])
    expect(out.sort((a, b) => a.z - b.z).map((o) => o.id)).toEqual(['text', 'tape'])
  })
  it('pages without a tape stay as they are', () => {
    const objs = [obj('box', 4, { kind: 'rect' })]
    expect(needsPicture(objs, 'covered')).toBe(false)
    expect(withTapes(objs, 'covered')).toBe(objs)
  })
  it('names the file', () => expect([tapeLabel('as'), tapeLabel('covered'), tapeLabel('removed')]).toEqual(['', ' (practice)', ' (answers)']))
})

describe('washi pictures drawn for one export', () => {
  it('replaces only those washi tapes’ pictures and leaves the notebook’s items as they were', () => {
    const objs = [obj('w', 1, { kind: 'washi', preview: 'old' }), obj('other', 2, { kind: 'washi', preview: 'kept' }), obj('t', 3, { kind: 'tape' })]
    const before = JSON.stringify(objs)
    const out = withPictures(objs, { w: 'sharp', t: 'no' })
    expect(out.map((o) => data(o).preview)).toEqual(['sharp', 'kept', undefined])
    expect(out[1]).toBe(objs[1])
    expect(JSON.stringify(objs)).toBe(before)
    expect(withPictures(objs)).toBe(objs)
  })
})
