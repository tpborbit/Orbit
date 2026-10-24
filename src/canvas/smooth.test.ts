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

describe('ink reaches the very start and end of a stroke', () => {
  // a head circle (r = 3) drawn first, then the body — like a Thai letter
  const pts: number[] = []
  for (let i = 0; i <= 40; i++) {
    const a = Math.PI / 2 + (i / 40) * Math.PI * 2
    pts.push(3 * Math.cos(a), 3 * Math.sin(a), 0.55)
  }
  for (let i = 1; i <= 20; i++) pts.push(0, 3 + i * 0.5, 0.55)
  const near = (out: number[][], x: number, y: number, d: number) => out.some(([ox, oy]) => Math.hypot(ox - x, oy - y) <= d)
  it('draws the beginning of the head circle (it used to skip the first pen-width)', async () => {
    const { strokeOutline } = await import('./ink')
    const out = strokeOutline(pts, { tool: 'pen', size: 2, pressure: true }, true)
    // a point on the circle a quarter turn in (≈4.7 units along) must be covered by the outline
    const qx = 3 * Math.cos(Math.PI)
    const qy = 3 * Math.sin(Math.PI)
    expect(near(out, qx, qy, 1.6)).toBe(true)
  })
  it('the line reaches the Pencil tip (no 3-unit gap at the end, even mid-stroke)', async () => {
    const { strokeOutline } = await import('./ink')
    const out = strokeOutline(pts, { tool: 'pen', size: 2, pressure: true }, false)
    const ex = pts[pts.length - 3]
    const ey = pts[pts.length - 2]
    expect(near(out, ex, ey, 1.4)).toBe(true)
    // nothing from the outline is more than half a pen-width past the end
    expect(Math.max(...out.map(([, y]) => y))).toBeLessThan(ey + 1.6)
  })
})

describe('a small circle stays a circle while it is being drawn', () => {
  it('no straight cut-offs at the start or at the Pencil tip', async () => {
    const { strokeOutline } = await import('./ink')
    const pts: number[] = []
    for (let i = 0; i <= 60; i++) {
      const a = (i / 60) * Math.PI * 1.9 // almost closed, pen still down
      pts.push(3 * Math.cos(a), 3 * Math.sin(a), 0.55)
    }
    const out = strokeOutline(pts, { tool: 'ballpoint', size: 1, pressure: true }, false)
    // the outline hugs the circle: inner edge ≈ 3 − half width, outer ≈ 3 + half width
    const r = out.map(([x, y]) => Math.hypot(x, y))
    expect(Math.min(...r)).toBeGreaterThan(2.25)
    expect(Math.max(...r)).toBeLessThan(3.75)
  })
})

describe('highlighter straight lines', () => {
  it('a wobbly near-horizontal swipe becomes a level straight line', async () => {
    const { straightenStroke } = await import('./geometry')
    const pts: number[] = []
    for (let i = 0; i <= 50; i++) pts.push(i * 4, 100 + Math.sin(i / 3) * 2 + i * 0.05, 0.5)
    const out = straightenStroke(pts, 1)!
    expect(out).not.toBeNull()
    const ys = out.filter((_, i) => i % 3 === 1)
    expect(Math.max(...ys) - Math.min(...ys)).toBeLessThan(0.001) // level
    expect(out[0]).toBe(0)
    expect(out[out.length - 3]).toBe(200)
  })
  it('a slanted swipe stays slanted but straight', async () => {
    const { straightenStroke } = await import('./geometry')
    const pts: number[] = []
    for (let i = 0; i <= 40; i++) pts.push(i * 3, i * 2 + (i % 3) * 0.5, 0.5)
    const out = straightenStroke(pts, 1)!
    // still rising (not levelled), and every point on one straight line
    expect(out[out.length - 2] - out[1]).toBeGreaterThan(70)
    const k = (out[out.length - 2] - out[1]) / (out[out.length - 3] - out[0])
    for (let i = 0; i < out.length; i += 3) expect(Math.abs(out[i + 1] - (out[1] + k * (out[i] - out[0])))).toBeLessThan(1e-6)
  })
  it('curves, circles and scribbles are left alone', async () => {
    const { straightenStroke } = await import('./geometry')
    const arc: number[] = []
    for (let i = 0; i <= 40; i++) arc.push(100 * Math.cos(i / 25), 100 * Math.sin(i / 25), 0.5)
    expect(straightenStroke(arc, 1)).toBeNull()
    const back: number[] = []
    for (let i = 0; i <= 40; i++) back.push(i < 20 ? i * 5 : (40 - i) * 5 + 20, 0, 0.5)
    expect(straightenStroke(back, 1)).toBeNull()
  })
})

describe('invert colours', () => {
  const lum = (h: string) => {
    const [r, g, b] = [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16))
    return (0.299 * r + 0.587 * g + 0.114 * b) / 255
  }
  it('opposite colour; dark ink turns clearly light, light ink clearly dark', async () => {
    const { invertColor } = await import('./context')
    expect(invertColor('#000000')).toBe('#ffffff')
    expect(invertColor('#ffffff')).toBe('#000000')
    for (const dark of ['#1d1d1f', '#3a2d8a', '#3662af', '#0a3d91']) expect(lum(invertColor(dark))).toBeGreaterThanOrEqual(0.615)
    for (const light of ['#00c7be', '#34c759', '#72a0ff', '#9b9bff', '#ff7068', '#ffcc00']) expect(lum(invertColor(light))).toBeLessThanOrEqual(0.385)
    // still the opposite hue: teal → a red
    const t = invertColor('#00c7be')
    expect(parseInt(t.slice(1, 3), 16)).toBeGreaterThan(parseInt(t.slice(3, 5), 16) * 2)
  })
  it('keeps alpha, handles short hex and rgb(), passes other values through', async () => {
    const { invertColor } = await import('./context')
    expect(invertColor('#fff')).toBe('#000000')
    expect(invertColor('#ff706880').slice(7)).toBe('80')
    expect(invertColor('rgb(0, 0, 0)')).toBe('#ffffff')
    expect(invertColor('transparent')).toBe('transparent')
  })
})
