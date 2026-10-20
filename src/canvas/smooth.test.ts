import { describe, expect, it } from 'vitest'
import { smoothInk } from './geometry'

describe('smoothInk', () => {
  it('turns a sparse circle into a round curve (interior; end segments have no curvature info)', () => {
    const pts: number[] = []
    for (let i = 0; i <= 12; i++) pts.push(100 * Math.cos((i / 12) * Math.PI * 2), 100 * Math.sin((i / 12) * Math.PI * 2), 0.5)
    const s = smoothInk(pts, 2)
    let maxDev = 0
    const seg = (s.length / 3 - 1) / 12
    for (let i = Math.ceil(seg) * 3; i < s.length - Math.ceil(seg) * 3; i += 3) maxDev = Math.max(maxDev, Math.abs(Math.hypot(s[i], s[i + 1]) - 100))
    // straight chords between 12 samples would deviate ~3.4 units from the circle
    expect(maxDev).toBeLessThan(0.5)
    for (let i = 3; i < s.length; i += 3) expect(Math.hypot(s[i] - s[i - 3], s[i + 1] - s[i - 2])).toBeLessThan(2.2)
  })
  it('keeps endpoints and handles tiny input', () => {
    expect(smoothInk([1, 2, 0.5], 1)).toEqual([1, 2, 0.5])
    const s = smoothInk([0, 0, 0.5, 10, 0, 0.5, 20, 0, 0.5], 1)
    expect(s.slice(0, 2)).toEqual([0, 0])
    expect(s.slice(-3, -1)).toEqual([20, 0])
  })
})
