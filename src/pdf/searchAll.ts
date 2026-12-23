import { db } from '../db/db'
import type { CanvasObject } from '../db/types'
import { pageFileId } from './pdf'
import { searchPdf } from './search'

export type AllHit = { docId: string; title: string; pageId?: string; page?: number; kind: string; snippet: string }

/**
 * Every notebook: titles, typed text and PDF text (handwriting and pictures are read and searched on the iPad).
 * Calls `progress` with the hits so far after each notebook; stops early when `cancelled()` turns true.
 */
export async function searchEverything(q: string, progress: (hits: AllHit[]) => void, cancelled: () => boolean): Promise<AllHit[] | null> {
  q = q.trim()
  const ql = q.toLowerCase()
  const hits: AllHit[] = []
  if (!q) return hits
  const snip = (t: string) => {
    const k = t.toLowerCase().indexOf(ql)
    const a0 = Math.max(0, k - 40)
    return (a0 > 0 ? '…' : '') + t.slice(a0, k + ql.length + 60).replace(/\s+/g, ' ').trim()
  }
  const docs = (await db.documents.toArray()).sort((x, y) => (y.updatedAt > x.updatedAt ? 1 : -1))
  for (const d of docs) {
    if (cancelled()) return null
    const order = new Map(d.pages.map((p, i) => [p.id, i]))
    if (d.title.toLowerCase().includes(ql)) hits.push({ docId: d.id, title: d.title, kind: 'title', snippet: d.title })
    const objs = (await db.canvasObjects.where('ownerId').startsWith(`${d.id}:`).toArray()) as CanvasObject[]
    const inked = new Set<string>()
    for (const o of objs) {
      // words typed in My handwriting: their ink carries them (on a few strokes of the group; found once)
      const typed = o.type === 'stroke' ? (o.data as { typed?: { d?: { text?: string } } }).typed?.d?.text : undefined
      if (o.type !== 'text' && !typed) continue
      const t = typed ?? (o.data as { text?: string }).text ?? ''
      if (!t.toLowerCase().includes(ql)) continue
      if (typed) {
        const g = o.groupId ?? o.id
        if (inked.has(g)) continue
        inked.add(g)
      }
      const pid = o.ownerId.slice(d.id.length + 1)
      hits.push({ docId: d.id, title: d.title, pageId: pid, page: (order.get(pid) ?? 0) + 1, kind: 'text', snippet: snip(t) })
    }
    const pdfPages = d.pages.flatMap((p) => (p.source.kind === 'pdf' ? [{ id: p.id, fileId: pageFileId(d, p)!, index: p.source.index }] : [])).filter((p) => p.fileId)
    for (const f of [...new Set(pdfPages.map((p) => p.fileId))]) {
      if (cancelled()) return null
      const found = await searchPdf(f, [...new Set(pdfPages.filter((p) => p.fileId === f).map((p) => p.index))], q).catch(() => [])
      for (const p of pdfPages.filter((x) => x.fileId === f)) {
        const h = found.find((x) => x.pageIndex === p.index)
        if (h) hits.push({ docId: d.id, title: d.title, pageId: p.id, page: (order.get(p.id) ?? 0) + 1, kind: 'pdf', snippet: h.snippet })
      }
    }
    progress(hits)
    if (hits.length >= 300) break
  }
  return hits
}
