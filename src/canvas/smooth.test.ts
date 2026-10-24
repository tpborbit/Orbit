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

describe('steadyLiftOff (Pencil leaving the glass)', () => {
  it('keeps the last samples from pinching thin', async () => {
    const { steadyLiftOff } = await import('./ink')
    const ps = [0.6, 0.62, 0.6, 0.61, 0.6, 0.6, 0.58, 0.5, 0.3, 0.1, 0.04, 0.02]
    const pts = ps.flatMap((p, i) => [i * 5, 0, p])
    const out = steadyLiftOff(pts)
    const outP = out.filter((_, i) => i % 3 === 2)
    expect(Math.min(...outP.slice(-6))).toBeGreaterThanOrEqual(0.62 * 0.7 - 1e-9)
    expect(outP.slice(0, 6)).toEqual(ps.slice(0, 6)) // the body of the stroke is untouched
    expect(out.filter((_, i) => i % 3 !== 2)).toEqual(pts.filter((_, i) => i % 3 !== 2)) // positions untouched
  })
  it('leaves short strokes alone', async () => {
    const { steadyLiftOff } = await import('./ink')
    expect(steadyLiftOff([0, 0, 0.5, 1, 1, 0.1])).toEqual([0, 0, 0.5, 1, 1, 0.1])
  })
})

describe('smoothInk calms hand tremor', () => {
  // a letter-sized loop (radius 20) sampled densely like an Apple Pencil (≈1 px apart), with ±0.7 px tremor
  const rnd = (() => {
    let x = 7
    return () => ((x = (x * 16807) % 2147483647) / 2147483647) * 2 - 1
  })()
  const pts: number[] = []
  for (let i = 0; i <= 120; i++) {
    const t = (i / 120) * Math.PI * 2
    pts.push(20 * Math.cos(t) + rnd() * 0.7, 20 * Math.sin(t) + rnd() * 0.7, 0.5 + rnd() * 0.15)
  }
  const radial = (p: number[]) => {
    const r: number[] = []
    for (let i = 0; i < p.length; i += 3) r.push(Math.hypot(p[i], p[i + 1]))
    return r
  }
  const wobble = (r: number[]) => {
    let s = 0
    for (let i = 1; i < r.length - 1; i++) s += Math.abs(r[i - 1] - 2 * r[i] + r[i + 1])
    return s / (r.length - 2)
  }
  it('removes most of the wobble without changing the size of the letter', () => {
    const out = smoothInk(pts, 0.5, 0.6)
    const before = wobble(radial(pts))
    const after = wobble(radial(out))
    expect(after).toBeLessThan(before * 0.25)
    const r = radial(out)
    const mean = r.reduce((a, b) => a + b, 0) / r.length
    expect(Math.abs(mean - 20)).toBeLessThan(0.6)
  })
  it('evens out pressure noise (no lumpy width)', () => {
    const out = smoothInk(pts, 0.5, 0.6)
    const pin = pts.filter((_, i) => i % 3 === 2)
    const pout = out.filter((_, i) => i % 3 === 2)
    const jump = (a: number[]) => a.slice(1).reduce((s, v, i) => s + Math.abs(v - a[i]), 0) / (a.length - 1)
    expect(jump(pout) * 4).toBeLessThan(jump(pin))
  })
  it('keeps where the stroke starts and ends', () => {
    const out = smoothInk(pts, 0.5, 0.6)
    expect(out.slice(0, 2)).toEqual(pts.slice(0, 2))
    expect(out.slice(-3, -1)).toEqual(pts.slice(-3, -1))
  })
})

describe('small loops stay open (Thai letter heads)', () => {
  it('a 3 px loop keeps most of its size', () => {
    const pts: number[] = []
    for (let i = 0; i <= 60; i++) {
      const a = (i / 60) * Math.PI * 2
      pts.push(3 * Math.cos(a), 3 * Math.sin(a), 0.5)
    }
    for (let i = 1; i <= 30; i++) pts.push(3, i * 0.7, 0.5) // the body continues downwards
    const out = smoothInk(pts, 0.3, 0.6)
    // radius of the loop part after smoothing
    let maxR = 0
    for (let i = 0; i < out.length; i += 3) if (out[i + 1] < 0) maxR = Math.max(maxR, Math.hypot(out[i], out[i + 1]))
    expect(maxR).toBeGreaterThan(2.6)
  })
})
