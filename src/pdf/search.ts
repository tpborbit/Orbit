import * as pdfjs from 'pdfjs-dist/legacy/build/pdf.mjs'
import { getPdf } from './pdf'

/** A text run on a page, in display coordinates (points, rotation applied). */
interface Run {
  str: string
  x: number
  y: number
  width: number
  height: number
}

export interface PageText {
  text: string // lower-cased, runs joined with spaces
  runs: Array<Run & { start: number }>
}

const cache = new Map<string, Promise<PageText>>()

export async function pageText(fileId: string, index: number): Promise<PageText> {
  const key = `${fileId}:${index}`
  let p = cache.get(key)
  if (!p) {
    p = (async () => {
      const pdf = await getPdf(fileId)
      const page = await pdf.getPage(index + 1)
      const vp = page.getViewport({ scale: 1 })
      const tc = await page.getTextContent()
      const runs: PageText['runs'] = []
      let text = ''
      for (const it of tc.items as Array<{ str?: string; transform?: number[]; width?: number; height?: number }>) {
        if (!it.str || !it.transform) continue
        const m = pdfjs.Util.transform(vp.transform, it.transform) as number[]
        const h = Math.hypot(m[2], m[3]) || it.height || 10
        const w = (it.width ?? 0) * Math.hypot(vp.transform[0], vp.transform[1])
        // Horizontal text only gets a precise box; rotated text gets its anchor box.
        runs.push({ str: it.str, x: m[4], y: m[5] - h, width: Math.max(w, 2), height: h * 1.15, start: text.length })
        text += it.str.toLowerCase() + ' '
      }
      page.cleanup()
      return { text, runs }
    })()
    cache.set(key, p)
    p.catch(() => cache.delete(key))
  }
  return p
}

export interface SearchHit {
  pageIndex: number // index in the original PDF
  /** the document page this hit is on (set by the caller) */
  pageId?: string
  snippet: string
  rects: Array<{ x: number; y: number; width: number; height: number }>
}

/**
 * Find a word/phrase in the PDF's text layer. Handwriting is not searchable
 * (no OCR), and scanned PDFs without a text layer return no results.
 */
export async function searchPdf(fileId: string, pageIndexes: number[], query: string, onProgress?: (done: number) => void, signal?: { cancelled: boolean }): Promise<SearchHit[]> {
  const q = query.trim().toLowerCase()
  if (q.length < 1) return []
  const hits: SearchHit[] = []
  let done = 0
  for (const idx of pageIndexes) {
    if (signal?.cancelled) break
    const pt = await pageText(fileId, idx)
    let from = 0
    let pos: number
    const rects: SearchHit['rects'] = []
    let first = -1
    while ((pos = pt.text.indexOf(q, from)) !== -1) {
      if (first < 0) first = pos
      const end = pos + q.length
      for (const r of pt.runs) {
        const rs = r.start
        const re = r.start + r.str.length
        if (re <= pos || rs >= end) continue
        // partial box inside the run, proportional to character offsets
        const a = Math.max(0, pos - rs) / Math.max(1, r.str.length)
        const b = Math.min(r.str.length, end - rs) / Math.max(1, r.str.length)
        rects.push({ x: r.x + r.width * a, y: r.y, width: Math.max(3, r.width * (b - a)), height: r.height })
      }
      from = end
    }
    if (first >= 0) {
      const s = Math.max(0, first - 40)
      hits.push({ pageIndex: idx, snippet: (s > 0 ? '…' : '') + pt.text.slice(s, first + q.length + 50).trim() + '…', rects })
    }
    onProgress?.(++done)
  }
  return hits
}
