import { describe, expect, it } from 'vitest'
import { recognizeShape } from './recognize'

const flat = (pts: Array<[number, number]>) => pts.flatMap(([x, y]) => [x, y, 0.5])
const jitter = (v: number, i: number) => v + Math.sin(i * 1.7) * 1.5

function path(corners: Array<[number, number]>, closed = true, per = 20) {
  const out: Array<[number, number]> = []
  const cs = closed ? [...corners, corners[0]] : corners
  for (let k = 0; k < cs.length - 1; k++) {
    for (let i = 0; i < per; i++) {
      const t = i / per
      const x = cs[k][0] + (cs[k + 1][0] - cs[k][0]) * t
      const y = cs[k][1] + (cs[k + 1][1] - cs[k][1]) * t
      out.push([jitter(x, out.length), jitter(y, out.length + 3)])
    }
  }
  out.push(cs[cs.length - 1])
  return out
}

describe('recognizeShape', () => {
  it('line', () => expect(recognizeShape(flat(path([[0, 0], [200, 40]], false)))?.kind).toBe('line'))
  it('rectangle', () => expect(recognizeShape(flat(path([[0, 0], [200, 0], [200, 120], [0, 120]])))?.kind).toBe('rect'))
  it('triangle', () => {
    const r = recognizeShape(flat(path([[100, 0], [200, 170], [0, 170]])))
    expect(r?.kind).toBe('polygon')
    expect(r && r.kind === 'polygon' ? r.points.length / 2 : 0).toBe(3)
  })
  it('circle', () => {
    const pts: Array<[number, number]> = []
    for (let i = 0; i <= 60; i++) pts.push([100 + 80 * Math.cos((i / 60) * Math.PI * 2) + Math.sin(i) * 1.5, 100 + 80 * Math.sin((i / 60) * Math.PI * 2)])
    expect(recognizeShape(flat(pts))?.kind).toBe('ellipse')
  })
  it('scribble is not a shape', () => {
    const pts: Array<[number, number]> = []
    for (let i = 0; i < 60; i++) pts.push([i * 4, (i % 2) * 40])
    expect(recognizeShape(flat(pts))).toBeNull()
  })
})
