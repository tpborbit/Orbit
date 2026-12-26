/**
 * Flashcards from a file (docs/flashcards.md): Anki (.apkg / .colpkg), a PDF's word tables, a zip of those, and text (.txt / .csv / .tsv: Quizlet,
 * Anki "notes in plain text", spreadsheets). First a preview (counts, decks inside, the first rows), then the import.
 */
import { db } from '../../db/db'
import type { Flashcard } from '../../db/types'
import { newId, nowIso, toDateKey } from '../../lib/util'
import type { AnkiPackage } from './anki'

export interface CardsPreview {
  importId: string
  name: string
  kind: 'anki' | 'text'
  total: number
  decks: Array<{ name: string; count: number }>
  pictures: number
  sounds: number
  rows: Array<[string, string]>
  separator?: string
  error?: string
}

type One = { kind: 'anki'; pkg: AnkiPackage; deck: string } | { kind: 'text'; rows: Array<[string, string]>; deck: string }
type Pending = One | { kind: 'many'; parts: One[] }
const pending = new Map<string, Pending>()

export const isAnkiFile = (name: string) => /\.(apkg|colpkg)$/i.test(name)
export const isPdfFile = (name: string) => /\.pdf$/i.test(name)
export const isCardsTextFile = (name: string) => /\.(txt|csv|tsv)$/i.test(name)

const SEP_NAMES: Record<string, string> = { '\t': 'tab', ',': 'comma', ';': 'semicolon', '::': '::', '|': '|' }

/** one CSV line → cells (quotes "…" with "" inside) */
function splitDelimited(line: string, sep: string): string[] {
  if (sep.length > 1 || !line.includes('"')) return line.split(sep)
  const out: string[] = []
  let cur = ''
  let q = false
  for (let i = 0; i < line.length; i++) {
    const ch = line[i]
    if (q) {
      if (ch === '"' && line[i + 1] === '"') (cur += '"'), i++
      else if (ch === '"') q = false
      else cur += ch
    } else if (ch === '"' && cur === '') q = true
    else if (ch === sep) out.push(cur), (cur = '')
    else cur += ch
  }
  out.push(cur)
  return out
}

/** CSV records can span lines inside quotes */
function records(text: string, sep: string): string[] {
  if (sep !== ',' && sep !== ';' && sep !== '\t') return text.split(/\r?\n/)
  const out: string[] = []
  let cur = ''
  let q = false
  for (const line of text.split(/\r?\n/)) {
    cur = cur ? `${cur}\n${line}` : line
    for (const ch of line) if (ch === '"') q = !q
    if (!q) out.push(cur), (cur = '')
  }
  if (cur) out.push(cur)
  return out
}

const stripHtml = (s: string) =>
  s
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/(div|p|li)>/gi, '\n')
    .replace(/<[^>]+>/g, '')
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/\n{3,}/g, '\n\n')
    .trim()

/** text → [front, back] rows; the separator is guessed (Anki's "#separator:" header wins) */
export function parseCardsText(text: string): { rows: Array<[string, string]>; separator: string } {
  let sep = ''
  let html = false
  const body: string[] = []
  for (const line of text.replace(/^\uFEFF/, '').split(/\r?\n/)) {
    const h = /^#(separator|html|columns|deck|notetype|tags)[:=](.*)$/i.exec(line.trim())
    if (h) {
      const k = h[1].toLowerCase()
      const v = h[2].trim().toLowerCase()
      if (k === 'separator') sep = ({ tab: '\t', comma: ',', semicolon: ';', pipe: '|', space: ' ', colon: ':' } as Record<string, string>)[v] ?? h[2].trim()
      if (k === 'html') html = v === 'true'
      continue
    }
    body.push(line)
  }
  const src = body.join('\n')
  if (!sep) {
    const lines = src.split(/\r?\n/).filter((l) => l.trim())
    const sample = lines.slice(0, 50)
    const score = (s: string) => sample.filter((l) => l.includes(s)).length
    const cands = ['::', '\t', ';', ',', '|']
    sep = cands.reduce((best, c) => (score(c) > score(best) ? c : best), '::')
    if (!score(sep)) sep = '::'
  }
  const rows: Array<[string, string]> = []
  for (const rec of records(src, sep)) {
    if (!rec.trim()) continue
    let cells = splitDelimited(rec, sep).map((c) => c.trim())
    if (sep === '::') cells = [cells[0], cells.slice(1).join('::')].map((c) => (c ?? '').trim())
    const [f, b] = cells
    if (!f || b === undefined || !b.trim()) continue
    rows.push(html ? [stripHtml(f), stripHtml(b)] : [f, b])
  }
  // a header row from a spreadsheet ("Front,Back", "Term,Definition")
  if (rows.length > 1 && /^(front|term|question|word|คำถาม)$/i.test(rows[0][0]) && /^(back|definition|answer|meaning|คำตอบ)$/i.test(rows[0][1])) rows.shift()
  return { rows, separator: SEP_NAMES[sep] ?? sep }
}

