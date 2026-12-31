import { oldPromises } from '../lib/polyfills'
import workerUrl from 'pdfjs-dist/legacy/build/pdf.worker.min.mjs?url'
import oldWorkerUrl from './oldWorker?worker&url'
import type { PDFDocumentProxy, PDFPageProxy } from 'pdfjs-dist'
import { db } from '../db/db'
import { disableNativePdf, nativePdfAvailable, renderNativePage } from './nativePdf'
import { minOf, maxOf } from '../lib/arr'

// The legacy build includes polyfills needed by older iPad Safari versions.
type PdfLib = typeof import('pdfjs-dist/legacy/build/pdf.mjs')
let libP: Promise<PdfLib> | null = null
/** pdf.js itself (~500 kB): loaded the first time a PDF is needed, not while Orbit starts */
export function pdfLib(): Promise<PdfLib> {
  libP ??= import('pdfjs-dist/legacy/build/pdf.mjs').then((m) => {
    m.GlobalWorkerOptions.workerSrc = oldPromises ? oldWorkerUrl : workerUrl
    return m
  })
  libP.catch(() => (libP = null))
  return libP
}

export type { PDFDocumentProxy, PDFPageProxy }

export const MAX_PDF_BYTES = 500 * 1024 * 1024

/**
 * Feeds pdf.js byte ranges straight from a Blob (IndexedDB-backed or a picked File).
 * Only the parts pdf.js actually needs are read, so big planners are never fully
 * loaded into memory just to view a page.
 */
function blobRangeTransport(pdfjs: PdfLib, blob: Blob, initial: Uint8Array) {
  class BlobRangeTransport extends pdfjs.PDFDataRangeTransport {
    override requestDataRange(begin: number, end: number) {
      blob
        .slice(begin, end)
        .arrayBuffer()
        .then((buf) => this.onDataRange(begin, new Uint8Array(buf)))
        .catch(() => this.abort())
    }
  }
  return new BlobRangeTransport(blob.size, initial)
}

export class PdfError extends Error {
  code: 'not-pdf' | 'too-large' | 'encrypted' | 'corrupt' | 'empty' | 'unknown'
  constructor(code: PdfError['code'], message: string) {
    super(message)
    this.code = code
  }
}

export async function openPdfBlob(blob: Blob): Promise<PDFDocumentProxy> {
  if (blob.size > MAX_PDF_BYTES) throw new PdfError('too-large', 'This PDF is larger than 500 MB.')
  if (blob.size < 64) throw new PdfError('empty', 'This file is empty or truncated.')
  const head = new Uint8Array(await blob.slice(0, 1024).arrayBuffer())
  const headStr = String.fromCharCode(...head)
  if (!headStr.includes('%PDF-')) throw new PdfError('not-pdf', 'This file is not a PDF.')
  const initial = new Uint8Array(await blob.slice(0, Math.min(blob.size, 256 * 1024)).arrayBuffer())
  const pdfjs = await pdfLib()
  const range = blobRangeTransport(pdfjs, blob, initial)
  const task = pdfjs.getDocument({
    range,
    disableAutoFetch: true,
    disableStream: true,
    rangeChunkSize: 256 * 1024,
    enableXfa: false,
  })
  try {
    return await task.promise
  } catch (e) {
    const name = (e as { name?: string })?.name
    if (name === 'PasswordException')
      throw new PdfError('encrypted', 'This PDF is password-protected. Remove the password in another app and import it again.')
    if (name === 'InvalidPDFException') throw new PdfError('corrupt', 'This PDF appears to be damaged and cannot be opened.')
    throw new PdfError('unknown', `Could not open this PDF: ${(e as Error)?.message ?? e}`)
  }
}

/* ----------------------------- Document cache -------------------------- */

const docs = new Map<string, Promise<PDFDocumentProxy>>()
const lru: string[] = []
const MAX_OPEN = 3

