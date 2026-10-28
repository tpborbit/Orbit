/* Graphite pencil (like Goodnotes' Standard Pencil): a grainy, paper-textured line whose darkness
 * follows Pencil pressure — press lightly for a faint sketch line, harder for dark shading.
 * The stroke's outline (same as other pens) is filled with a graphite grain texture; inside it the
 * centre line is painted in short runs, each as dark as the pressure there. */

const TILE = 96
/** grain size: the tile is drawn at this scale in page units (smaller = finer grain) */
const GRAIN_SCALE = 0.55

let noise: Uint8ClampedArray | null = null
/** graphite on paper: mostly dense specks, some paper showing through, a few darker clumps */
function grain(): Uint8ClampedArray {
  if (noise) return noise
  let seed = 7
  const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647)
  const a = new Uint8ClampedArray(TILE * TILE)
  for (let i = 0; i < a.length; i++) {
    const r = rnd()
    a[i] = r < 0.2 ? 0 : r < 0.32 ? 70 + rnd() * 60 : 150 + rnd() * 105
  }
  // clumps of 2×2 (graphite grains catching on paper fibres)
  for (let k = 0; k < TILE * TILE * 0.05; k++) {
    const x = Math.floor(rnd() * TILE)
    const y = Math.floor(rnd() * TILE)
    const v = 200 + rnd() * 55
    for (const [dx, dy] of [[0, 0], [1, 0], [0, 1], [1, 1]]) a[((y + dy) % TILE) * TILE + ((x + dx) % TILE)] = v
  }
  // paper pores: small clear holes
  for (let k = 0; k < TILE * TILE * 0.02; k++) {
    const x = Math.floor(rnd() * TILE)
    const y = Math.floor(rnd() * TILE)
    a[y * TILE + x] = 0
    a[y * TILE + ((x + 1) % TILE)] = 0
  }
  return (noise = a)
}

const tiles = new Map<string, HTMLCanvasElement>()
/** the grain tile in one colour (alpha = grain) */
export function grainTile(color: string, sparse = false): HTMLCanvasElement {
  const key = sparse ? color + '|s' : color
  let t = tiles.get(key)
  if (t) return t
  t = document.createElement('canvas')
  t.width = t.height = TILE
  const g = t.getContext('2d')!
  g.fillStyle = color
  g.fillRect(0, 0, 1, 1)
  const [r, gg, b] = g.getImageData(0, 0, 1, 1).data
  const img = g.createImageData(TILE, TILE)
  const a = grain()
  for (let i = 0; i < a.length; i++) {
    img.data[i * 4] = r
    img.data[i * 4 + 1] = gg
    img.data[i * 4 + 2] = b
    // sparse: only the strongest specks — the ragged edge where graphite catches the paper
    img.data[i * 4 + 3] = sparse ? (a[i] > 225 && (i * 2654435761) % 7 < 3 ? a[i] : 0) : a[i]
  }
  g.putImageData(img, 0, 0)
  if (tiles.size > 64) tiles.clear()
  tiles.set(key, t)
  return t
}

const urls = new Map<string, string>()
/** for SVG (typed notes): the tile as an image URL */
export function grainTileUrl(color: string): string {
  let u = urls.get(color)
  if (!u) urls.set(color, (u = grainTile(color).toDataURL()))
  return u
}
export const GRAIN_TILE_UNITS = TILE * GRAIN_SCALE

const patterns = new WeakMap<CanvasRenderingContext2D, Map<string, CanvasPattern>>()
function pattern(c: CanvasRenderingContext2D, color: string, sparse = false): CanvasPattern | string {
  let m = patterns.get(c)
  if (!m) patterns.set(c, (m = new Map()))
  const key = sparse ? color + '|s' : color
  let p = m.get(key)
  if (!p) {
    const made = c.createPattern(grainTile(color, sparse), 'repeat')
    if (!made) return color
    made.setTransform(new DOMMatrix().scale(GRAIN_SCALE))
    p = made
    if (m.size > 64) m.clear()
    m.set(key, p)
  }
  return p
}

/** pressure → darkness (0–1). Light touch ≈ 40 %, firm ≈ full. */
export function pencilDarkness(p: number, hasPressure: boolean): number {
  if (!hasPressure) return 0.86
  const q = Math.min(1, Math.max(0, p) / 0.75)
  return 0.38 + 0.62 * Math.pow(q, 0.9)
}

const LEVELS = 10

/**
 * Draw a pencil stroke. `outline` is the stroke's filled shape, `points` its smoothed centre line
 * (flat x, y, pressure). Uses the context's current globalAlpha as the overall opacity.
 */
export function drawPencil(c: CanvasRenderingContext2D, outline: Path2D, points: number[], size: number, hasPressure: boolean, color: string) {
  const base = c.globalAlpha
  const pat = pattern(c, color)
  c.save()
  c.clip(outline)
  c.fillStyle = pat
  c.strokeStyle = pat
  const n = points.length / 3
  if (n < 3) {
    c.globalAlpha = base * pencilDarkness(points[2] ?? 0.5, hasPressure)
    c.fill(outline)
    c.restore()
    return
  }
  c.lineWidth = size * 3 // wider than the outline: the clip gives the real edge
  c.lineJoin = 'round'
  c.lineCap = 'butt'
  const level = (i: number) => Math.round(pencilDarkness(points[i * 3 + 2], hasPressure) * LEVELS) / LEVELS
  let start = 0
  let cur = level(0)
  /** a point `ext` past the end point i, continuing the direction from j to i (covers the round cap) */
  const past = (i: number, j: number): [number, number] => {
    const dx = points[i * 3] - points[j * 3]
    const dy = points[i * 3 + 1] - points[j * 3 + 1]
    const l = Math.hypot(dx, dy) || 1
    const ext = size * 1.6
    return [points[i * 3] + (dx / l) * ext, points[i * 3 + 1] + (dy / l) * ext]
  }
  const run = (from: number, to: number, lv: number) => {
    c.globalAlpha = base * lv
    c.beginPath()
    if (from === 0) {
      const [x, y] = past(0, Math.min(2, n - 1))
      c.moveTo(x, y)
      c.lineTo(points[0], points[1])
    } else c.moveTo(points[from * 3], points[from * 3 + 1])
    for (let i = from + 1; i <= to; i++) c.lineTo(points[i * 3], points[i * 3 + 1])
    if (to === n - 1) c.lineTo(...past(n - 1, Math.max(0, n - 3)))
    c.stroke()
  }
  for (let i = 1; i < n; i++) {
    const lv = level(i)
    if (lv !== cur || i === n - 1) {
      run(start, i, cur)
      start = i
      cur = lv
    }
  }
  c.restore()
  // ragged edge: a few specks just outside the line, like graphite on paper texture
  c.save()
  c.strokeStyle = pattern(c, color, true)
  c.lineWidth = Math.max(0.6, size * 0.55)
  c.lineJoin = 'round'
  c.globalAlpha = base * 0.7 * pencilDarkness(points[Math.floor(n / 2) * 3 + 2], hasPressure)
  c.stroke(outline)
  c.restore()
  c.globalAlpha = base
}