const baseName = (name: string) => name.replace(/\.(apkg|colpkg|txt|csv|tsv|pdf|zip)$/i, '').replace(/[_]+/g, ' ').trim() || 'Imported cards'

type Part = { pending: One; decks: Array<{ name: string; count: number }>; rows: Array<[string, string]>; pictures: number; sounds: number; separator?: string }

async function ankiPart(bytes: Uint8Array, name: string): Promise<Part> {
  const { readAnkiPackage } = await import('./anki')
  const pkg = await readAnkiPackage(bytes, name)
  if (!pkg.cards.length) throw new Error('There are no cards in this Anki file')
  const pics = new Set<string>()
  const snd = new Set<string>()
  for (const c of pkg.cards) {
    c.frontImages.concat(c.backImages).forEach((x) => pics.add(x))
    c.sounds.forEach((x) => snd.add(x))
  }
  return {
    pending: { kind: 'anki', pkg, deck: baseName(name) },
    decks: pkg.decks,
    pictures: pics.size,
    sounds: snd.size,
    rows: pkg.cards.slice(0, 6).map((c) => [(c.frontImages.length ? '[picture] ' : '') + c.front.slice(0, 160), c.back.slice(0, 160)]),
  }
}

function textPart(rows: Array<[string, string]>, name: string, separator?: string): Part {
  const deck = baseName(name)
  return { pending: { kind: 'text', rows, deck }, decks: [{ name: deck, count: rows.length }], pictures: 0, sounds: 0, rows: rows.slice(0, 6), separator }
}

async function pdfPart(bytes: Uint8Array, name: string): Promise<Part> {
  const { pdfCards } = await import('./pdfCards')
  const rows = await pdfCards(bytes)
  if (!rows.length) throw new Error('No word list found in this PDF. It works with a table of words and meanings, made in Word or a similar app (not a scan)')
  return textPart(rows, name)
}

/** a zip that isn't a deck itself: the decks, word lists and PDFs inside it */
async function zipParts(bytes: Uint8Array): Promise<Part[]> {
  const { unzipSync } = await import('fflate')
  const names: string[] = []
  const files = unzipSync(bytes, {
    filter: (f) => {
      const own = f.name.split('/').pop() ?? ''
      if (!own || own.startsWith('.') || f.name.startsWith('__MACOSX')) return false
      names.push(own)
      return isAnkiFile(own) || isCardsTextFile(own) || isPdfFile(own)
    },
  })
  const parts: Part[] = []
  let why = ''
  for (const path of Object.keys(files).sort((a, b) => a.localeCompare(b, undefined, { numeric: true }))) {
    const own = path.split('/').pop() ?? path
    try {
      if (isAnkiFile(own)) parts.push(await ankiPart(files[path], own))
      else if (isPdfFile(own)) parts.push(await pdfPart(files[path], own))
      else {
        const { rows, separator } = parseCardsText(new TextDecoder().decode(files[path]))
        if (rows.length) parts.push(textPart(rows, own, separator))
      }
    } catch (e) {
      why ||= `${own}: ${e instanceof Error ? e.message : String(e)}`
    }
  }
  if (!parts.length) throw new Error(why || `No flashcards in this zip${names.length ? ` (it holds ${names.slice(0, 3).join(', ')}${names.length > 3 ? '…' : ''})` : ''}`)
  return parts
}

/** an Anki deck is a zip with a collection in it, whatever the file is called */
async function holdsCollection(bytes: Uint8Array) {
  const { unzipSync } = await import('fflate')
  let yes = false
  unzipSync(bytes, { filter: (f) => ((yes ||= /^collection\.anki/.test(f.name)), false) })
  return yes
}