/** Open (and cache) the PDF stored under a files-table id. */
export function getPdf(fileId: string): Promise<PDFDocumentProxy> {
  let p = docs.get(fileId)
  if (!p) {
    p = (async () => {
      const f = await db.files.get(fileId)
      if (!f) throw new PdfError('unknown', 'The original PDF file is missing from local storage.')
      return openPdfBlob(f.blob)
    })()
    docs.set(fileId, p)
    p.catch(() => docs.delete(fileId))
  }
  const i = lru.indexOf(fileId)
  if (i >= 0) lru.splice(i, 1)
  lru.push(fileId)
  while (lru.length > MAX_OPEN) {
    const old = lru.shift()!
    const op = docs.get(old)
    docs.delete(old)
    op?.then((d) => d.loadingTask.destroy()).catch(() => {})
    clearRenderCache(old)
  }
  return p
}

/* ------------------------------ Rendering ------------------------------ */

/** Max pixels for a single rendered page (keeps iPad Safari within canvas memory limits). */
const MAX_PAGE_PIXELS = 10_000_000

interface CacheEntry {
  key: string
  fileId: string
  canvas: HTMLCanvasElement
  bytes: number
}
const renderCache = new Map<string, CacheEntry>()
let cacheBytes = 0
const CACHE_LIMIT = 220 * 1024 * 1024

function clearRenderCache(fileId?: string) {
  for (const [k, e] of renderCache) {
    if (!fileId || e.fileId === fileId) {
      renderCache.delete(k)
      cacheBytes -= e.bytes
      e.canvas.width = e.canvas.height = 0 // release memory promptly on Safari
    }
  }
}

function cachePut(e: CacheEntry) {
  renderCache.set(e.key, e)
  cacheBytes += e.bytes
  while (cacheBytes > CACHE_LIMIT && renderCache.size > 1) {
    const [k, old] = renderCache.entries().next().value as [string, CacheEntry]
    renderCache.delete(k)
    cacheBytes -= old.bytes
    old.canvas.width = old.canvas.height = 0
  }
}

/** Quantise render scale so small zoom changes reuse an existing bitmap. */
export function quantizeScale(s: number) {
  const steps = [0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4, 6]
  for (const st of steps) if (s <= st) return st
  return steps[steps.length - 1]
}

let nativeFailures = 0
let active = 0
const queue: Array<() => void> = []
const CONCURRENCY = 2
async function slot<T>(fn: () => Promise<T>): Promise<T> {
  if (active >= CONCURRENCY) await new Promise<void>((r) => queue.push(r))
  active++
  try {
    return await fn()
  } finally {
    active--
    queue.shift()?.()
  }
}

/**
 * Render one PDF page (0-based) to a canvas at `scale` (pixels per PDF point).
 * Returns a cached bitmap when one at this scale already exists.
 */
export async function renderPage(fileId: string, index: number, scale: number, invert = false): Promise<HTMLCanvasElement> {
  if (invert) return renderInverted(fileId, index, scale)
  const key = `${fileId}:${index}:${scale}`
  const hit = renderCache.get(key)
  if (hit) {
    renderCache.delete(key)
    renderCache.set(key, hit)
    return hit.canvas
  }
  // iPad / Android app: the device's own PDF engine (fast, pages kept on disk); pdf.js if it fails
  if (nativePdfAvailable()) {
    try {
      const canvas = await renderNativePage(fileId, index, scale)
      cachePut({ key, fileId, canvas, bytes: canvas.width * canvas.height * 4 })
      return canvas
    } catch (e) {
      if (++nativeFailures >= 3) disableNativePdf()
      console.warn('[orbit] native PDF page failed, using pdf.js', e)
    }
  }
  return slot(async () => {
    const again = renderCache.get(key)
    if (again) return again.canvas
    const pdf = await getPdf(fileId)
    const page = await pdf.getPage(index + 1)
    let vp = page.getViewport({ scale })
    const px = vp.width * vp.height
    if (px > MAX_PAGE_PIXELS) vp = page.getViewport({ scale: scale * Math.sqrt(MAX_PAGE_PIXELS / px) })
    const canvas = document.createElement('canvas')
    canvas.width = Math.max(1, Math.floor(vp.width))
    canvas.height = Math.max(1, Math.floor(vp.height))
    const ctx = canvas.getContext('2d')!
    ctx.fillStyle = '#ffffff'
    ctx.fillRect(0, 0, canvas.width, canvas.height)
    await page.render({ canvas, canvasContext: ctx, viewport: vp, annotationMode: (await pdfLib()).AnnotationMode.ENABLE }).promise
    cachePut({ key, fileId, canvas, bytes: canvas.width * canvas.height * 4 })
    return canvas
  })
}

