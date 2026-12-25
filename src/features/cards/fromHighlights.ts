/* "Flashcards from highlights": every highlight on a notebook's PDF pages (the yellow text highlight from selecting
 * text, or the highlighter pen over printed text) becomes a fill-in-the-blank card. The card's front is the sentence
 * around the highlight with the highlighted words blanked out, its back the highlighted words, in the deck named
 * after the notebook. Works on the iPad, Android and the web (the PDF's own text, read with pdf.js). */
import type { CanvasObject } from '../../db/types'
import type { Glyph } from '../../pdf/textSelect'

export interface Region {
  /** a filled box (text highlight) */
  box?: { x: number; y: number; w: number; h: number }
  /** a highlighter stroke: page points and its width */
  line?: { pts: number[]; size: number }
}

const BLANK = '_____'

/** the highlights among a page's items (in page points) */
export function highlightRegions(objs: CanvasObject[]): Region[] {
  const out: Region[] = []
  for (const o of objs) {
    if (o.type === 'shape') {
      const d = o.data as { kind?: string; fill?: string; stroke?: string; opacity?: number }
      // the text highlight: a see-through filled box with no outline
      if (d.kind === 'rect' && d.fill && !d.stroke && (d.opacity ?? 1) < 0.7 && !o.rotation) out.push({ box: { x: o.x, y: o.y, w: o.width, h: o.height } })
    } else if (o.type === 'stroke') {
      const d = o.data
      if (d.tool !== 'highlighter' || d.points.length < 6) continue
      const pts: number[] = []
      for (let i = 0; i + 1 < d.points.length; i += 3) pts.push(o.x + d.points[i], o.y + d.points[i + 1])
      out.push({ line: { pts, size: d.size } })
    }
  }
  return out
}

/** how far a point is from a stroke segment, across it; Infinity past its ends (a character only half reached by
 *  the end of a highlighter stroke isn't counted) */
function nearSegment(px: number, py: number, ax: number, ay: number, bx: number, by: number) {
  const dx = bx - ax
  const dy = by - ay
  const l = dx * dx + dy * dy
  if (!l) return Math.hypot(px - ax, py - ay)
  const t = ((px - ax) * dx + (py - ay) * dy) / l
  if (t < 0 || t > 1) return Infinity
  return Math.hypot(px - (ax + t * dx), py - (ay + t * dy))
}

function covered(g: Glyph, r: Region) {
  const cx = g.x + g.w / 2
  const cy = g.y + g.h / 2
  if (r.box) return cx >= r.box.x - 1 && cx <= r.box.x + r.box.w + 1 && cy >= r.box.y - 1 && cy <= r.box.y + r.box.h + 1
  if (r.line) {
    const reach = r.line.size / 2 + g.h * 0.3
    const p = r.line.pts
    for (let i = 0; i + 3 < p.length; i += 2) if (nearSegment(cx, cy, p[i], p[i + 1], p[i + 2], p[i + 3]) <= reach) return true
  }
  return false
}

/** the page's text as one string, and where each glyph starts in it */
function pageString(glyphs: Glyph[]) {
  let s = ''
  const at: number[] = []
  for (const g of glyphs) {
    s += g.sep
    at.push(s.length)
    s += g.ch
  }
  return { s, at }
}

const ENDS = /[.!?。？！]/

/** the cards on one page: a blanked sentence and the highlighted words, for each run of highlighted text */
export function clozeCards(glyphs: Glyph[], regions: Region[], page?: number): { front: string; back: string }[] {
  if (!glyphs.length || !regions.length) return []
  const on = glyphs.map((g) => g.ch.trim() !== '' && regions.some((r) => covered(g, r)))
  // runs of highlighted glyphs (spaces between highlighted words join them)
  const runs: [number, number][] = []
  let i = 0
  while (i < glyphs.length) {
    if (!on[i]) {
      i++
      continue
    }
    let j = i
    for (;;) {
      let k = j + 1
      while (k < glyphs.length && glyphs[k].ch.trim() === '' && !on[k]) k++
      if (k < glyphs.length && on[k] && k - j <= 3) j = k
      else break
    }
    runs.push([i, j])
    i = j + 1
  }
  const { s, at } = pageString(glyphs)
  const flat = (t: string) => t.replace(/\s+/g, ' ').trim()
  const out: { front: string; back: string }[] = []
  const seen = new Set<string>()
  for (const [a, b] of runs) {
    const start = at[a]
    const end = at[b] + glyphs[b].ch.length
    const back = flat(s.slice(start, end))
    if (back.length < 2 || back.length > 200) continue
    // the sentence around it: back to the last sentence end (or 220 characters), on to the next one
    let from = start
    while (from > 0 && start - from < 220 && !(ENDS.test(s[from - 1]) && /\s/.test(s[from] ?? ' '))) from--
    let to = end
    while (to < s.length && to - end < 220 && !(ENDS.test(s[to - 1] ?? '') && to > end && /\s/.test(s[to] ?? ' '))) to++
    if (to - end >= 220) to = Math.max(end, s.lastIndexOf('\n', to) > end ? s.lastIndexOf('\n', to) : to)
    if (start - from >= 220) from = Math.min(start, s.indexOf('\n', from) >= 0 && s.indexOf('\n', from) < start ? s.indexOf('\n', from) + 1 : from)
    const before = flat(s.slice(from, start))
    const after = flat(s.slice(end, to))
    // too little around the blank to know what's asked: skip it
    if ((before + after).replace(/[^\p{L}\p{N}]/gu, '').length < 8) continue
    let front = flat(`${before} ${BLANK} ${after}`).replace(/ ([.,;:!?)])/g, '$1')
    if (page) front += ` (p. ${page})`
    if (seen.has(front)) continue
    seen.add(front)
    out.push({ front, back })
  }
  return out
}

/** every highlight in a notebook → cards in the deck named after it. Returns how many were made and how many
 *  highlights had too little text around them. */
export async function cardsFromHighlights(docId: string): Promise<{ added: number; found: number; deck: string }> {
  const { db } = await import('../../db/db')
  const doc = await db.documents.get(docId)
  if (!doc) return { added: 0, found: 0, deck: '' }
  const { loadGlyphs } = await import('../../pdf/textSelect')
  const deck = doc.title || 'My cards'
  const cards: { front: string; back: string; pageId: string }[] = []
  for (let n = 0; n < doc.pages.length; n++) {
    const p = doc.pages[n]
    if (p.source.kind !== 'pdf') continue
    const fileId = p.source.fileId ?? doc.fileId
    if (!fileId) continue
    const objs = (await db.canvasObjects.where('ownerId').equals(`${doc.id}:${p.id}`).toArray()) as CanvasObject[]
    const regions = highlightRegions(objs)
    if (!regions.length) continue
    const pg = await loadGlyphs(fileId, p.source.index).catch(() => null)
    if (!pg) continue
    cards.push(...clozeCards(pg.glyphs, regions, n + 1).map((c) => ({ ...c, pageId: p.id })))
  }
  if (!cards.length) return { added: 0, found: 0, deck }
  const { addCards } = await import('./cards')
  const added = await addCards(deck, cards, doc.id)
  return { added, found: cards.length, deck }
}
