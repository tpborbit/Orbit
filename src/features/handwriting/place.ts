/**
 * Handwriting onto a notebook page: the engine's strokes become ordinary ink (stroke items, one group per call).
 * On ruled pages (lined, grid, Cornell) each line sits on the paper's lines; text that doesn't fit flows onto new
 * pages after this one (same paper). Used by the editor's `handwrite` command (iPad, Android) and the web.
 */
import { db } from '../../db/db'
import type { CanvasObject, DocPage, OrbitDocument } from '../../db/types'
import { newId, nowIso } from '../../lib/util'
import { handwrite } from './engine'
import { handwritingFor } from './store'
import type { Handwriting } from './types'

export interface HandwriteRequest {
  pageId: string
  /** top-left of the text on the page (page points) */
  x: number
  y: number
  /** wrap width; default: to the page's right margin */
  width?: number
  text: string
  size: number
  color: string
  handwritingId?: string
  /** 0…1 */
  messiness?: number
  /** extra room between letters (em) */
  spacing?: number
  /** sit on the page's ruled lines (default: yes when the page has them) */
  fitLines?: boolean
  seed?: number
  tool?: 'ballpoint' | 'fountain' | 'pencil'
  /** the typed text box this ink replaces: the ink takes its place, line for line */
  box?: TypedBox
  /** what the ink takes the place of (the text box, or the ink these words had before): gone in the same moment */
  replaceIds?: string[]
  /** the text box kept with the ink, so its words can be opened again */
  typed?: TypedWords
  /** the notebook layer it goes on ('' or missing: the first) */
  layer?: string
}

/** the words of typed handwriting, as the text box they came from (`data.typed` on a few of the strokes) */
export interface TypedWords {
  x: number
  y: number
  w: number
  h: number
  /** the text box's data */
  d: Record<string, unknown>
  /** the handwriting it was written in */
  hw: string
  /** how it was written (seed, messiness…), so its words open looking the same (Swift: TypedInk.Look) */
  look?: Record<string, unknown>
}

/** the words on the three biggest strokes, each with its own size and place then (Swift: TypedInk.remember) */
export function rememberWords(items: CanvasObject[], typed: TypedWords): void {
  const big = items.filter((o) => o.type === 'stroke').sort((a, b) => b.width + b.height - (a.width + a.height))
  for (const o of big.slice(0, 3)) {
    const data = o.data as unknown as { points: number[]; typed?: unknown }
    data.typed = { ...typed, b: [o.x, o.y, o.width, o.height], n: data.points.length }
  }
}

export interface TypedBox {
  /** room between the box's edge and its text */
  pad: number
  /** the first line's baseline, from the box's top */
  firstBaseline: number
  lineHeight: number
  align?: 'left' | 'center' | 'right'
  /** the text as it was broken into lines on screen */
  lines: string[]
  /** wraps at the box's width by the handwriting's own letters, not line for line as typed (what typing in it shows) */
  wrap?: boolean
}

export interface HandwriteResult {
  /** new stroke items, by page */
  byPage: Map<string, CanvasObject[]>
  /** pages added after `pageId` for text that didn't fit (already saved in the document) */
  newPages: DocPage[]
  missing: string[]
  groupId: string
  /** no handwriting made yet */
  noHandwriting?: boolean
}

const MARGIN = 36

/** the paper's ruled lines: first line, spacing and the writing area's sides at height y */
export function ruling(page: DocPage): { first: number; step: number; left: (y: number) => number; right: number } | null {
  if (page.source.kind !== 'template') return null
  const w = page.width
  switch (page.source.template) {
    case 'lined':
      return { first: 72, step: 24, left: () => MARGIN, right: w - MARGIN }
    case 'grid':
      return { first: 24, step: 24, left: () => 24, right: w - 24 }
    case 'cornell': {
      const cue = Math.round(w * 0.3)
      const sum = 24 * Math.round((page.height * 0.8) / 24)
      // notes column above the summary, full width below it
      return { first: 96, step: 24, left: (y) => (y < sum ? cue + 8 : 24), right: w - 24 }
    }
    default:
      return null
  }
}

/** the plain font's width of a text, in em (a canvas measure in the app; estimated in tests) */
let measurer: ((text: string) => number) | undefined
function fontMeasure(): ((text: string) => number) | undefined {
  if (measurer) return measurer
  try {
    if (typeof document === 'undefined') return undefined
    const ctx = document.createElement('canvas').getContext('2d')
    if (!ctx) return undefined
    ctx.font = '100px -apple-system, "Helvetica Neue", "Sukhumvit Set", "Thonburi", sans-serif'
    return (measurer = (text) => ctx.measureText(text).width / 100)
  } catch {
    return undefined
  }
}

