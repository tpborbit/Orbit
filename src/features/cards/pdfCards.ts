/**
 * Flashcards from a PDF's tables: a word list ("Term | Meaning") made in Word, Pages or Google Docs. Those PDFs are
 * tagged, so every cell is read as it was written, however its lines wrap.
 */

export interface PdfTable {
  /** the cells' text; `head`: a cell marked as a heading */
  rows: Array<Array<{ text: string; head: boolean }>>
}

const flat = (s: string) =>
  s
    .replace(/\u00ad/g, '')
    // ("+ -" at a line's end, "itis" on the next: one word)
    .replace(/(^|\s)-\s*\n\s*(?=\S)/g, '$1-')
    .replace(/\s+/g, ' ')
    .trim()
const norm = (s: string) => flat(s).toLowerCase()

const MEANING = /^(?:the\s+)?(?:meaning|definition|translation|description|explanation|answer|ความหมาย|คำแปล|คำอธิบาย|คำตอบ)s?(?:\s*(?:of|for|ของ)\s*(?:the\s+)?(.+))?$/

/** a column that only counts the rows */
const COUNT = /^(?:no\.?|nr\.?|#|number|ลำดับ(?:ที่)?|ที่|ข้อ)$/

/** which columns ask and which answer: "Prefix" with "Meaning of Prefix", "Term" with "Definition"; otherwise the first
 *  column asks and the rest answers */
export function columnPairs(head: string[] | null, width: number): Array<{ ask: number; answer: number; more: number[] }> {
  const pairs: Array<{ ask: number; answer: number; more: number[] }> = []
  const h = (head ?? []).map(norm)
  const m = h.map((x) => MEANING.exec(x))
  m.forEach((hit, j) => {
    const of = hit?.[1]?.trim()
    if (!of) return
    const ask = h.findIndex((x, i) => i !== j && !m[i] && (x === of || x.endsWith(` ${of}`)))
    if (ask >= 0 && !pairs.some((p) => p.ask === ask)) pairs.push({ ask, answer: j, more: [] })
  })
  if (!pairs.length) {
    const cols = Array.from({ length: width }, (_, i) => i).filter((i) => !COUNT.test(h[i] ?? ''))
    const ask = cols.find((i) => !m[i])
    const answer = cols.find((i) => i !== ask && !!m[i]) ?? cols.find((i) => i !== ask)
    if (ask !== undefined && answer !== undefined) pairs.push({ ask, answer, more: [] })
  }
  pairs.sort((a, b) => a.ask - b.ask)
  // a column that's neither goes with the word before it
  for (let i = 0; i < width; i++) {
    if (COUNT.test(h[i] ?? '') || pairs.some((p) => p.ask === i || p.answer === i)) continue
    const p = [...pairs].reverse().find((x) => x.ask < i) ?? pairs[0]
    p?.more.push(i)
  }
  return pairs
}

/** tables → [front, back] rows */
export function tableCards(tables: PdfTable[]): Array<[string, string]> {
  const out: Array<[string, string]> = []
  const seen = new Set<string>()
  let lastHead: string[] = []
  for (const t of tables) {
    const rows = t.rows.map((r) => r.map((c) => ({ ...c, text: flat(c.text) }))).filter((r) => r.some((c) => c.text))
    if (!rows.length) continue
    const width = Math.max(...rows.map((r) => r.length))
    if (width < 2) continue
    const first = rows[0]
    const isHead = first.length === width && first.every((c) => c.text) && (first.every((c) => c.head) || first.some((c) => MEANING.test(norm(c.text))))
    // (a table that goes on over the page has its headings only once)
    const head: string[] | null = isHead ? first.map((c) => c.text) : lastHead.length === width ? lastHead : null
    if (head) lastHead = head
    const pairs = columnPairs(head, width)
    for (const r of rows) {
      if (head && r.every((c, i) => norm(c.text) === norm(head[i] ?? ''))) continue
      for (const p of pairs) {
        const front = r[p.ask]?.text ?? ''
        const answer = r[p.answer]?.text ?? ''
        if (!front || !answer) continue
        const more = p.more.filter((i) => r[i]?.text).map((i) => (head?.[i] ? `${head[i]}: ${r[i].text}` : r[i].text))
        const back = [answer, ...more].join('\n')
        const key = `${front}\u0000${back}`
        if (seen.has(key)) continue
        seen.add(key)
        out.push([front, back])
      }
    }
  }
  return out
}

type Node = { role?: string; type?: string; id?: string; children?: Node[] }

/** the tables of a tagged PDF ([] when it has none, or isn't tagged) */
export async function pdfTables(bytes: Uint8Array): Promise<PdfTable[]> {
  const { pdfLib } = await import('../../pdf/pdf')
  const task = (await pdfLib()).getDocument({ data: bytes, verbosity: 0 })
  const pdf = await task.promise
  try {
    let all: PdfTable[] = []
    let before: PdfTable[] | null = null
    for (let n = 1; n <= pdf.numPages; n++) {
      const page = await pdf.getPage(n)
      const tree = (await page.getStructTree()) as Node | null
      if (!tree) continue
      const words = new Map<string, string>()
      const open: Array<string | null> = []
      for (const it of (await page.getTextContent({ includeMarkedContent: true })).items as Array<{ type?: string; id?: string; str?: string; hasEOL?: boolean }>) {
        if (it.type === 'beginMarkedContent' || it.type === 'beginMarkedContentProps') open.push(it.id ?? null)
        else if (it.type === 'endMarkedContent') open.pop()
        else {
          const id = [...open].reverse().find(Boolean)
          if (id) words.set(id, (words.get(id) ?? '') + (it.str ?? '') + (it.hasEOL ? '\n' : ''))
        }
      }
      page.cleanup()
      const text = (x: Node): string => (x.type === 'content' ? (words.get(x.id ?? '') ?? '') : (x.children ?? []).map(text).join('') + (/^(P|LI|Div|H\d?)$/.test(x.role ?? '') ? '\n' : ''))
      const here: PdfTable[] = []
      const walk = (x: Node, into: PdfTable | null) => {
        if (x.role === 'Table') here.push((into = { rows: [] }))
        if (x.role === 'TR' && into) into.rows.push((x.children ?? []).filter((c) => c.role === 'TH' || c.role === 'TD').map((c) => ({ text: text(c), head: c.role === 'TH' })))
        else for (const c of x.children ?? []) walk(c, into)
      }
      walk(tree, null)
      // each page lists the whole document's tables, with only its own words in them: put together cell by cell (a row
      // can be cut by the end of a page)
      const same = before && before.length === here.length && before.every((t, i) => t.rows.length === here[i].rows.length)
      if (same) here.forEach((t, i) => t.rows.forEach((r, j) => r.forEach((c, k) => c.text.trim() && before![i].rows[j]?.[k] && (before![i].rows[j][k].text += c.text))))
      else {
        all = all.concat(here)
        before = here
      }
    }
    return all
  } finally {
    void task.destroy()
  }
}

/** a PDF → its cards */
export async function pdfCards(bytes: Uint8Array): Promise<Array<[string, string]>> {
  return tableCards(await pdfTables(bytes))
}
