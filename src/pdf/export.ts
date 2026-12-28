import { inkOf } from '../db/boardDoc'
import { cornellLines } from '../canvas/cornell'
import {
  PDFDocument,
  PDFPage,
  type PDFOperator,
  closePath,
  concatTransformationMatrix,
  drawObject,
  fill,
  lineTo,
  appendBezierCurve,
  moveTo,
  popGraphicsState,
  pushGraphicsState,
  setFillingRgbColor,
  setGraphicsState,
  setLineCap,
  setLineJoin,
  setLineWidth,
  setDashPattern,
  setStrokingRgbColor,
  stroke,
  LineCapStyle,
  LineJoinStyle,
} from 'pdf-lib'
import { ProtectedPdf, loadPdf } from './loadPdf'
import { createElement } from 'react'
import { createRoot } from 'react-dom/client'
import { Layer, Stage, Image as KImage, Rect } from 'react-konva'
import type Konva from 'konva'
import { db } from '../db/db'
import type { CanvasObject, DocPage, OrbitDocument } from '../db/types'
import { strokeOutline } from '../canvas/ink'
import { bezierThrough, isCurve } from '../canvas/underline'
import { CanvasDataContext, ViewScaleContext, type CanvasData } from '../canvas/context'
import { ObjectNode, TemplateLines } from '../canvas/nodes'
import { objectBounds, unionRects } from '../canvas/geometry'
import { invertRgb, renderPage } from './pdf'
import { loadWashi } from '../canvas/washi'
import { covers, isTape, needsPicture, withTapes, type TapeMode, withPictures } from './tapes'

/** Object types drawn as true vectors in the standard export. Everything else is embedded as a high-res image. */
const VECTOR_TYPES = new Set<CanvasObject['type']>(['stroke', 'shape', 'image'])

export interface ExportOptions {
  mode: 'vector' | 'flatten'
  /** include handwriting, shapes, text… (default true) */
  annotations?: boolean
  /** include the PDF page / paper template (default true); off = annotations on plain white */
  background?: boolean
  onProgress?: (done: number, total: number) => void
  signal?: { cancelled: boolean }
  /** iPad: only the annotations (and paper pages) — the app lays them over the original PDF pages itself,
   * page by page from the file on disk, so a very large PDF never has to fit in memory here */
  overlay?: boolean
  /** Invert colours as on screen (dark pages, light ink; pictures keep their colours) — pages are drawn as
   * pictures then, since a PDF's own drawing can't be inverted */
  invert?: boolean
  /** tapes as they are (default), all covered or all removed; only the file, never the notebook */
  tapes?: TapeMode
  /** washi pictures drawn sharp for this file, by item id (PNG, base64): used instead of the saved ones */
  tapePictures?: Record<string, string>
  /** filled in: the pages that became one picture (their original page must not go into the file) */
  pictured?: Set<string>
}

const RASTER_SCALE = 3 // ~216 dpi for text/widgets
const FLATTEN_SCALE = 200 / 72

