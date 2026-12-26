/**
 * Flashcards from a PDF's tables: a word list ("Term | Meaning") made in Word, Pages or Google Docs. Those PDFs are
 * tagged, so every cell is read as it was written, however its lines wrap.
 */

export interface PdfTable {
  /** the cells' text; `head`: a cell marked as a heading; `x`: where its words start on the page */
  rows: Array<Array<{ text: string; head: boolean; x?: number }>>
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

/** headings of the word itself, and other headings a study table has */
const WORD = /^(?:(?:generic |drug |medical |trade )?names?|drugs?|terms?|words?|vocabulary|medicines?|diseases?|conditions?|abbreviations?|questions?|front|คำศัพท์|คำ|ยา|ชื่อยา|โรค|คำถาม)$/
const OTHER = /^(?:class(?:es)?|groups?|types?|categor(?:y|ies)|moa|mechanisms?(?: of action)?|uses?|indications?|contraindications?|(?:side|adverse) effects?|adrs?|doses?|dosage|functions?|examples?|symptoms?|signs?|causes?|treatments?|notes?|remarks?|back|กลุ่ม(?:ยา)?|กลไก.*|ข้อบ่งใช้|ผลข้างเคียง|หน้าที่|ตัวอย่าง|หมายเหตุ)$/
const isHeading = (s: string) => MEANING.test(s) || WORD.test(s) || OTHER.test(s) || COUNT.test(s)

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
    const ask = cols.find((i) => WORD.test(h[i] ?? '')) ?? cols.find((i) => !m[i])
    const answer = cols.find((i) => i !== ask && !!m[i]) ?? cols.find((i) => i > (ask ?? 0)) ?? cols.find((i) => i !== ask)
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

type Cell = PdfTable['rows'][number][number]
/** a row with fewer cells than the table has columns: each cell in the column it stands under, the rest from the row
 *  above (without places: the missing ones are the first) */
function placed(row: Cell[], left: number[], above: Cell[]): Cell[] {
  const missing = left.length - row.length
  const out = left.map((_, k) => above[k] ?? { text: '', head: false })
  let from = 0
  row.forEach((c, i) => {
    let at = missing + i
    if (c.x !== undefined && left.every(Number.isFinite)) {
      at = from
      for (let k = from; k <= missing + i; k++) if (Math.abs(left[k] - c.x) < Math.abs(left[at] - c.x)) at = k
    }
    out[at] = c
    from = at + 1
  })
  return out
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
    // (a cell over several rows is only in the first of them: the rows below have it too. One cell alone is a title)
    for (let i = rows.length - 1; i > 0; i--) if (rows[i].length === 1 && width > 2) rows.splice(i, 1)
    const full = rows.filter((r) => r.length === width)
    const left = Array.from({ length: width }, (_, k) => Math.min(...full.map((r) => r[k].x ?? Infinity)))
    for (let i = 1; i < rows.length; i++) if (rows[i].length < width) rows[i] = placed(rows[i], left, rows[i - 1])
    const isHead = first.length === width && first.every((c) => c.text) && (first.every((c) => c.head) || first.filter((c) => isHeading(norm(c.text))).length * 2 > width && first.some((c) => isHeading(norm(c.text)) && !WORD.test(norm(c.text))))
    // (words for a word in every column are a list's first words, not headings)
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
      const starts = new Map<string, number>()
      const open: Array<string | null> = []
      for (const it of (await page.getTextContent({ includeMarkedContent: true })).items as Array<{ type?: string; id?: string; str?: string; hasEOL?: boolean; transform?: number[] }>) {
        if (it.type === 'beginMarkedContent' || it.type === 'beginMarkedContentProps') open.push(it.id ?? null)
        else if (it.type === 'endMarkedContent') open.pop()
        else {
          const id = [...open].reverse().find(Boolean)
          if (!id) continue
          words.set(id, (words.get(id) ?? '') + (it.str ?? '') + (it.hasEOL ? '\n' : ''))
          if (it.str?.trim() && it.transform) starts.set(id, Math.min(starts.get(id) ?? Infinity, it.transform[4]))
        }
      }
      page.cleanup()
      const text = (x: Node): string => (x.type === 'content' ? (words.get(x.id ?? '') ?? '') : (x.children ?? []).map(text).join('') + (/^(P|LI|Div|H\d?)$/.test(x.role ?? '') ? '\n' : ''))
      const start = (x: Node): number => (x.type === 'content' ? (starts.get(x.id ?? '') ?? Infinity) : Math.min(Infinity, ...(x.children ?? []).map(start)))
      const here: PdfTable[] = []
      const walk = (x: Node, into: PdfTable | null) => {
        if (x.role === 'Table') here.push((into = { rows: [] }))
        if (x.role === 'TR' && into) into.rows.push((x.children ?? []).filter((c) => c.role === 'TH' || c.role === 'TD').map((c) => ({ text: text(c), head: c.role === 'TH', ...(Number.isFinite(start(c)) ? { x: start(c) } : {}) })))
        else for (const c of x.children ?? []) walk(c, into)
      }
      walk(tree, null)
      // each page lists the whole document's tables, with only its own words in them: put together cell by cell (a row
      // can be cut by the end of a page)
      // (two tables alike on two pages have words in the same cells: those stay apart)
      const both = (a: PdfTable, b: PdfTable) => a.rows.filter((r, j) => r.some((c, k) => c.text.trim() && b.rows[j]?.[k]?.text.trim() && flat(c.text) !== flat(b.rows[j][k].text))).length
      const same = before && before.length === here.length && before.every((t, i) => t.rows.length === here[i].rows.length && both(t, here[i]) <= (t.rows.length > 2 ? 1 : 0))
      if (same) here.forEach((t, i) => t.rows.forEach((r, j) => r.forEach((c, k) => c.text.trim() && before![i].rows[j]?.[k] && flat(before![i].rows[j][k].text) !== flat(c.text) && (before![i].rows[j][k].text += c.text))))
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