/**
 * Draw only part of a page (`r`, in page points as displayed) at `scale` pixels per point — the
 * area on screen when zoomed in, so it stays sharp at any zoom without a giant whole-page image.
 * pdf.js draws it from the PDF's own vector content (text, lines, annotations).
 */
export async function renderRegion(fileId: string, index: number, scale: number, r: { x: number; y: number; w: number; h: number }, isLatest?: () => boolean): Promise<HTMLCanvasElement | null> {
  return slot(async () => {
    if (isLatest && !isLatest()) return null // the view moved on while this waited its turn
    const pdf = await getPdf(fileId)
    const page = await pdf.getPage(index + 1)
    const k = Math.min(scale, Math.sqrt(MAX_PAGE_PIXELS / Math.max(1, r.w * r.h)))
    const vp = page.getViewport({ scale: k, offsetX: -r.x * k, offsetY: -r.y * k })
    const canvas = document.createElement('canvas')
    canvas.width = Math.max(1, Math.ceil(r.w * k))
    canvas.height = Math.max(1, Math.ceil(r.h * k))
    const ctx = canvas.getContext('2d')!
    ctx.fillStyle = '#ffffff'
    ctx.fillRect(0, 0, canvas.width, canvas.height)
    await page.render({ canvas, canvasContext: ctx, viewport: vp, annotationMode: (await pdfLib()).AnnotationMode.ENABLE }).promise
    return canvas
  })
}

/** Small cached JPEG thumbnail of a page (stored in IndexedDB). */
export async function pageThumb(documentId: string, pageId: string, fileId: string, index: number): Promise<Blob> {
  const key = `${documentId}:${pageId}`
  const hit = await db.thumbs.get(key)
  if (hit) return hit.blob
  let c: HTMLCanvasElement
  if (nativePdfAvailable()) {
    // a small native drawing, scaled to 220 px wide (no pdf.js needed to read the page size)
    const big = await renderPage(fileId, index, 0.4)
    c = document.createElement('canvas')
    c.width = 220
    c.height = Math.max(1, Math.round((big.height * 220) / big.width))
    c.getContext('2d')!.drawImage(big, 0, 0, c.width, c.height)
  } else {
    const pdf = await getPdf(fileId)
    const page = await pdf.getPage(index + 1)
    const vp1 = page.getViewport({ scale: 1 })
    c = await renderPage(fileId, index, 220 / vp1.width)
  }
  const blob = await new Promise<Blob>((res, rej) => c.toBlob((b) => (b ? res(b) : rej(new Error('thumb'))), 'image/jpeg', 0.8))
  await db.thumbs.put({ key, blob, createdAt: new Date().toISOString() })
  return blob
}

/* -------------------------------- Links -------------------------------- */

export interface PdfLink {
  /** rect in display (rotated, top-left origin) page points */
  x: number
  y: number
  width: number
  height: number
  url?: string
  /** 0-based target page index for internal links */
  pageIndex?: number
}

/** a form field of a PDF page, in display coordinates (the iPad's FormField) */
export interface PdfField {
  name: string
  kind: 'text' | 'check' | 'choice'
  x: number
  y: number
  width: number
  height: number
  options: string[]
  multiline: boolean
}

