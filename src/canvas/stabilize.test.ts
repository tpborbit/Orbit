import { describe, expect, it } from 'vitest'
import { catchUp, stabilize, stabilizeRadiusPx } from './geometry'

const run = (strength: number) => {
  // a horizontal line with hand tremor (±2 units)
  const r = stabilizeRadiusPx(strength)
  let p = { x: 0, y: 0 }
  const out: number[] = []
  for (let i = 1; i <= 200; i++) {
    p = stabilize(p, { x: i, y: i % 2 ? 2 : -2 }, r)
    out.push(p.y)
  }
  const mid = out.slice(50)
  const avg = mid.reduce((a, b) => a + b, 0) / mid.length
  return Math.max(...mid.map((y) => Math.abs(y - avg)))
}

describe('stabilize', () => {
  it('0 = raw input', () => expect(stabilize({ x: 0, y: 0 }, { x: 5, y: 7 }, 0)).toEqual({ x: 5, y: 7 }))
  it('tremor shorter than the string is ignored', () => expect(stabilize({ x: 0, y: 0 }, { x: 2, y: 1 }, 5)).toEqual({ x: 0, y: 0 }))
  it('follows at string length when pulled', () => {
    const p = stabilize({ x: 0, y: 0 }, { x: 10, y: 0 }, 4)
    expect(p.x).toBeCloseTo(6, 6)
  })
  it('higher strength removes more tremor', () => {
    expect(run(0)).toBeCloseTo(2, 5)
    expect(run(25)).toBeLessThan(2)
    expect(run(80)).toBeLessThan(run(25))
    expect(run(80)).toBeLessThan(0.6)
  })
  it('catch-up ends exactly at the pen', () => {
    const pts = catchUp({ x: 0, y: 0 }, { x: 10, y: 4 }, 1)
    expect(pts[pts.length - 1]).toEqual({ x: 10, y: 4 })
  })
})
