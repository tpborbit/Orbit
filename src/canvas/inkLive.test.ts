import { expect, it } from 'vitest'
import { strokeOutline } from './ink'
import { smoothInk } from './geometry'
// rasterise with the nonzero rule (like the canvas) and compare with the ideal ring the pen traced
function nonzeroInside(poly: number[][], x: number, y: number) {
  let w = 0
  for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    const [xi, yi] = poly[i], [xj, yj] = poly[j]
    if (yj <= y) { if (yi > y && (xi - xj) * (y - yj) - (x - xj) * (yi - yj) > 0) w++ }
    else if (yi <= y && (xi - xj) * (y - yj) - (x - xj) * (yi - yj) < 0) w--
  }
  return w !== 0
}
it('a small head circle is fully drawn while the Pencil is still down (live ink)', () => {
  for (const size of [1.5, 2.5]) for (const R of [2.5, 3.5]) for (const live of [true, false]) {
    const raw: number[] = []
    const n = live ? 40 : 50
    for (let i = 0; i <= n; i++) { const a = Math.PI / 2 + (i / 50) * Math.PI * 2; raw.push(R * Math.cos(a), R * Math.sin(a), 0.55) }
    if (!live) for (let i = 1; i <= 15; i++) raw.push(0, R + i * 0.5, 0.55)
    const pts = smoothInk(raw, Math.min(2.5, Math.max(0.6, size * 0.3)), 0.6)
    const out = strokeOutline(pts, { tool: 'ballpoint', size, pressure: true }, !live)
    let miss = 0, tot = 0
    const half = size * 0.5 * 0.85
    for (let x = -R - 2; x <= R + 2; x += 0.05) for (let y = -R - 2; y <= R + 2; y += 0.05) {
      const r = Math.hypot(x, y)
      let ang = Math.atan2(y, x) - Math.PI / 2; while (ang < 0) ang += Math.PI * 2
      const drawn = ang <= (n / 50) * Math.PI * 2
      if (Math.abs(r - R) < half * 0.8 && drawn) { tot++; if (!nonzeroInside(out, x, y)) miss++ }
    }
    expect(miss / tot, `size ${size} R ${R} ${live ? 'live' : 'done'}`).toBeLessThan(0.05)
  }
})