/** a page's form fields, in reading order */
export async function pageFields(fileId: string, index: number): Promise<PdfField[]> {
  const pdf = await getPdf(fileId)
  const page = await pdf.getPage(index + 1)
  const vp = page.getViewport({ scale: 1 })
  const out: PdfField[] = []
  for (const a of (await page.getAnnotations({ intent: 'display' })) as Array<Record<string, unknown>>) {
    if (a.subtype !== 'Widget' || !Array.isArray(a.rect)) continue
    const [x1, y1, x2, y2] = a.rect as number[]
    const [ax, ay] = vp.convertToViewportPoint(x1, y1) as number[]
    const [bx, by] = vp.convertToViewportPoint(x2, y2) as number[]
    const at = { x: Math.min(ax, bx), y: Math.min(ay, by), width: Math.abs(bx - ax), height: Math.abs(by - ay) }
    if (at.width <= 4 || at.height <= 4) continue
    const name = typeof a.fieldName === 'string' && a.fieldName ? a.fieldName : `field${out.length}`
    const base = { ...at, name, options: [] as string[], multiline: false }
    if (a.fieldType === 'Tx') out.push({ ...base, kind: 'text', multiline: !!a.multiLine })
    else if (a.fieldType === 'Btn' && (a.checkBox || a.radioButton)) out.push({ ...base, kind: 'check', name: a.radioButton ? `${name}#${String(a.buttonValue ?? '')}` : name })
    else if (a.fieldType === 'Ch') out.push({ ...base, kind: 'choice', options: ((a.options as Array<{ displayValue?: string; exportValue?: string }>) ?? []).map((o) => o.displayValue ?? o.exportValue ?? '') })
  }
  return out.sort((p, q) => (Math.abs(p.y - q.y) > 4 ? p.y - q.y : p.x - q.x))
}

const linkCache = new Map<string, Promise<PdfLink[]>>()

/** Extract link annotations of a page, converted into display coordinates. */
export function pageLinks(fileId: string, index: number): Promise<PdfLink[]> {
  const key = `${fileId}:${index}`
  let p = linkCache.get(key)
  if (!p) {
    p = (async () => {
      const pdf = await getPdf(fileId)
      const page = await pdf.getPage(index + 1)
      const vp = page.getViewport({ scale: 1 })
      const annots = await page.getAnnotations({ intent: 'display' })
      const out: PdfLink[] = []
      for (const a of annots as Array<Record<string, unknown>>) {
        if (a.subtype !== 'Link' || !Array.isArray(a.rect)) continue
        const [x1, y1, x2, y2] = a.rect as number[]
        const [ax, ay] = vp.convertToViewportPoint(x1, y1) as number[]
        const [bx, by] = vp.convertToViewportPoint(x2, y2) as number[]
        const link: PdfLink = {
          x: Math.min(ax, bx),
          y: Math.min(ay, by),
          width: Math.abs(bx - ax),
          height: Math.abs(by - ay),
        }
        if (typeof a.url === 'string' && /^(https?:|mailto:)/i.test(a.url)) link.url = a.url
        else if (a.dest) {
          try {
            const dest = typeof a.dest === 'string' ? await pdf.getDestination(a.dest) : (a.dest as unknown[])
            const ref = dest?.[0]
            if (ref && typeof ref === 'object') link.pageIndex = await pdf.getPageIndex(ref as never)
            else if (typeof ref === 'number') link.pageIndex = ref
          } catch {
            /* unresolved destination */
          }
        }
        if (link.url || link.pageIndex !== undefined) out.push(link)
      }
      return out
    })()
    linkCache.set(key, p)
    p.catch(() => linkCache.delete(key))
  }
  return p
}

/** one line of a PDF's own list of chapters: title, depth and the PDF page (0-based) it goes to */
export interface PdfChapter {
  t: string
  l: number
  i?: number
}

