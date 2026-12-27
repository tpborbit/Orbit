import { describe, expect, it } from 'vitest'
import { bezierThrough, isCurve, isSampledSwoosh, isSampledWave } from './underline'

// a wavy underline exactly as the iPad stored it before (ten samples a wave)
const oldWave = (len: number, amp = 3.6, wl = 15) => {
  const n = Math.max(8, Math.floor((len / wl) * 10))
  return Array.from({ length: n + 1 }, (_, i) => (len * i) / n).flatMap((x) => [x, amp - amp * Math.sin((x / wl) * 2 * Math.PI)])
}

describe('underline curves', () => {
  it('knows an old wave, also stretched, and leaves other lines alone', () => {
    expect(isSampledWave(oldWave(280))).toBe(true)
    expect(isSampledWave(oldWave(14))).toBe(true)
    expect(isSampledWave(oldWave(280).map((v, i) => (i % 2 ? v * 2.5 : v * 0.7)))).toBe(true)
    expect(isCurve([0, 0, 100, 0])).toBe(false)
    expect(isCurve([0, 0, 0, 8, 100, 8, 100, 0])).toBe(false)
    expect(isCurve(Array.from({ length: 12 }, (_, i) => [i * 10, i % 2 ? 5 : 0]).flat())).toBe(false)
  })

  it('knows an old swoosh', () => {
    const p = Array.from({ length: 29 }, (_, i) => i / 28).flatMap((t) => [200 * t, 10 + 6 * 4.8 * (1 - t) * t * (2 * t - 1)])
    expect(isSampledSwoosh(p)).toBe(true)
  })

  it('goes through every point and stays close to the wave between them', () => {
    const p = oldWave(150)
    const c = bezierThrough(p)
    expect(c.length).toBe((p.length / 2 - 1) * 6)
    let worst = 0
    for (let s = 0, x = p[0], y = p[1]; s < c.length; s += 6) {
      const [ax, ay, bx, by, ex, ey] = c.slice(s, s + 6)
      const mx = (x + 3 * ax + 3 * bx + ex) / 8
      const my = (y + 3 * ay + 3 * by + ey) / 8
      worst = Math.max(worst, Math.abs(my - (3.6 - 3.6 * Math.sin((mx / 15) * 2 * Math.PI))))
      x = ex
      y = ey
    }
    expect(worst).toBeLessThan(0.15)
  })
})
