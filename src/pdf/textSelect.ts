import { pageText } from './search'

/** One character of a PDF page's text layer, in page display coordinates (points). */
export interface Glyph {
  ch: string
  x: number
  y: number
  w: number
  h: number
  /** text inserted before this glyph when copying (' ' between runs, '\n' between lines) */
  sep: string
}

export interface PageGlyphs {
  glyphs: Glyph[]
}

let measureCtx: CanvasRenderingContext2D | null = null
function relWidths(str: string): number[] {
  // Proportional character widths from a generic font, scaled to the run's real width later.
  if (!measureCtx) measureCtx = document.createElement('canvas').getContext('2d')
  const ctx = measureCtx
  if (!ctx) return [...str].map(() => 1)
  ctx.font = '100px sans-serif'
  return [...str].map((c) => Math.max(1, ctx.measureText(c).width))
}

const cache = new Map<string, PageGlyphs>()
const pending = new Map<string, Promise<PageGlyphs>>()

/** Cached glyphs (synchronous), or undefined if not loaded yet. */
export function cachedGlyphs(fileId: string, index: number): PageGlyphs | undefined {
  return cache.get(`${fileId}:${index}`)
}

export function loadGlyphs(fileId: string, index: number): Promise<PageGlyphs> {
  const key = `${fileId}:${index}`
  const hit = cache.get(key)
  if (hit) return Promise.resolve(hit)
  let p = pending.get(key)
  if (!p) {
    p = pageText(fileId, index).then((pt) => {
      const glyphs: Glyph[] = []
      let prev: { x: number; y: number; h: number; right: number } | null = null
      for (const r of pt.runs) {
        const chars = [...r.str]
        if (!chars.length) continue
        const rel = relWidths(r.str)
        const total = rel.reduce((a, b) => a + b, 0)
        let x = r.x
        let sep = ''
        if (prev) {
          const sameLine = Math.abs(r.y + r.height / 2 - (prev.y + prev.h / 2)) < Math.max(r.height, prev.h) * 0.5
          if (!sameLine) sep = '\n'
          else if (r.x - prev.right > r.height * 0.15 && !/\s$/.test(glyphs[glyphs.length - 1]?.ch ?? '') && !/^\s/.test(r.str)) sep = ' '
        }
        chars.forEach((ch, i) => {
          const w = (rel[i] / total) * r.width
          glyphs.push({ ch, x, y: r.y, w, h: r.height, sep: i === 0 ? sep : '' })
          x += w
        })
        prev = { x: r.x, y: r.y, h: r.height, right: r.x + r.width }
      }
      const out = { glyphs }
      cache.set(key, out)
      pending.delete(key)
      return out
    })
    pending.set(key, p)
    p.catch(() => pending.delete(key))
  }
  return p
}

/** Glyph under (or very near) a page point. `strict` requires the point to be on the text line. */
export function glyphAt(pg: PageGlyphs, x: number, y: number, tol = 4, strict = true): number {
  let best = -1
  let bd = Infinity
  pg.glyphs.forEach((g, i) => {
    if (!g.ch.trim() && strict) return
    const dx = x < g.x ? g.x - x : x > g.x + g.w ? x - (g.x + g.w) : 0
    const dy = y < g.y ? g.y - y : y > g.y + g.h ? y - (g.y + g.h) : 0
    if (strict && (dx > tol || dy > tol)) return
    // prefer staying on the same line: vertical distance weighs more
    const d = dx + dy * 4
    if (d < bd) {
      bd = d
      best = i
    }
  })
  return best
}

/** Expand an index to the surrounding word. */
export function wordAt(pg: PageGlyphs, i: number): [number, number] {
  const isWord = (k: number) => !!pg.glyphs[k] && /[\p{L}\p{N}\p{M}_'’-]/u.test(pg.glyphs[k].ch)
  if (!isWord(i)) return [i, i]
  let a = i
  let b = i
  while (a > 0 && isWord(a - 1) && !pg.glyphs[a].sep) a--
  while (b < pg.glyphs.length - 1 && isWord(b + 1) && !pg.glyphs[b + 1].sep) b++
  return [a, b]
}

export function selectedText(pg: PageGlyphs, a: number, b: number): string {
  let s = ''
  for (let i = a; i <= b; i++) s += (i > a ? pg.glyphs[i].sep : '') + pg.glyphs[i].ch
  return s.replace(/[ \t]+\n/g, '\n').trim()
}

/** One rectangle per line of the selection. */
export function selectionRects(pg: PageGlyphs, a: number, b: number) {
  const rects: Array<{ x: number; y: number; width: number; height: number }> = []
  let cur: { x1: number; y1: number; x2: number; y2: number } | null = null
  for (let i = a; i <= b; i++) {
    const g = pg.glyphs[i]
    if (cur && (g.sep === '\n' || Math.abs(g.y - cur.y1) > g.h * 0.5)) {
      rects.push({ x: cur.x1, y: cur.y1, width: cur.x2 - cur.x1, height: cur.y2 - cur.y1 })
      cur = null
    }
    if (!cur) cur = { x1: g.x, y1: g.y, x2: g.x + g.w, y2: g.y + g.h }
    else {
      cur.x1 = Math.min(cur.x1, g.x)
      cur.x2 = Math.max(cur.x2, g.x + g.w)
      cur.y1 = Math.min(cur.y1, g.y)
      cur.y2 = Math.max(cur.y2, g.y + g.h)
    }
  }
  if (cur) rects.push({ x: cur.x1, y: cur.y1, width: cur.x2 - cur.x1, height: cur.y2 - cur.y1 })
  return rects
}
