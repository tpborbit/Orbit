// Handouts: a notebook's slides (or pages) made smaller, with ruled lines beside or under them for notes.
// The result is a new PDF; the notebook it came from isn't touched.
import { PDFDocument, concatTransformationMatrix, drawObject, popGraphicsState, pushGraphicsState, rgb, type PDFPage } from 'pdf-lib'
import { displayToUserMatrix, exportDocumentPdf } from './export'
import type { OrbitDocument } from '../db/types'
import { db } from '../db/db'

export type PerPage = 1 | 2 | 3
const W = 595.28
const H = 841.89
const SIDE = 34
const TOP = 40
const RULE = 24

export interface Block {
  /** the slide, from the page's top left */
  x: number
  y: number
  w: number
  h: number
  lines: Array<{ x1: number; x2: number; y: number }>
}

/** where a slide of this size goes in the k-th place, and the lines around it */
export function handoutBlock(per: PerPage, k: number, sw: number, sh: number): Block {
  const gap = 22
  const full = W - SIDE * 2
  const high = (H - TOP * 2 - gap * (per - 1)) / per
  const top = TOP + k * (high + gap)
  // one: across the page, notes below; two or three: on the left, notes beside (and under a wide slide)
  const mostW = per === 1 ? full : per === 2 ? full * 0.62 : full * 0.52
  const mostH = per === 1 ? high * 0.6 : high
  const s = Math.min(mostW / sw, mostH / sh)
  const w = sw * s
  const h = sh * s
  const x = per === 1 ? SIDE + (full - w) / 2 : SIDE
  const lines: Block['lines'] = []
  const beside = per !== 1
  for (let y = beside ? top + RULE : top + h + RULE + 6; y <= top + high + 0.5; y += RULE) {
    const under = !beside || y > top + h + 12
    lines.push({ x1: under ? SIDE : x + w + 16, x2: W - SIDE, y })
  }
  return { x, y: top, w, h, lines }
}

/** as the page is seen (turned, cropped) */
function seen(p: PDFPage) {
  const b = p.getCropBox()
  const r = ((p.getRotation().angle % 360) + 360) % 360
  return r === 90 || r === 270 ? { w: b.height, h: b.width } : { w: b.width, h: b.height }
}

export async function handoutPdf(bytes: Uint8Array, per: PerPage, title: string, onProgress?: (k: number) => void): Promise<Uint8Array> {
  const src = await PDFDocument.load(bytes, { updateMetadata: false })
  const out = await PDFDocument.create()
  const pages = src.getPages()
  let page: PDFPage | null = null
  for (let i = 0; i < pages.length; i++) {
    const k = i % per
    if (k === 0) page = out.addPage([W, H])
    const p = pages[i]
    const { w, h } = seen(p)
    const b = handoutBlock(per, k, w, h)
    // (an empty page has nothing to copy: its frame stays blank)
    if (p.node.Contents()) {
      const box = p.getCropBox()
      const e = await out.embedPage(p, { left: box.x, bottom: box.y, right: box.x + box.width, top: box.y + box.height }, [1, 0, 0, 1, 0, 0])
      const name = page!.node.newXObject('Slide', e.ref)
      // the page's own space → as seen, from its top left → its place on the handout
      const [a, b2, c, d, tx, ty] = displayToUserMatrix(p)
      const det = a * d - b2 * c
      const inv = [d / det, -b2 / det, -c / det, a / det, (c * ty - d * tx) / det, (b2 * tx - a * ty) / det]
      const s = b.w / w
      page!.pushOperators(
        pushGraphicsState(),
        concatTransformationMatrix(s, 0, 0, -s, b.x, H - b.y),
        concatTransformationMatrix(inv[0], inv[1], inv[2], inv[3], inv[4], inv[5]),
        drawObject(name),
        popGraphicsState(),
      )
    }
    page!.drawRectangle({ x: b.x, y: H - b.y - b.h, width: b.w, height: b.h, borderColor: rgb(0.72, 0.74, 0.78), borderWidth: 0.7, opacity: 0, borderOpacity: 1 })
    for (const l of b.lines) page!.drawLine({ start: { x: l.x1, y: H - l.y }, end: { x: l.x2, y: H - l.y }, thickness: 0.6, color: rgb(0.8, 0.83, 0.88) })
    if (i % 8 === 7) {
      onProgress?.((i + 1) / pages.length)
      await new Promise((r) => setTimeout(r))
    }
  }
  out.setTitle(title)
  out.setProducer('Orbit')
  return out.save()
}

/** the PDFs a notebook's pages come from, in bytes (they have to fit in memory) */
export async function sourceBytes(doc: OrbitDocument) {
  const ids = new Set(doc.pages.flatMap((p) => (p.source.kind === 'pdf' ? [p.source.fileId ?? doc.fileId ?? ''] : [])).filter(Boolean))
  let n = 0
  for (const id of ids) n += (await db.files.get(id))?.size ?? 0
  return n
}

/** a notebook, writing and all, as a handout */
export async function handoutOf(doc: OrbitDocument, data: Parameters<typeof exportDocumentPdf>[1], per: PerPage, title: string, onProgress?: (k: number) => void) {
  const make = async (mode: 'vector' | 'flatten') => handoutPdf(await exportDocumentPdf(doc, data, { mode, annotations: true, background: true, onProgress: (d, t) => onProgress?.((d / t) * 0.7) }), per, title, (k) => onProgress?.(0.7 + k * 0.3))
  try {
    return await make('vector')
  } catch {
    // (a protected or odd PDF: its pages as pictures)
    return make('flatten')
  }
}