/**
 * The words laid out on a page: their strokes from the first line's baseline, and where that line starts. What typing
 * shows (live.ts) and what is put on the page come from here, so nothing moves when the text box closes.
 */
export function arrange(req: HandwriteRequest, hand: Handwriting, page: DocPage, places = false) {
  const rule = req.fitLines === false ? null : ruling(page)
  const box = req.box && (req.box.wrap || req.box.lines?.length) ? req.box : null
  let size = Math.max(4, req.size)
  // line spacing: the paper's (a multiple of it for big writing), else 1.35 × size
  const lineHeight = rule ? rule.step * Math.max(1, Math.round((size * 1.3) / rule.step)) : (box?.lineHeight ?? size * 1.35)
  const x = box ? req.x + box.pad : rule ? Math.max(req.x, rule.left(req.y + size)) : req.x
  const right = rule ? rule.right : page.width - MARGIN
  const width = Math.max(size * 2, box ? (req.width ?? right - x) - box.pad * 2 : (req.width ?? right - x))
  // the first baseline: on the first ruled line at or below where 0.8 × size from the top falls
  const firstBaselineAt = (top: number) => (rule ? rule.first + rule.step * Math.max(0, Math.ceil((top + size * 0.8 - rule.first) / rule.step - 1e-6)) : top + size * 0.8)
  const seed = req.seed ?? (Math.random() * 2 ** 31) | 0
  const measure = fontMeasure()
  const write = (text: string, wrap: number) => handwrite(text, hand, { places, size, color: req.color, width: wrap, lineHeight, messiness: req.messiness ?? 0.35, spacing: req.spacing, seed, tool: req.tool, firstBaseline: 0, measure })
  const asTyped = box && !box.wrap
  let r = write(asTyped ? box.lines.join('\n') : req.text, asTyped ? Infinity : box ? Math.max(size * 2, Math.min(width, page.width - 8 - x)) : width)
  if (asTyped) {
    // the same lines as typed; handwriting that runs wider is made a little smaller, and only wraps again if that isn't enough
    const edge = page.width - 8 - x
    const limit = Math.max(size * 2, box.lines.length === 1 && (box.align ?? 'left') === 'left' ? edge : Math.min(edge, width * 1.15))
    if (r.width > limit) {
      const full = size
      size = full * Math.max(0.8, (limit / r.width) * 0.99)
      r = write(box.lines.join('\n'), Infinity)
      if (r.width > limit) {
        size = full
        r = write(req.text, limit)
      }
    }
  }
  const shift = (n: number) => (box && box.align && box.align !== 'left' ? (width - (r.lineWidths?.[n] ?? width)) * (box.align === 'center' ? 0.5 : 1) : 0)
  // in place of typed text: its own baseline, or the nearest ruled line to it
  const typedAt = box ? req.y + box.firstBaseline : 0
  const first = !box ? firstBaselineAt(req.y) : rule ? rule.first + rule.step * Math.max(0, Math.round((typedAt - rule.first) / rule.step)) : typedAt
  return { r, size, lineHeight, first, x, shift }
}

