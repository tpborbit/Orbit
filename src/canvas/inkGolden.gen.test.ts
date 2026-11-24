/* Writes the golden values the Swift port of the ink engine (native/orbit-ink) is tested against.
 * Run: GOLDEN=1 npx vitest run src/canvas/inkGolden.gen.test.ts */
import { writeFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'
import { steadyLiftOff, strokeOutline } from './ink'
import { smoothInk, straightenStroke } from './geometry'
import { recognizeShape } from './recognize'
import type { InkTool } from '../db/types'

let seed = 11
const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647)
function stroke(kind: string): number[] {
  const out: number[] = []
  if (kind === 'loop') for (let i = 0; i < 60; i++) { const a = (i / 59) * Math.PI * 2.3; out.push(50 + Math.cos(a) * 6 + i * 0.3, 40 + Math.sin(a) * 6, 0.3 + 0.5 * Math.sin(i / 9) ** 2) }
  if (kind === 'line') for (let i = 0; i < 40; i++) out.push(10 + i * 3, 20 + rnd() * 0.6, 0.5 + rnd() * 0.3)
  if (kind === 'zig') for (let i = 0; i < 30; i++) out.push(10 + i * 2, 10 + (i % 6 < 3 ? i % 3 : 3 - (i % 3)) * 4, 0.6)
  if (kind === 'dot') out.push(5, 5, 0.5)
  if (kind === 'two') out.push(5, 5, 0.5, 9, 7, 0.6)
  if (kind === 'wobble') for (let i = 0; i < 80; i++) out.push(i * 0.7 + rnd() * 0.5, 30 + Math.sin(i / 5) * 8 + rnd() * 0.5, Math.min(1, 0.2 + i / 60))
  return out
}
const tools: InkTool[] = ['pen', 'fountain', 'ballpoint', 'brush', 'pencil', 'highlighter']
const kinds = ['loop', 'line', 'zig', 'dot', 'two', 'wobble']

describe('ink golden', () => {
  it.runIf(process.env.GOLDEN)('writes native/orbit-ink/Tests/OrbitInkTests/golden.json', () => {
    const outlines: unknown[] = []
    for (const k of kinds) {
      const pts = stroke(k)
      for (const t of tools)
        for (const size of [1.5, 4, 16])
          for (const pressure of [true, false]) {
            const o = strokeOutline(pts.length === 3 ? [...pts, pts[0] + 0.1, pts[1] + 0.1, pts[2]] : pts, { tool: t, size, pressure }, true)
            outlines.push({ points: pts, tool: t, size, pressure, outline: o.flat() })
          }
    }
    const smooth: unknown[] = []
    for (const k of kinds) {
      const pts = stroke(k)
      for (const [step, md] of [[0.6, 0.6], [1.2, 0.3], [2.5, 0.4]]) smooth.push({ points: pts, step, minDist: md, out: smoothInk(pts, step, md) })
    }
    const misc: unknown[] = []
    for (const k of kinds) {
      const pts = stroke(k)
      misc.push({ points: pts, lift: steadyLiftOff(pts), straight: straightenStroke(pts, 1.3) })
    }
    // shapes drawn by hand: line, box, circle, triangle, pentagon, scribble
    const shapes: unknown[] = []
    const poly = (corners: number[][], n = 12) => {
      const out: number[] = []
      for (let k = 0; k < corners.length; k++) {
        const [ax, ay] = corners[k]
        const [bx, by] = corners[(k + 1) % corners.length]
        for (let i = 0; i < n; i++) out.push(ax + ((bx - ax) * i) / n + (rnd() - 0.5) * 1.5, ay + ((by - ay) * i) / n + (rnd() - 0.5) * 1.5, 0.5)
      }
      out.push(corners[0][0] + 2, corners[0][1] + 1, 0.5)
      return out
    }
    const circle: number[] = []
    for (let i = 0; i <= 48; i++) circle.push(100 + Math.cos((i / 48) * Math.PI * 2) * 60 + (rnd() - 0.5) * 2, 100 + Math.sin((i / 48) * Math.PI * 2) * 40 + (rnd() - 0.5) * 2, 0.5)
    const inputs = [
      stroke('line'),
      poly([[10, 10], [210, 10], [210, 130], [10, 130]]),
      circle,
      poly([[50, 10], [120, 140], [-20, 140]]),
      poly([[60, 0], [120, 45], [95, 115], [25, 115], [0, 45]]),
      stroke('wobble'),
      stroke('loop'),
      poly([[0, 0], [100, 30], [80, 120], [-10, 90]]),
    ]
    for (const pts of inputs) shapes.push({ points: pts, shape: recognizeShape(pts) })
    writeFileSync('native/orbit-ink/Tests/OrbitInkTests/golden.json', JSON.stringify({ outlines, smooth, misc, shapes }))
    expect(outlines.length).toBe(kinds.length * tools.length * 6)
  })
})