/** look inside a file: what would come in */
export async function previewCardsFile(file: File): Promise<CardsPreview> {
  const importId = newId()
  try {
    let parts: Part[]
    if (isPdfFile(file.name)) parts = [await pdfPart(new Uint8Array(await file.arrayBuffer()), file.name)]
    else if (isAnkiFile(file.name) || (await isZip(file))) {
      const bytes = new Uint8Array(await file.arrayBuffer())
      parts = isAnkiFile(file.name) || (await holdsCollection(bytes)) ? [await ankiPart(bytes, file.name)] : await zipParts(bytes)
    } else {
      const { rows, separator } = parseCardsText(await file.text())
      if (!rows.length) throw new Error('No cards found. Put the front and back of each card on one line, separated by a tab, a comma or “::”')
      parts = [textPart(rows, file.name, separator)]
    }
    pending.set(importId, parts.length === 1 ? parts[0].pending : { kind: 'many', parts: parts.map((p) => p.pending) })
    const decks = parts.flatMap((p) => p.decks)
    return {
      importId,
      name: file.name,
      kind: parts.some((p) => p.pending.kind === 'anki') ? 'anki' : 'text',
      total: decks.reduce((n, d) => n + d.count, 0),
      decks,
      pictures: parts.reduce((n, p) => n + p.pictures, 0),
      sounds: parts.reduce((n, p) => n + p.sounds, 0),
      rows: parts.flatMap((p) => p.rows).slice(0, 6),
      ...(parts.length === 1 && parts[0].separator ? { separator: parts[0].separator } : {}),
    }
  } catch (e) {
    return { importId, name: file.name, kind: isAnkiFile(file.name) ? 'anki' : 'text', total: 0, decks: [], pictures: 0, sounds: 0, rows: [], error: e instanceof Error ? e.message : String(e) }
  }
}

async function isZip(f: File) {
  const b = new Uint8Array(await f.slice(0, 2).arrayBuffer())
  return b[0] === 0x50 && b[1] === 0x4b
}

/** bring the previewed cards in; `into` = one deck for everything ('' = the decks in the file) */
export async function confirmCardsImport(
  importId: string,
  opts: { keepProgress: boolean; into?: string },
  onProgress?: (done: number, total: number) => void,
): Promise<{ added: number; decks: string[] }> {
  const p = pending.get(importId)
  if (!p) throw new Error('This import has expired; choose the file again')
  pending.delete(importId)
  if (p.kind !== 'many') return bringInOne(p, opts, onProgress)
  const count = (x: One) => (x.kind === 'anki' ? x.pkg.cards.length : x.rows.length)
  const all = p.parts.reduce((n, x) => n + count(x), 0)
  let added = 0
  const decks = new Set<string>()
  for (const part of p.parts) {
    const before = added
    const r = await bringInOne(part, opts, (done) => onProgress?.(before + done, all))
    added += r.added
    r.decks.forEach((d) => decks.add(d))
  }
  return { added, decks: [...decks] }
}

async function bringInOne(p: One, opts: { keepProgress: boolean; into?: string }, onProgress?: (done: number, total: number) => void): Promise<{ added: number; decks: string[] }> {
  if (p.kind === 'anki') {
    const { importAnkiCards } = await import('./anki')
    return importAnkiCards(p.pkg, opts, onProgress)
  }
  const deck = opts.into?.trim() || p.deck
  const now = nowIso()
  const today = toDateKey()
  const rows: Flashcard[] = p.rows.map(([front, back], i) => {
    const at = new Date(Date.parse(now) + i).toISOString()
    return { id: newId(), deck, front, back, due: today, interval: 0, ease: 2.5, reps: 0, lapses: 0, createdAt: at, updatedAt: at, source: 'text' }
  })
  for (let i = 0; i < rows.length; i += 500) {
    await db.cards.bulkAdd(rows.slice(i, i + 500))
    onProgress?.(Math.min(rows.length, i + 500), rows.length)
  }
  return { added: rows.length, decks: [deck] }
}

export function cancelCardsImport(importId: string) {
  pending.delete(importId)
}

/** a deck as text, one "front :: back" per line (for classmates, or Anki's text import) */
export async function deckAsText(deck: string): Promise<File> {
  const cards = await db.cards.where('deck').equals(deck).sortBy('createdAt')
  const one = (s: string) => s.replace(/\r?\n/g, ' / ').replace(/::/g, ':')
  const text = cards.map((c) => `${one(c.front)} :: ${one(c.back)}`).join('\n') + '\n'
  const base = deck.replace(/[\\/:*?"<>|]+/g, ' ').replace(/\s+/g, ' ').trim() || 'Deck'
  return new File([text], `${base}.txt`, { type: 'text/plain' })
}

/** a new deck from typed lines; the name is given or the first card's front (≤ 40 characters) */
export async function makeDeckFromLines(text: string, deck?: string): Promise<{ deck: string; added: number }> {
  const { parseCards, addCards } = await import('./cards')
  const list = parseCards(text)
  if (!list.length) return { deck: '', added: 0 }
  let name = (deck ?? '').trim() || list[0].front.slice(0, 40)
  // never mixed into an existing deck by accident
  if (!deck?.trim()) {
    const taken = new Set((await db.cards.toArray()).map((c) => c.deck))
    for (let k = 2; taken.has(name); k++) name = `${list[0].front.slice(0, 36)} ${k}`
  }
  const added = await addCards(name, list)
  return { deck: name, added }
}