/** a PDF's outline as a flat list (the iPad's PdfOutline.read) */
export async function pdfChapters(fileId: string): Promise<PdfChapter[]> {
  const pdf = await getPdf(fileId)
  type Node = { title: string; dest: string | unknown[] | null; items: Node[] }
  const out: PdfChapter[] = []
  const add = async (nodes: Node[], level: number) => {
    for (const n of nodes) {
      // (a damaged PDF's list can run in circles)
      if (out.length >= 4000) return
      let index: number | undefined
      try {
        const dest = typeof n.dest === 'string' ? await pdf.getDestination(n.dest) : n.dest
        const ref = dest?.[0]
        if (typeof ref === 'number') index = ref
        else if (ref && typeof ref === 'object') index = await pdf.getPageIndex(ref as never)
      } catch {
        /* a line that goes nowhere is a title only */
      }
      out.push({ t: n.title.split(/\s+/).filter(Boolean).join(' ') || 'Untitled', l: level, ...(index !== undefined && index >= 0 && index < pdf.numPages ? { i: index } : {}) })
      if (level < 8) await add(n.items ?? [], level + 1)
    }
  }
  await add(((await pdf.getOutline()) ?? []) as unknown as Node[], 0)
  return out
}

/** Page sizes (display points, rotation applied) for import. */
export async function readPageInfo(pdf: PDFDocumentProxy, onProgress?: (done: number) => void) {
  const out: Array<{ width: number; height: number; rotation: number }> = new Array(pdf.numPages)
  // pages asked for in batches: each getPage is a round trip to the PDF worker, so one at a time was slow
  // on long lecture PDFs (200 pages: most of the 4 s import)
  const BATCH = 24
  for (let start = 1; start <= pdf.numPages; start += BATCH) {
    const end = Math.min(pdf.numPages, start + BATCH - 1)
    await Promise.all(
      Array.from({ length: end - start + 1 }, async (_, k) => {
        const page = await pdf.getPage(start + k)
        const vp = page.getViewport({ scale: 1 })
        out[start + k - 1] = { width: vp.width, height: vp.height, rotation: page.rotate }
        page.cleanup()
      }),
    )
    onProgress?.(end)
  }
  return out
}

export async function pdfTitle(pdf: PDFDocumentProxy, fallback: string) {
  try {
    const meta = await pdf.getMetadata()
    const t = (meta.info as { Title?: string })?.Title
    if (t && t.trim().length > 1) return t.trim()
  } catch {
    /* ignore */
  }
  return fallback.replace(/\.pdf$/i, '')
}

/** The PDF file a page's content comes from (pages pasted from another document carry their own). */
export function pageFileId(doc: { fileId?: string }, page: { source: { kind: string; fileId?: string } }): string | undefined {
  return page.source.kind === 'pdf' ? (page.source.fileId ?? doc.fileId) : undefined
}

/* ------------------------------ Colour inversion ------------------------------ */

/**
 * Lightness inversion that keeps the hue: black ↔ white, dark blue → light blue, red stays red.
 * c' = c + (255 − max − min) for each channel.
 */
export function invertRgb(r: number, g: number, b: number): [number, number, number] {
  const k = 255 - Math.max(r, g, b) - Math.min(r, g, b)
  return [r + k, g + k, b + k]
}

const imageRectCache = new Map<string, Promise<number[][]>>()

/**
 * Where a page draws pictures (photos, scans, illustrations), as quads in PDF user space.
 * Tracked from the page's drawing operations, so inverted pages can keep pictures in their real colours.
 */
