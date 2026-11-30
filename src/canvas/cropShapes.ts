/* Shapes for cropping images. Each shape is an outline in a 0–1 box; it is stretched to the crop
 * frame and saved as the image's clip polygon (the same mechanism freehand crop uses). */

export type CropShape = 'rounded' | 'circle' | 'heart' | 'star' | 'flower' | 'hexagon' | 'triangle'
import { minOf, maxOf } from '../lib/arr'

export const CROP_SHAPES: Array<{ id: CropShape; label: string }> = [
  { id: 'rounded', label: 'Rounded' },
  { id: 'circle', label: 'Circle' },
  { id: 'heart', label: 'Heart' },
  { id: 'star', label: 'Star' },
  { id: 'flower', label: 'Flower' },
  { id: 'hexagon', label: 'Hexagon' },
  { id: 'triangle', label: 'Triangle' },
]

/** fit points into the 0–1 box; also returns the shape's natural width/height ratio */
function normalize(pts: Array<[number, number]>): { pts: number[]; aspect: number } {
  const xs = pts.map((p) => p[0])
  const ys = pts.map((p) => p[1])
  const x0 = minOf(xs)
  const y0 = minOf(ys)
  const w = maxOf(xs) - x0 || 1
  const h = maxOf(ys) - y0 || 1
  return { pts: pts.flatMap(([x, y]) => [(x - x0) / w, (y - y0) / h]), aspect: w / h }
}

const N = 120 // points for curved outlines: smooth at any size

const cache = new Map<CropShape, { pts: number[]; aspect: number }>()

/** unit outline [x0,y0,x1,y1,…] in 0–1 */
export function unitShape(shape: CropShape): number[] {
  return shapeInfo(shape).pts
}
/** width ÷ height the shape looks right at (circle 1, hexagon ≈1.15…) */
export function shapeAspect(shape: CropShape): number {
  return shapeInfo(shape).aspect
}

function shapeInfo(shape: CropShape): { pts: number[]; aspect: number } {
  const hit = cache.get(shape)
  if (hit) return hit
  const pts: Array<[number, number]> = []
  switch (shape) {
    case 'circle':
      for (let i = 0; i < N; i++) {
        const t = (i / N) * Math.PI * 2
        pts.push([Math.cos(t), Math.sin(t)])
      }
      break
    case 'rounded': {
      const r = 0.16
      const corner = (cx: number, cy: number, a0: number) => {
        for (let i = 0; i <= 12; i++) {
          const a = a0 + (i / 12) * (Math.PI / 2)
          pts.push([cx + r * Math.cos(a), cy + r * Math.sin(a)])
        }
      }
      corner(1 - r, r, -Math.PI / 2) // top-right
      corner(1 - r, 1 - r, 0) // bottom-right
      corner(r, 1 - r, Math.PI / 2) // bottom-left
      corner(r, r, Math.PI) // top-left
      break
    }
    case 'heart':
      for (let i = 0; i < N; i++) {
        const t = (i / N) * Math.PI * 2
        const x = 16 * Math.sin(t) ** 3
        const y = 13 * Math.cos(t) - 5 * Math.cos(2 * t) - 2 * Math.cos(3 * t) - Math.cos(4 * t)
        pts.push([x, -y])
      }
      break
    case 'star':
      for (let i = 0; i < 10; i++) {
        const a = -Math.PI / 2 + (i * Math.PI) / 5
        const r = i % 2 ? 0.42 : 1
        pts.push([r * Math.cos(a), r * Math.sin(a)])
      }
      break
    case 'flower':
      for (let i = 0; i < N; i++) {
        const t = (i / N) * Math.PI * 2
        const r = 0.78 + 0.22 * Math.cos(6 * t)
        pts.push([r * Math.cos(t - Math.PI / 2), r * Math.sin(t - Math.PI / 2)])
      }
      break
    case 'hexagon':
      for (let i = 0; i < 6; i++) {
        const a = (i * Math.PI) / 3
        pts.push([Math.cos(a), Math.sin(a)])
      }
      break
    case 'triangle':
      pts.push([0.5, 0], [1, 0.866], [0, 0.866])
      break
  }
  const out = normalize(pts)
  cache.set(shape, out)
  return out
}

/** default roundness of the 'rounded' shape: corner radius as a share of the shorter side */
export const DEFAULT_ROUND = 0.16

/** a rectangle with round corners filling a frame; `round` 0 (square) … 0.5 (pill/circle) of the shorter side */
export function roundedRectPolygon(frame: { x: number; y: number; width: number; height: number }, round = DEFAULT_ROUND): number[] {
  const { x, y, width: w, height: h } = frame
  const r = Math.max(0, Math.min(0.5, round)) * Math.min(w, h)
  if (r < 0.01) return [x, y, x + w, y, x + w, y + h, x, y + h]
  const out: number[] = []
  const corner = (cx: number, cy: number, a0: number) => {
    for (let i = 0; i <= 12; i++) {
      const a = a0 + (i / 12) * (Math.PI / 2)
      out.push(cx + r * Math.cos(a), cy + r * Math.sin(a))
    }
  }
  corner(x + w - r, y + r, -Math.PI / 2)
  corner(x + w - r, y + h - r, 0)
  corner(x + r, y + h - r, Math.PI / 2)
  corner(x + r, y + r, Math.PI)
  return out
}

/** the shape stretched over a frame, as a polygon in the frame's coordinates (rounded: corners stay circular) */
export function shapePolygon(shape: CropShape, frame: { x: number; y: number; width: number; height: number }, round = DEFAULT_ROUND): number[] {
  if (shape === 'rounded') return roundedRectPolygon(frame, round)
  return unitShape(shape).map((v, i) => (i % 2 ? frame.y + v * frame.height : frame.x + v * frame.width))
}

/** SVG path for a small preview icon (size × size) */
export function shapeIconPath(shape: CropShape, size: number, pad = 2): string {
  const p = unitShape(shape)
  const s = size - pad * 2
  let d = ''
  for (let i = 0; i < p.length; i += 2) d += `${i ? 'L' : 'M'}${(pad + p[i] * s).toFixed(1)} ${(pad + p[i + 1] * s).toFixed(1)}`
  return d + 'Z'
}

/** shapes whose frame keeps the shape's own proportions by default while resizing */
export const LOCK_BY_DEFAULT: CropShape[] = ['circle', 'heart', 'star', 'flower', 'hexagon', 'triangle']