/** write `req.text` onto the page; saves the items (and any new pages) and returns them */
export async function placeHandwriting(doc: OrbitDocument, req: HandwriteRequest, hw?: Handwriting): Promise<HandwriteResult> {
  const groupId = newId()
  const byPage = new Map<string, CanvasObject[]>()
  const hand = hw ?? (await handwritingFor(req.handwritingId))
  if (!hand) return { byPage, newPages: [], missing: [], groupId, noHandwriting: true }
  const fresh = (await db.documents.get(doc.id)) ?? doc
  const at = fresh.pages.findIndex((p) => p.id === req.pageId)
  if (at < 0) return { byPage, newPages: [], missing: [], groupId }
  const page = fresh.pages[at]
  const { r, size, lineHeight, first, x, shift } = arrange(req, hand, page)
  // place line by line: this page first, then new pages after it as needed
  const bottom = (p: DocPage) => p.height - MARGIN
  const newPages: DocPage[] = []
  let target = page
  let baseline = first
  let lineX = x
  const lineSpot: Array<{ page: DocPage; baseline: number; x: number }> = []
  for (let n = 0; n < r.lines; n++) {
    if (baseline + size * 0.3 > bottom(target) && (n > 0 || baseline > target.height)) {
      const np: DocPage = target.source.kind === 'template' ? { id: newId(), source: { ...target.source }, width: target.width, height: target.height, rotation: 0 } : { id: newId(), source: { kind: 'template', template: 'lined' }, width: target.width, height: target.height, rotation: 0 }
      newPages.push(np)
      target = np
      const nr = req.fitLines === false ? null : ruling(np)
      baseline = nr ? nr.first + nr.step * Math.max(1, Math.ceil((MARGIN + size * 0.8 - nr.first) / nr.step)) : MARGIN + size * 0.8
      lineX = nr ? Math.max(x, nr.left(baseline)) : x
    }
    lineSpot.push({ page: target, baseline, x: lineX + shift(n) })
    baseline += lineHeight
  }
  const now = nowIso()
  let z = Date.now() / 1e12
  for (const s of r.strokes) {
    const spot = lineSpot[s.line ?? 0] ?? lineSpot[lineSpot.length - 1]
    if (!spot) continue
    // the engine's y is from the line's own baseline (firstBaseline 0, line n at n × lineHeight)
    const dy = spot.baseline - (s.line ?? 0) * lineHeight
    let minX = Infinity
    let minY = Infinity
    let maxX = -Infinity
    let maxY = -Infinity
    for (let i = 0; i + 2 < s.points.length; i += 3) {
      const px = s.points[i] + spot.x
      const py = s.points[i + 1] + dy
      if (px < minX) minX = px
      if (px > maxX) maxX = px
      if (py < minY) minY = py
      if (py > maxY) maxY = py
    }
    if (!Number.isFinite(minX)) continue
    const pts: number[] = []
    for (let i = 0; i + 2 < s.points.length; i += 3) pts.push(+(s.points[i] + spot.x - minX).toFixed(2), +(s.points[i + 1] + dy - minY).toFixed(2), s.points[i + 2])
    const o = {
      id: newId(),
      ownerId: `${doc.id}:${spot.page.id}`,
      type: 'stroke',
      x: minX,
      y: minY,
      width: Math.max(0.5, maxX - minX),
      height: Math.max(0.5, maxY - minY),
      rotation: 0,
      z: (z += 1e-9),
      locked: false,
      groupId,
      data: { tool: req.tool ?? 'ballpoint', color: s.color, size: s.size, opacity: 1, points: pts, pressure: false },
      createdAt: now,
      updatedAt: now,
    } as unknown as CanvasObject
    const list = byPage.get(spot.page.id) ?? []
    list.push(o)
    byPage.set(spot.page.id, list)
  }
  // letters not written yet: in the plain font, where they belong, grouped with the ink
  // (Swift: LiveInkView.plain draws the same box while typing)
  for (const t of r.texts ?? []) {
    const spot = lineSpot[t.line] ?? lineSpot[lineSpot.length - 1]
    if (!spot) continue
    const dy = spot.baseline - t.line * lineHeight
    const fontSize = t.size * 0.92
    const o = {
      id: newId(),
      ownerId: `${doc.id}:${spot.page.id}`,
      type: 'text',
      // a text box keeps 4 around its text and its first baseline one letter size below that
      x: t.x + spot.x - 4,
      y: t.y + dy - fontSize * 1.005 - 4,
      width: Math.max(fontSize, t.width + fontSize * 0.3) + 8,
      height: fontSize * 1.3 + 8,
      rotation: 0,
      z: (z += 1e-9),
      locked: false,
      groupId,
      data: { variant: 'text', text: t.text, fontSize, color: t.color },
      createdAt: now,
      updatedAt: now,
    } as unknown as CanvasObject
    const list = byPage.get(spot.page.id) ?? []
    list.push(o)
    byPage.set(spot.page.id, list)
  }
  if (req.typed) rememberWords(byPage.get(req.pageId) ?? [], req.typed)
  if (req.layer) for (const list of byPage.values()) for (const o of list) (o.data as unknown as { layer?: string }).layer = req.layer
  // all of it or nothing: never both the old and the new, never neither
  await db.transaction('rw', db.documents, db.canvasObjects, async () => {
    if (newPages.length) {
      const cur = (await db.documents.get(doc.id)) ?? fresh
      const pages = [...cur.pages]
      const i = pages.findIndex((p) => p.id === req.pageId)
      pages.splice(i + 1, 0, ...newPages)
      await db.documents.update(doc.id, { pages, updatedAt: now })
    }
    for (const list of byPage.values()) await db.canvasObjects.bulkPut(list)
    if (byPage.size && req.replaceIds?.length) await db.canvasObjects.bulkDelete(req.replaceIds)
  })
  return { byPage, newPages, missing: r.missing, groupId }
}