function pageImageQuads(fileId: string, index: number): Promise<number[][]> {
  const key = `${fileId}:${index}`
  let p = imageRectCache.get(key)
  if (!p) {
    p = (async () => {
      const pdf = await getPdf(fileId)
      const page = await pdf.getPage(index + 1)
      const ops = await page.getOperatorList()
      const O = (await pdfLib()).OPS
      const mul = (m: number[], n: number[]) => [m[0] * n[0] + m[2] * n[1], m[1] * n[0] + m[3] * n[1], m[0] * n[2] + m[2] * n[3], m[1] * n[2] + m[3] * n[3], m[0] * n[4] + m[2] * n[5] + m[4], m[1] * n[4] + m[3] * n[5] + m[5]]
      let ctm = [1, 0, 0, 1, 0, 0]
      const stack: number[][] = []
      const quads: number[][] = []
      for (let i = 0; i < ops.fnArray.length; i++) {
        const fn = ops.fnArray[i]
        const args = ops.argsArray[i] as unknown[]
        if (fn === O.save) stack.push(ctm)
        else if (fn === O.restore) ctm = stack.pop() ?? ctm
        else if (fn === O.transform) ctm = mul(ctm, args as number[])
        else if (fn === O.paintFormXObjectBegin) {
          stack.push(ctm)
          const m = args[0] as number[] | null
          if (m && m.length === 6) ctm = mul(ctm, m)
        } else if (fn === O.paintFormXObjectEnd) ctm = stack.pop() ?? ctm
        else if (fn === O.paintImageXObject || fn === O.paintInlineImageXObject || fn === O.paintImageXObjectRepeat || fn === O.paintInlineImageXObjectGroup) {
          // image space is the unit square
          const pts = [
            [0, 0],
            [1, 0],
            [0, 1],
            [1, 1],
          ].map(([x, y]) => [ctm[0] * x + ctm[2] * y + ctm[4], ctm[1] * x + ctm[3] * y + ctm[5]])
          quads.push(pts.flat())
        }
      }
      return quads
    })()
    imageRectCache.set(key, p)
    p.catch(() => imageRectCache.delete(key))
  }
  return p
}

async function renderInverted(fileId: string, index: number, scale: number): Promise<HTMLCanvasElement> {
  const key = `${fileId}:${index}:${scale}:inv`
  const hit = renderCache.get(key)
  if (hit) return hit.canvas
  const src = await renderPage(fileId, index, scale)
  const quads = await pageImageQuads(fileId, index).catch(() => [] as number[][])
  const pdf = await getPdf(fileId)
  const page = await pdf.getPage(index + 1)
  // same viewport the bitmap was rendered with (it may have been capped in size)
  const vp = page.getViewport({ scale: src.width / page.getViewport({ scale: 1 }).width })
  const out = document.createElement('canvas')
  out.width = src.width
  out.height = src.height
  const ctx = out.getContext('2d', { willReadFrequently: true })!
  ctx.drawImage(src, 0, 0)
  const img = ctx.getImageData(0, 0, out.width, out.height)
  const d = img.data
  for (let i = 0; i < d.length; i += 4) {
    const r = d[i]
    const g = d[i + 1]
    const b = d[i + 2]
    const k = 255 - (r > g ? (r > b ? r : b) : g > b ? g : b) - (r < g ? (r < b ? r : b) : g < b ? g : b)
    d[i] = r + k
    d[i + 1] = g + k
    d[i + 2] = b + k
  }
  ctx.putImageData(img, 0, 0)
  // put pictures back in their original colours
  const t = vp.transform
  for (const q of quads) {
    const xs: number[] = []
    const ys: number[] = []
    for (let k = 0; k < 8; k += 2) {
      xs.push(t[0] * q[k] + t[2] * q[k + 1] + t[4])
      ys.push(t[1] * q[k] + t[3] * q[k + 1] + t[5])
    }
    const x = Math.max(0, Math.floor(minOf(xs)))
    const y = Math.max(0, Math.floor(minOf(ys)))
    const w = Math.min(out.width, Math.ceil(maxOf(xs))) - x
    const h = Math.min(out.height, Math.ceil(maxOf(ys))) - y
    // tiny images are usually icons/bullets that should follow the text colour
    if (w < 24 || h < 24) continue
    ctx.drawImage(src, x, y, w, h, x, y, w, h)
  }
  cachePut({ key, fileId, canvas: out, bytes: out.width * out.height * 4 })
  return out
}