function rgb(hex: string): [number, number, number] {
  const m = /^#?([0-9a-f]{6})$/i.exec(hex.trim())
  if (!m) return [0, 0, 0]
  const n = parseInt(m[1], 16)
  return [((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255]
}

/**
 * Matrix mapping display coordinates (top-left origin, y down, page rotation applied —
 * the space annotations are stored in) to the page's PDF user space.
 */
export function displayToUserMatrix(page: PDFPage): [number, number, number, number, number, number] {
  const box = page.getCropBox()
  const { x: x0, y: y0, width: W, height: H } = box
  const r = ((page.getRotation().angle % 360) + 360) % 360
  switch (r) {
    case 90:
      return [0, 1, 1, 0, x0, y0]
    case 180:
      return [-1, 0, 0, 1, x0 + W, y0]
    case 270:
      return [0, -1, -1, 0, x0 + W, y0 + H]
    default:
      return [1, 0, 0, -1, x0, y0 + H]
  }
}

/** Translate + rotate (degrees, clockwise in y-down space) for an object's local frame. */
function objectMatrix(o: CanvasObject): [number, number, number, number, number, number] {
  const r = (o.rotation * Math.PI) / 180
  const c = Math.cos(r)
  const s = Math.sin(r)
  return [c, s, -s, c, o.x, o.y]
}

/** Quadratic-smoothed outline (same curve as the on-screen SVG path) as PDF operators. */
function outlineOps(pts: number[][]): PDFOperator[] {
  const ops: PDFOperator[] = []
  if (pts.length < 3) return ops
  const mid = (a: number[], b: number[]) => [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2]
  const quad = (s: number[], q: number[], e: number[]) =>
    appendBezierCurve(s[0] + (2 / 3) * (q[0] - s[0]), s[1] + (2 / 3) * (q[1] - s[1]), e[0] + (2 / 3) * (q[0] - e[0]), e[1] + (2 / 3) * (q[1] - e[1]), e[0], e[1])
  ops.push(moveTo(pts[0][0], pts[0][1]))
  let cur = pts[0]
  let end = mid(pts[1], pts[2])
  ops.push(quad(cur, pts[1], end))
  cur = end
  for (let i = 2; i < pts.length - 1; i++) {
    end = mid(pts[i], pts[i + 1])
    ops.push(quad(cur, pts[i], end))
    cur = end
  }
  ops.push(closePath(), fill())
  return ops
}

function roundRectOps(w: number, h: number, radius: number): PDFOperator[] {
  const r = Math.max(0, Math.min(radius, w / 2, h / 2))
  if (!r) return [moveTo(0, 0), lineTo(w, 0), lineTo(w, h), lineTo(0, h), closePath()]
  const k = 0.5522847498 * r
  return [
    moveTo(r, 0),
    lineTo(w - r, 0),
    appendBezierCurve(w - r + k, 0, w, r - k, w, r),
    lineTo(w, h - r),
    appendBezierCurve(w, h - r + k, w - r + k, h, w - r, h),
    lineTo(r, h),
    appendBezierCurve(r - k, h, 0, h - r + k, 0, h - r),
    lineTo(0, r),
    appendBezierCurve(0, r - k, r - k, 0, r, 0),
    closePath(),
  ]
}

function ellipseOps(cx: number, cy: number, rx: number, ry: number): PDFOperator[] {
  const k = 0.5522847498
  return [
    moveTo(cx + rx, cy),
    appendBezierCurve(cx + rx, cy + ry * k, cx + rx * k, cy + ry, cx, cy + ry),
    appendBezierCurve(cx - rx * k, cy + ry, cx - rx, cy + ry * k, cx - rx, cy),
    appendBezierCurve(cx - rx, cy - ry * k, cx - rx * k, cy - ry, cx, cy - ry),
    appendBezierCurve(cx + rx * k, cy - ry, cx + rx, cy - ry * k, cx + rx, cy),
    closePath(),
  ]
}

const gsCache = new WeakMap<PDFPage, Map<number, string>>()
function pushAll<T>(to: T[], items: T[]) {
  for (const x of items) to.push(x)
}

function opacityState(pdf: PDFDocument, page: PDFPage, alpha: number) {
  if (!Number.isFinite(alpha)) alpha = 1 // (an item without an opacity wrote /ca NaN — a broken PDF)
  const a = Math.round(alpha * 100) / 100
  let m = gsCache.get(page)
  if (!m) gsCache.set(page, (m = new Map()))
  let name = m.get(a)
  if (!name) {
    const dict = pdf.context.obj({ Type: 'ExtGState', ca: a, CA: a })
    name = page.node.newExtGState('OrbitGS', dict).asString().slice(1)
    m.set(a, name)
  }
  return setGraphicsState(name)
}

async function imageObjectOps(pdf: PDFDocument, page: PDFPage, o: Extract<CanvasObject, { type: 'image' }>): Promise<PDFOperator[]> {
  const f = await db.files.get(o.data.fileId)
  if (!f) return []
  let bytes = new Uint8Array(await f.blob.arrayBuffer())
  let img
  const crop = o.data.crop
  const clip = o.data.clip && o.data.clip.length >= 6 ? o.data.clip : undefined
  if (crop) {
    // Embed only the visible (cropped) part; a freehand crop becomes a transparent cut-out.
    const bmp = await createImageBitmap(f.blob)
    const c = document.createElement('canvas')
    c.width = Math.max(1, Math.round(crop.width))
    c.height = Math.max(1, Math.round(crop.height))
    const ctx = c.getContext('2d')!
    if (clip) {
      const kx = c.width / crop.width
      const ky = c.height / crop.height
      ctx.beginPath()
      for (let i = 0; i < clip.length; i += 2) {
        const x = (clip[i] - crop.x) * kx
        const y = (clip[i + 1] - crop.y) * ky
        if (i === 0) ctx.moveTo(x, y)
        else ctx.lineTo(x, y)
      }
      ctx.closePath()
      ctx.clip()
    }
    ctx.drawImage(bmp, crop.x, crop.y, crop.width, crop.height, 0, 0, c.width, c.height)
    const jpg = f.type === 'image/jpeg' && !clip
    const blob = await new Promise<Blob>((res) => c.toBlob((b) => res(b!), jpg ? 'image/jpeg' : 'image/png', 0.92))
    bytes = new Uint8Array(await blob.arrayBuffer())
    img = jpg ? await pdf.embedJpg(bytes) : await pdf.embedPng(bytes)
  } else if (f.type === 'image/jpeg') img = await pdf.embedJpg(bytes)
  else if (f.type === 'image/png') img = await pdf.embedPng(bytes)
  else {
    // Convert other formats (webp, heic, gif, svg) through a canvas.
    const bmp = await createImageBitmap(f.blob)
    const c = document.createElement('canvas')
    c.width = bmp.width
    c.height = bmp.height
    c.getContext('2d')!.drawImage(bmp, 0, 0)
    const blob = await new Promise<Blob>((res) => c.toBlob((b) => res(b!), 'image/png'))
    bytes = new Uint8Array(await blob.arrayBuffer())
    img = await pdf.embedPng(bytes)
  }
  const name = page.node.newXObject('OrbitImg', img.ref).asString().slice(1)
  // unit square (y up) → object box in y-down local space
  const alpha = (o.data.opacity ?? 1) < 1 ? [opacityState(pdf, page, o.data.opacity!)] : []
  return [pushGraphicsState(), ...alpha, concatTransformationMatrix(o.width, 0, 0, -o.height, 0, o.height), drawObject(name), popGraphicsState()]
}

/** washi tape: the picture of it the iPad saved with it (pattern, edges, stickers), or its base colour */
async function washiOps(pdf: PDFDocument, page: PDFPage, o: CanvasObject): Promise<PDFOperator[]> {
  if (o.type !== 'shape') return []
  const d = o.data as unknown as { preview?: string; base?: string; opacity?: number; revealed?: boolean }
  if (d.revealed) return [] // peeked, like study tape: what's under it shows
  const alpha = (d.opacity ?? 1) < 1 ? [opacityState(pdf, page, d.opacity!)] : []
  if (d.preview) {
    try {
      const bytes = Uint8Array.from(atob(d.preview), (c) => c.charCodeAt(0))
      const img = await pdf.embedPng(bytes)
      const name = page.node.newXObject('OrbitTape', img.ref).asString().slice(1)
      return [pushGraphicsState(), ...alpha, concatTransformationMatrix(o.width, 0, 0, -o.height, 0, o.height), drawObject(name), popGraphicsState()]
    } catch {
      /* falls through to the plain colour */
    }
  }
  const [r, g, b] = rgb(d.base || '#f9c6d6')
  const out: PDFOperator[] = [...alpha, setFillingRgbColor(r, g, b)]
  pushAll(out, roundRectOps(o.width, o.height, 1))
  out.push(fill())
  return out
}

function vectorOps(pdf: PDFDocument, page: PDFPage, o: CanvasObject): PDFOperator[] {
  if (o.type === 'stroke') {
    const pts = o.data.points.length === 3 ? [...o.data.points, o.data.points[0] + 0.1, o.data.points[1] + 0.1, o.data.points[2]] : o.data.points
    const outline = strokeOutline(pts, o.data, true)
    const [r, g, b] = rgb(o.data.color)
    // pencil grain can't be drawn as PDF vectors: a soft graphite grey instead
    const op = o.data.tool === 'pencil' ? Math.min(o.data.opacity ?? 1, 0.8) : o.data.opacity
    const out: PDFOperator[] = [opacityState(pdf, page, op), setFillingRgbColor(r, g, b)]
    pushAll(out, outlineOps(outline))
    return out
  }
  if (o.type === 'shape') {
    const d = o.data
    const ops: PDFOperator[] = [setLineWidth(d.strokeWidth), setLineCap(LineCapStyle.Round), setLineJoin(LineJoinStyle.Round)]
    if ((d.opacity ?? 1) < 1) ops.push(opacityState(pdf, page, d.opacity!))
    const gap = d.dashScale ?? 1
    if (d.dotted) ops.push(setDashPattern([0, d.strokeWidth * 2 * gap], 0))
    else if (d.dash) ops.push(setDashPattern([d.strokeWidth * 3 * gap, d.strokeWidth * 2.2 * gap], 0))
    const [sr, sg, sb] = rgb(d.stroke || '#000000')
    ops.push(setStrokingRgbColor(sr, sg, sb))
    if (d.kind === 'polygon') {
      const p = d.points ?? []
      const path: PDFOperator[] = []
      for (let i = 0; i < p.length; i += 2) path.push(i ? lineTo(p[i], p[i + 1]) : moveTo(p[i], p[i + 1]))
      path.push(closePath())
      if (d.fill) {
        const [fr, fg, fb] = rgb(d.fill)
        {
          ops.push(setFillingRgbColor(fr, fg, fb))
          pushAll(ops, path)
          ops.push(fill())
        }
      }
      if (d.stroke) {
        pushAll(ops, path)
        ops.push(stroke())
      }
      return ops
    }
    if (d.kind === 'tape') {
      // study tape: printed covering (an opened one leaves nothing)
      if (d.revealed) return []
      const [fr, fg, fb] = rgb(d.fill || d.stroke || '#ff9f0a')
      const out: PDFOperator[] = [setFillingRgbColor(fr, fg, fb)]
      pushAll(out, roundRectOps(o.width, o.height, 4))
      out.push(fill())
      return out
    }
    if (d.kind === 'rect' || d.kind === 'ellipse') {
      const path = d.kind === 'rect' ? roundRectOps(o.width, o.height, d.radius ?? 6) : ellipseOps(o.width / 2, o.height / 2, o.width / 2, o.height / 2)
      if (d.fill) {
        const [fr, fg, fb] = rgb(d.fill)
        {
          ops.push(setFillingRgbColor(fr, fg, fb))
          pushAll(ops, path)
          ops.push(fill())
        }
      }
      if (d.stroke) {
        pushAll(ops, path)
        ops.push(stroke())
      }
      return ops
    }
    const p = d.points ?? [0, 0, o.width, o.height]
    // every point of the line (an underline's wave or bracket has many), curved where it is a curve
    ops.push(moveTo(p[0], p[1]))
    if (d.kind === 'line' && isCurve(p, d.curve)) {
      const c = bezierThrough(p)
      for (let i = 0; i < c.length; i += 6) ops.push(appendBezierCurve(c[i], c[i + 1], c[i + 2], c[i + 3], c[i + 4], c[i + 5]))
    } else for (let i = 2; i + 1 < p.length; i += 2) ops.push(lineTo(p[i], p[i + 1]))
    ops.push(stroke())
    if (d.kind === 'arrow') {
      const ang = Math.atan2(p[3] - p[1], p[2] - p[0])
      const len = 8 + d.strokeWidth * 2
      const w = len / 2
      const bx = p[2] - Math.cos(ang) * len
      const by = p[3] - Math.sin(ang) * len
      ops.push(
        setFillingRgbColor(sr, sg, sb),
        moveTo(p[2], p[3]),
        lineTo(bx + Math.sin(ang) * w, by - Math.cos(ang) * w),
        lineTo(bx - Math.sin(ang) * w, by + Math.cos(ang) * w),
        closePath(),
        fill(),
      )
    }
    return ops
  }
  return []
}

/* ------------------------- Offscreen Konva render ------------------------- */

/**
 * Render a set of objects (and optionally the page background) with the same
 * components the editor uses, in a hidden Konva stage. Returns a canvas.
 */
async function renderOffscreen(opts: {
  data: CanvasData
  objects: CanvasObject[]
  region: { x: number; y: number; width: number; height: number }
  scale: number
  background?: HTMLCanvasElement | null
  template?: { template: string; w: number; h: number; paper: string; dark: boolean }
}): Promise<HTMLCanvasElement> {
  const host = document.createElement('div')
  host.style.cssText = 'position:fixed;left:-100000px;top:0;pointer-events:none;'
  document.body.appendChild(host)
  const root = createRoot(host)
  let stage: Konva.Stage | null = null
  const { region } = opts
  await loadWashi(opts.objects)
  const sorted = [...opts.objects].sort((a, b) => a.z - b.z)
  root.render(
    createElement(
      CanvasDataContext.Provider,
      { value: { ...opts.data, interactive: false } },
      createElement(
        ViewScaleContext.Provider,
        { value: opts.scale },
        createElement(
          Stage,
          { width: region.width, height: region.height, ref: (s: Konva.Stage | null) => { stage = s } },
          createElement(
            Layer,
            { x: -region.x, y: -region.y },
            opts.template && createElement(Rect, { width: opts.template.w, height: opts.template.h, fill: opts.template.paper }),
            opts.template && createElement(TemplateLines, { w: opts.template.w, h: opts.template.h, template: opts.template.template, dark: opts.template.dark }),
            opts.background && createElement(KImage, { image: opts.background, width: region.width, height: region.height }),
            ...sorted.map((o) => createElement(ObjectNode, { key: o.id, o, draggable: false, listening: false, editing: false })),
          ),
        ),
      ),
    ),
  )
  // Let images, fonts and nested PDF bitmaps load.
  await new Promise((r) => setTimeout(r, 120))
  await document.fonts?.ready
  await new Promise((r) => setTimeout(r, 380))
  const st = stage as Konva.Stage | null
  if (!st) {
    root.unmount()
    host.remove()
    throw new Error('Offscreen render failed')
  }
  st.draw()
  const canvas = st.toCanvas({ pixelRatio: opts.scale })
  root.unmount()
  host.remove()
  return canvas
}

const canvasToBytes = (c: HTMLCanvasElement, type: 'image/png' | 'image/jpeg', q = 0.9) =>
  new Promise<Uint8Array>((res, rej) =>
    c.toBlob(
      (b) => (b ? b.arrayBuffer().then((a) => res(new Uint8Array(a))) : rej(new Error('encode failed'))),
      type,
      q,
    ),
  )

/* ---------------------------------- Export -------------------------------- */

function ownObjects(all: CanvasObject[], doc: OrbitDocument, p: DocPage) {
  const owner = `${doc.id}:${p.id}`
  // comments are notes for you, not part of the page
  return all.filter((o) => o.ownerId === owner && o.type !== 'connector' && o.type !== 'comment')
}

/** what of a page's items goes into the file. Covered tapes go in even without the writing: a practice sheet never shows an answer */
function pageObjects(all: CanvasObject[], doc: OrbitDocument, p: DocPage, annotations: boolean, tapes: TapeMode = 'as') {
  const objs = ownObjects(all, doc, p)
  return withTapes(annotations ? objs : tapes === 'covered' ? objs.filter(isTape) : [], tapes, doc.layers)
}

const PAPER_FILL: Record<string, string> = { white: '#ffffff', cream: '#fbf6e9', dark: '#1c1d21', transparent: '#ffffff' }

export async function exportDocumentPdf(doc: OrbitDocument, data: CanvasData, opts: ExportOptions): Promise<Uint8Array> {
  try {
    return await exportPdf(doc, data, opts)
  } catch (e) {
    // a PDF locked against changes: its pages as pictures, with the writing on them
    if (!(e instanceof ProtectedPdf)) throw e
    return exportPdf(doc, data, { ...opts, mode: 'flatten' })
  }
}

async function exportPdf(doc: OrbitDocument, data: CanvasData, opts: ExportOptions): Promise<Uint8Array> {
  // hidden layers stay out of the export
  const hiddenLayers = new Set((doc.layers ?? []).filter((l) => l.hidden).map((l) => l.id))
  const shown = (await inkOf(doc)).filter((o) => !hiddenLayers.has(String((o.data as { layer?: string } | undefined)?.layer ?? '')))
  const all = withPictures(shown, opts.tapePictures)
  const total = doc.pages.length
  const withAnn = opts.annotations !== false
  const withBg = opts.background !== false
  const check = () => {
    if (opts.signal?.cancelled) throw new Error('Export cancelled')
  }

  const tapes = opts.tapes ?? 'as'
  const pictured = opts.pictured ?? new Set<string>()
  for (const p of doc.pages) if (needsPicture(ownObjects(all, doc, p), tapes)) pictured.add(p.id)
  // (a file built from the original PDF still holds the pages taken out of it, words and all: every page a picture then)
  const original = !opts.overlay && withBg && doc.pages.some((p) => p.source.kind === 'pdf')
  if (opts.mode === 'flatten' || opts.invert || (pictured.size && original)) {
    const out = await PDFDocument.create()
    for (let i = 0; i < doc.pages.length; i++) {
      check()
      const p = doc.pages[i]
      const canvas = await renderPageImage(doc, p, data, FLATTEN_SCALE, { annotations: withAnn, background: withBg, invert: opts.invert, tapes }, all)
      const jpg = await out.embedJpg(await canvasToBytes(canvas, 'image/jpeg', 0.88))
      const page = out.addPage([p.width, p.height])
      page.drawImage(jpg, { x: 0, y: 0, width: p.width, height: p.height })
      opts.onProgress?.(i + 1, total)
    }
    out.setTitle(doc.title)
    out.setProducer('Samut')
    return out.save()
  }

  // Standard export: original page content untouched + annotations drawn on top.
  let pdf: PDFDocument
  let originals: PDFPage[] = []
  if (doc.fileId && withBg && !opts.overlay) {
    const f = await db.files.get(doc.fileId)
    if (!f) throw new Error('The original PDF is missing from local storage.')
    pdf = await loadPdf(f.blob)
    originals = pdf.getPages()
  } else pdf = await PDFDocument.create()

  // Build the final page order, keeping the original page objects (links/forms stay intact when unchanged).
  // Pages pasted from other PDFs, and repeated copies of a page, are copied in.
  const finalPages: PDFPage[] = []
  const used = new Set<PDFPage>()
  const foreign = new Map<string, PDFDocument>()
  for (const p of doc.pages) {
    if (!withBg || pictured.has(p.id) || (opts.overlay && p.source.kind === 'pdf')) {
      // annotations only: a plain page of the same size (overlay: see-through, laid over the original)
      finalPages.push(pdf.addPage([p.width, p.height]))
      continue
    }
    if (p.source.kind === 'pdf') {
      const fid = p.source.fileId ?? doc.fileId
      if (fid && fid !== doc.fileId) {
        let src = foreign.get(fid)
        if (!src) {
          const f = await db.files.get(fid)
          if (!f) throw new Error('A pasted page’s original PDF is missing from local storage.')
          src = await loadPdf(f.blob)
          foreign.set(fid, src)
        }
        if (!src.getPages()[p.source.index]) throw new Error(`Page ${p.source.index + 1} is missing from a pasted page’s PDF.`)
        const [cp] = await pdf.copyPages(src, [p.source.index])
        finalPages.push(cp)
        continue
      }
      const orig = originals[p.source.index]
      if (!orig) throw new Error(`Page ${p.source.index + 1} is missing from the original PDF.`)
      if (used.has(orig)) {
        const [cp] = await pdf.copyPages(pdf, [p.source.index])
        finalPages.push(cp)
      } else {
        used.add(orig)
        finalPages.push(orig)
      }
    } else {
      const np = pdf.addPage([p.width, p.height])
      // draw template paper & lines as vectors
      const [r, g, b] = rgb(PAPER_FILL[doc.paper])
      const ops: PDFOperator[] = [pushGraphicsState(), concatTransformationMatrix(...displayToUserMatrix(np)), setFillingRgbColor(r, g, b), moveTo(0, 0), lineTo(p.width, 0), lineTo(p.width, p.height), lineTo(0, p.height), closePath(), fill()]
      const [lr, lg, lb] = doc.paper === 'dark' ? [0.35, 0.35, 0.38] : [0.75, 0.8, 0.88]
      ops.push(setStrokingRgbColor(lr, lg, lb), setLineWidth(0.6), setFillingRgbColor(lr, lg, lb))
      if (p.source.template === 'lined') for (let y = 72; y < p.height - 24; y += 24) ops.push(moveTo(36, y), lineTo(p.width - 36, y), stroke())
      if (p.source.template === 'grid') {
        for (let y = 24; y < p.height; y += 24) ops.push(moveTo(0, y), lineTo(p.width, y), stroke())
        for (let x = 24; x < p.width; x += 24) ops.push(moveTo(x, 0), lineTo(x, p.height), stroke())
      }
      if (p.source.template === 'dotted') for (let x = 24; x < p.width; x += 24) for (let y = 24; y < p.height; y += 24) ops.push(...ellipseOps(x, y, 0.9, 0.9), fill())
      if (p.source.template === 'cornell') {
        const c = cornellLines(p.width, p.height)
        for (const [x1, y1, x2, y2] of c.rules) ops.push(moveTo(x1, y1), lineTo(x2, y2), stroke())
        ops.push(setLineWidth(1.1))
        for (const [x1, y1, x2, y2] of c.frame) ops.push(moveTo(x1, y1), lineTo(x2, y2), stroke())
      }
      ops.push(popGraphicsState())
      for (let k = 0; k < ops.length; k += 4000) np.pushOperators(...ops.slice(k, k + 4000))
      finalPages.push(np)
    }
  }
  // Re-order the page tree only when needed.
  const current = pdf.getPages()
  const same = current.length === finalPages.length && current.every((p, i) => p === finalPages[i])
  if (!same) {
    for (let i = current.length - 1; i >= 0; i--) pdf.removePage(i)
    finalPages.forEach((p, i) => pdf.insertPage(i, p))
  }

  for (let i = 0; i < doc.pages.length; i++) {
    check()
    const p = doc.pages[i]
    const page = finalPages[i]
    if (pictured.has(p.id)) {
      const canvas = await renderPageImage(doc, p, data, FLATTEN_SCALE, { annotations: withAnn, background: withBg, tapes }, all)
      page.drawImage(await pdf.embedJpg(await canvasToBytes(canvas, 'image/jpeg', 0.88)), { x: 0, y: 0, width: p.width, height: p.height })
      opts.onProgress?.(i + 1, total)
      continue
    }
    const objs = [...pageObjects(all, doc, p, withAnn, tapes)].sort((a, b) => a.z - b.z)
    if (!objs.length) {
      opts.onProgress?.(i + 1, total)
      continue
    }
    const ops: PDFOperator[] = [pushGraphicsState(), concatTransformationMatrix(...displayToUserMatrix(page))]
    // Vector objects in z-order; raster objects are composited on top as one image
    // (but before a tape laid over them: typed answers stood on top of it)
    let raster: CanvasObject[] = []
    const drawRaster = async () => {
      if (!raster.length) return
      const region = unionRects(raster.map(objectBounds))!
      const pad = 4
      const r = { x: Math.floor(region.x - pad), y: Math.floor(region.y - pad), width: Math.ceil(region.width + pad * 2), height: Math.ceil(region.height + pad * 2) }
      const canvas = await renderOffscreen({ data, objects: raster, region: r, scale: RASTER_SCALE })
      const png = await pdf.embedPng(await canvasToBytes(canvas, 'image/png'))
      const name = page.node.newXObject('OrbitRaster', png.ref).asString().slice(1)
      ops.push(pushGraphicsState(), concatTransformationMatrix(r.width, 0, 0, -r.height, r.x, r.y + r.height), drawObject(name), popGraphicsState())
      raster = []
    }
    for (const o of objs) {
      if (!VECTOR_TYPES.has(o.type)) {
        raster.push(o)
        continue
      }
      if (covers(o)) await drawRaster()
      ops.push(pushGraphicsState(), concatTransformationMatrix(...objectMatrix(o)))
      // (pushAll, not push(...x): a long stroke has tens of thousands of drawing steps — spreading them overflowed
      // the stack: "Maximum call stack size exceeded")
      if (o.type === 'image') pushAll(ops, await imageObjectOps(pdf, page, o))
      else if (o.type === 'shape' && o.data.kind === 'washi') pushAll(ops, await washiOps(pdf, page, o))
      else pushAll(ops, vectorOps(pdf, page, o))
      ops.push(popGraphicsState())
    }
    await drawRaster()
    ops.push(popGraphicsState())
    // in chunks: pdf-lib spreads them again inside, and one page can hold hundreds of thousands of steps
    for (let k = 0; k < ops.length; k += 4000) page.pushOperators(...ops.slice(k, k + 4000))
    opts.onProgress?.(i + 1, total)
  }
  // exporting only some pages: copy them into a fresh file so unused pages don't add to its size
  if (originals.length && pdf.getPageCount() < originals.length) {
    const out = await PDFDocument.create()
    const copied = await out.copyPages(pdf, pdf.getPageIndices())
    copied.forEach((pg) => out.addPage(pg))
    out.setTitle(doc.title)
    out.setProducer('Samut')
    return out.save()
  }
  pdf.setTitle(doc.title)
  pdf.setProducer('Samut')
  return pdf.save()
}

/** a colour as it shows with Invert colours on (lightness flipped, hue kept) */
function invertHex(hex: string, on = true): string {
  if (!on) return hex
  const m = /^#?([0-9a-f]{6})$/i.exec((hex || '').trim())
  if (!m) return hex
  const n = parseInt(m[1], 16)
  const [r, g, b] = invertRgb((n >> 16) & 255, (n >> 8) & 255, n & 255)
  return '#' + [r, g, b].map((v) => Math.round(v).toString(16).padStart(2, '0')).join('')
}

/** an item's colours as they show with Invert on (highlighter, pictures, sticky / callout backgrounds keep theirs) */
function invertObject(o: CanvasObject): CanvasObject {
  const d = { ...(o.data as Record<string, unknown>) }
  if (o.type === 'stroke') {
    if (d.tool !== 'highlighter' && typeof d.color === 'string') d.color = invertHex(d.color)
  } else if (o.type === 'text') {
    const v = d.variant ?? 'text'
    if (v !== 'sticky' && v !== 'callout' && !d.fill && typeof d.color === 'string') d.color = invertHex(d.color)
  } else if (o.type === 'shape' || o.type === 'connector') {
    if (typeof d.stroke === 'string') d.stroke = invertHex(d.stroke)
    if (typeof d.fill === 'string' && d.fill && d.kind !== 'tape') d.fill = invertHex(d.fill)
  } else return o
  return { ...o, data: d as unknown as typeof o.data } as CanvasObject
}

/** One page as an image (for flattened PDFs, PNG export and presenting). */
export async function renderPageImage(
  doc: OrbitDocument,
  p: DocPage,
  data: CanvasData,
  scale: number,
  opts: { annotations?: boolean; background?: boolean; invert?: boolean; tapes?: TapeMode; tapePictures?: Record<string, string> } = {},
  all?: CanvasObject[],
): Promise<HTMLCanvasElement> {
  const withAnn = opts.annotations !== false
  const withBg = opts.background !== false
  const inv = !!opts.invert
  // hidden layers stay out of pictures and Present too
  const hidden = new Set((doc.layers ?? []).filter((l) => l.hidden).map((l) => l.id))
  const stored = all ?? ((await db.canvasObjects.where('ownerId').equals(`${doc.id}:${p.id}`).toArray()) as CanvasObject[]).filter((o) => !hidden.has(String((o.data as { layer?: string } | undefined)?.layer ?? '')))
  let objs = pageObjects(withPictures(stored, opts.tapePictures), doc, p, withAnn, opts.tapes)
  if (inv) objs = objs.map(invertObject)
  const fid = p.source.kind === 'pdf' ? (p.source.fileId ?? doc.fileId) : undefined
  const bg = withBg && p.source.kind === 'pdf' && fid ? await renderPage(fid, p.source.index, scale, inv) : null
  return renderOffscreen({
    data,
    objects: objs,
    region: { x: 0, y: 0, width: p.width, height: p.height },
    scale,
    background: bg,
    template:
      p.source.kind === 'template' || !withBg
        ? {
            template: withBg && p.source.kind === 'template' ? p.source.template : 'blank',
            w: p.width,
            h: p.height,
            paper: invertHex(withBg ? PAPER_FILL[doc.paper] : '#ffffff', inv),
            dark: inv ? !(withBg && doc.paper === 'dark') : withBg && doc.paper === 'dark',
          }
        : undefined,
  })
}

export { canvasToBytes }
