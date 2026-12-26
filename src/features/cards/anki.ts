/**
 * Anki decks in and out (docs/flashcards.md).
 *
 * In: .apkg / .colpkg — a zip with the collection (collection.anki21b: zstd-compressed SQLite, newest;
 * collection.anki21 / collection.anki2: SQLite), a "media" map (JSON, or zstd-compressed protobuf in new files)
 * and the media files named 0, 1, 2… (zstd-compressed in new files). Notes become cards: Basic (one card per
 * template), reversed, cloze ({{c1::…}} → one card per cloze number, the blank shown as "[…]"). Pictures go to
 * db.files and onto the card; [sound:…] clips too. Sub-decks "A::B" → "A · B". Optionally Anki's review progress.
 *
 * Out: a Basic-model .apkg (collection.anki2, the format every Anki version imports) and plain text.
 * SQLite (sql.js, WebAssembly) and zstd load only when an Anki file is used.
 */
import { db } from '../../db/db'
import type { CardCover, Flashcard, StoredFile } from '../../db/types'
import { newId, nowIso, toDateKey } from '../../lib/util'
import { cleanBoxes } from './cards'
import { addDays } from 'date-fns'

// ---- SQLite (sql.js) and zstd, loaded on first use

type SqlJs = import('sql.js').SqlJsStatic
let sqlP: Promise<SqlJs> | null = null
async function sqlite(): Promise<SqlJs> {
  if (!sqlP)
    sqlP = (async () => {
      const init = (await import('sql.js')).default
      const inNode = typeof process !== 'undefined' && !!process.versions?.node && typeof window === 'undefined'
      if (inNode || (typeof process !== 'undefined' && process.env?.VITEST)) return init()
      // the browser build of sql.js and its WebAssembly, bundled with the app (no network)
      const url = (await import('sql.js/dist/sql-wasm-browser.wasm?url')).default
      return init({ locateFile: () => url })
    })()
  return sqlP
}

const isZstd = (b: Uint8Array) => b.length > 4 && b[0] === 0x28 && b[1] === 0xb5 && b[2] === 0x2f && b[3] === 0xfd
async function unzstd(b: Uint8Array): Promise<Uint8Array> {
  const { decompress } = await import('fzstd')
  return decompress(b)
}

// ---- tiny protobuf reader (new-style media map, notetype / template configs)

type PbField = { no: number; wire: number; v: number | Uint8Array }
function readPb(buf: Uint8Array): PbField[] {
  const out: PbField[] = []
  let i = 0
  const varint = () => {
    let r = 0
    let mul = 1
    for (;;) {
      const b = buf[i++]
      r += (b & 0x7f) * mul
      if (!(b & 0x80) || i >= buf.length) break
      mul *= 128
    }
    return r
  }
  while (i < buf.length) {
    const key = varint()
    const no = Math.floor(key / 8)
    const wire = key & 7
    if (wire === 0) out.push({ no, wire, v: varint() })
    else if (wire === 2) {
      const len = varint()
      out.push({ no, wire, v: buf.subarray(i, i + len) })
      i += len
    } else if (wire === 1) i += 8
    else if (wire === 5) i += 4
    else break
  }
  return out
}
const pbStr = (f: PbField[], no: number) => {
  const x = f.find((y) => y.no === no && y.wire === 2)
  return x ? new TextDecoder().decode(x.v as Uint8Array) : ''
}
const pbInt = (f: PbField[], no: number) => {
  const x = f.find((y) => y.no === no && y.wire === 0)
  return x ? (x.v as number) : 0
}

// ---- notes → text

function mediaName(src: string) {
  const s = src.replace(/&quot;/g, '"').replace(/&#39;|&apos;/g, "'").replace(/&amp;/g, '&')
  try {
    return decodeURIComponent(s)
  } catch {
    return s
  }
}

const letter = (n: number) => (n > 0 && n <= 0x10ffff ? String.fromCodePoint(n) : '')

/** Anki HTML → Orbit's plain text: line breaks and list bullets kept, pictures and sounds taken out */
export function htmlToText(html: string): { text: string; images: string[]; sounds: string[] } {
  const images: string[] = []
  const sounds: string[] = []
  let s = html
    .replace(/\[sound:([^\]]+)\]/g, (_m, f: string) => (sounds.push(f.trim()), ''))
    // (names with spaces, quotes around them, or a % that isn't an address's)
    .replace(/<img[^>]*?\ssrc\s*=\s*(?:"([^"]*)"|'([^']*)'|([^"' >]+))[^>]*>/gi, (_m, a?: string, b?: string, c?: string) => (images.push(mediaName(a ?? b ?? c ?? '')), ''))
    .replace(/<\s*(script|style)[^>]*>[\s\S]*?<\/\s*\1\s*>/gi, '')
    .replace(/<\s*br\s*\/?>/gi, '\n')
    .replace(/<\s*li[^>]*>/gi, '\n• ')
    .replace(/<\s*\/\s*(div|p|li|ul|ol|h\d|tr|table)\s*>/gi, '\n')
    .replace(/<\s*(div|p|ul|ol|h\d|tr|table)[^>]*>/gi, '\n')
    .replace(/<[^>]+>/g, '')
  s = s
    .replace(/&nbsp;/g, ' ')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&#(\d+);/g, (_m, n: string) => letter(Number(n)))
    .replace(/&#x([0-9a-f]+);/gi, (_m, n: string) => letter(parseInt(n, 16)))
    .replace(/&amp;/g, '&')
  s = s
    .split('\n')
    .map((l) => l.replace(/[ \t]+/g, ' ').trim())
    .join('\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim()
  return { text: s, images, sounds }
}

/** {{Field}}, {{text:Field}}, {{#Field}}…{{/Field}}, {{^Field}}…{{/Field}}, {{FrontSide}} */
export function renderTemplate(tpl: string, fields: Record<string, string>, frontSide = ''): string {
  let s = tpl
  // sections, innermost first
  for (let k = 0; k < 8; k++) {
    const before = s
    s = s.replace(/\{\{([#^])\s*([^}]+?)\s*\}\}([\s\S]*?)\{\{\/\s*\2\s*\}\}/g, (_m, kind: string, name: string, body: string) => {
      const has = htmlToText(fields[name] ?? '').text !== '' || /<img/i.test(fields[name] ?? '')
      return (kind === '#') === has ? body : ''
    })
    if (s === before) break
  }
  return s.replace(/\{\{\s*([^}]+?)\s*\}\}/g, (_m, ref: string) => {
    if (ref === 'FrontSide') return frontSide
    const parts = ref.split(':')
    const name = parts[parts.length - 1].trim()
    const mods = parts.slice(0, -1).map((x) => x.trim())
    if (mods.includes('type')) return ''
    if (mods.includes('cloze')) return fields[name] ?? ''
    return fields[name] ?? ''
  })
}

/** the cloze numbers in a note's text ({{c1::…}}, {{c2::…}}) */
export function clozeNumbers(text: string): number[] {
  const set = new Set<number>()
  for (const m of text.matchAll(/\{\{c(\d+)::/g)) set.add(Number(m[1]))
  return [...set].sort((a, b) => a - b)
}

/** cloze n: the question (its blanks "[…]" or "[hint]") and the answer (filled in) */
export function renderCloze(text: string, n: number): { q: string; a: string } {
  const re = /\{\{c(\d+)::([\s\S]*?)(?:::([\s\S]*?))?\}\}/g
  const q = text.replace(re, (_m, k: string, ans: string, hint?: string) => (Number(k) === n ? `[${hint ? hint : '…'}]` : ans))
  const a = text.replace(re, (_m, k: string, ans: string) => (Number(k) === n ? `[${ans}]` : ans))
  return { q, a }
}

// ---- reading a package

export interface AnkiCard {
  deck: string
  front: string
  back: string
  frontImages: string[]
  backImages: string[]
  sounds: string[]
  /** Anki's progress: interval days, ease, reps, lapses, due date (yyyy-MM-dd); null for new cards */
  progress: { interval: number; ease: number; reps: number; lapses: number; due: string } | null
  /** labels covered on the question's picture (Anki's Image Occlusion) */
  cover?: CardCover
  /** Orbit's own field: the notebook page it was made from ("<notebook id>/<page id>") */
  page?: string
}

/** a third field on exported notes, on neither side of the card: the page survives a trip through Anki */
const PAGE_FIELD = 'Orbit page'

export interface AnkiPackage {
  cards: AnkiCard[]
  decks: Array<{ name: string; count: number }>
  /** media name → bytes (only those cards use) */
  media: Map<string, Uint8Array>
}

interface Model {
  name: string
  cloze: boolean
  fields: string[]
  templates: Array<{ ord: number; q: string; a: string }>
}

/** Anki sorts names with its own order ("COLLATE unicase"), which SQLite doesn't know: some decks then couldn't be read
 *  at all ("no query solution"). Its plain order takes the same room in the file */
function plainOrder(b: Uint8Array): Uint8Array {
  const find = [...'collate unicase'].map((c) => c.charCodeAt(0))
  const put = [...'COLLATE BINARY '].map((c) => c.charCodeAt(0))
  let out = b
  // (the tables' descriptions are at the start; a big one can go on further in)
  for (let i = 0; i <= b.length - find.length; i++) {
    if ((b[i] | 32) !== 99 || (b[i + 8] | 32) !== 117) continue
    let k = 0
    while (k < find.length && (b[i + k] | 32) === find[k]) k++
    if (k < find.length) continue
    if (out === b) out = b.slice()
    out.set(put, i)
    i += find.length - 1
  }
  return out
}

/** Anki's "Image Occlusion": the shapes over a picture, one box (0…1) per number */
export function occlusionBoxes(text: string): Map<number, [number, number, number, number]> {
  const out = new Map<number, [number, number, number, number]>()
  for (const m of text.matchAll(/\{\{c(\d+)::image-occlusion:([a-z]+):([^}]*)\}\}/gi)) {
    const v: Record<string, string> = {}
    for (const part of m[3].split(':')) {
      const eq = part.indexOf('=')
      if (eq > 0) v[part.slice(0, eq)] = part.slice(eq + 1)
    }
    const num = (k: string) => Number(v[k])
    let box: [number, number, number, number]
    if (v.points) {
      const p = v.points.trim().split(/\s+/).map((x) => x.split(',').map(Number))
      const [xs, ys] = [p.map((x) => x[0]), p.map((x) => x[1])]
      box = [Math.min(...xs), Math.min(...ys), Math.max(...xs) - Math.min(...xs), Math.max(...ys) - Math.min(...ys)]
    } else if (m[2].toLowerCase() === 'ellipse') box = [num('left'), num('top'), num('rx') * 2, num('ry') * 2]
    else box = [num('left'), num('top'), num('width'), num('height')]
    if (!box.every(Number.isFinite) || box[2] <= 0 || box[3] <= 0) continue
    const n = Number(m[1])
    const had = out.get(n)
    if (had) {
      const [x, y] = [Math.min(had[0], box[0]), Math.min(had[1], box[1])]
      box = [x, y, Math.max(had[0] + had[2], box[0] + box[2]) - x, Math.max(had[1] + had[3], box[1] + box[3]) - y]
    }
    out.set(n, box)
  }
  return out
}

const deckName = (raw: string) =>
  raw
    .split(/::|\x1f/)
    .map((x) => x.trim())
    .filter(Boolean)
    .join(' · ') || 'Anki'

/** read an .apkg / .colpkg (bytes) into cards; `name` is the file name (a deck only called "Default" takes it) */
export async function readAnkiPackage(bytes: Uint8Array, name = 'Anki deck', today = new Date()): Promise<AnkiPackage> {
  const { unzipSync } = await import('fflate')
  let files: Record<string, Uint8Array>
  try {
    files = unzipSync(bytes)
  } catch {
    throw new Error('This isn’t an Anki deck (.apkg / .colpkg) Samut can open')
  }
  let col = files['collection.anki21b']
  if (col) col = await unzstd(col)
  else col = files['collection.anki21'] ?? files['collection.anki2']
  if (!col) throw new Error('No Anki collection inside this file')
  const SQL = await sqlite()
  const sdb = new SQL.Database(plainOrder(col))
  try {
    const rows = <T,>(q: string): T[] => {
      const res = sdb.exec(q)
      if (!res.length) return []
      const { columns, values } = res[0]
      return values.map((v) => Object.fromEntries(columns.map((c, i) => [c, v[i]])) as T)
    }
    const colRow = rows<{ crt: number; models: string; decks: string }>('select crt, models, decks from col')[0]
    const crt = colRow?.crt ?? Math.floor(Date.now() / 1000)
    // note types
    const models = new Map<number, Model>()
    const legacyModels = colRow?.models ? (JSON.parse(colRow.models || '{}') as Record<string, { name: string; type: number; flds: Array<{ name: string; ord: number }>; tmpls: Array<{ ord: number; qfmt: string; afmt: string }> }>) : {}
    for (const [id, m] of Object.entries(legacyModels))
      models.set(Number(id), {
        name: m.name,
        cloze: m.type === 1,
        fields: [...m.flds].sort((a, b) => a.ord - b.ord).map((f) => f.name),
        templates: m.tmpls.map((t) => ({ ord: t.ord, q: t.qfmt, a: t.afmt })),
      })
    if (!models.size) {
      // schema 18: notetypes / fields / templates tables, configs as protobuf
      const nts = rows<{ id: number; name: string; config: Uint8Array }>('select id, name, config from notetypes')
      for (const nt of nts) {
        const cfg = readPb(nt.config ?? new Uint8Array())
        const fields = rows<{ ord: number; name: string }>(`select ord, name from fields where ntid = ${nt.id} order by ord`).map((f) => f.name)
        const templates = rows<{ ord: number; config: Uint8Array }>(`select ord, config from templates where ntid = ${nt.id} order by ord`).map((t) => {
          const c = readPb(t.config ?? new Uint8Array())
          return { ord: t.ord, q: pbStr(c, 1), a: pbStr(c, 2) }
        })
        models.set(Number(nt.id), { name: nt.name, cloze: pbInt(cfg, 1) === 1, fields, templates })
      }
    }
    // decks
    const decks = new Map<number, string>()
    const legacyDecks = colRow?.decks ? (JSON.parse(colRow.decks || '{}') as Record<string, { name: string }>) : {}
    for (const [id, d] of Object.entries(legacyDecks)) decks.set(Number(id), d.name)
    if (!decks.size) for (const d of rows<{ id: number; name: string }>('select id, name from decks')) decks.set(Number(d.id), d.name)
    // media map: index → file name
    const media = new Map<string, Uint8Array>()
    const byName = new Map<string, string>() // file name → zip entry
    const mapBytes = files['media']
    if (mapBytes?.length) {
      const raw = isZstd(mapBytes) ? await unzstd(mapBytes) : mapBytes
      let json: Record<string, string> | null = null
      try {
        json = JSON.parse(new TextDecoder().decode(raw)) as Record<string, string>
      } catch {
        json = null
      }
      if (json) for (const [k, v] of Object.entries(json)) byName.set(v, k)
      else
        readPb(raw)
          .filter((f) => f.no === 1 && f.wire === 2)
          .forEach((f, i) => {
            const e = readPb(f.v as Uint8Array)
            const legacy = e.find((y) => y.no === 255 && y.wire === 0)
            byName.set(pbStr(e, 1), String(legacy ? (legacy.v as number) : i))
          })
    }
    const mediaFor = async (n: string) => {
      if (media.has(n)) return
      const entry = byName.get(n)
      const b = entry !== undefined ? files[entry] : undefined
      if (b) media.set(n, isZstd(b) ? await unzstd(b) : b)
    }
    // notes and cards
    const notes = new Map<number, { mid: number; flds: string[] }>()
    for (const n of rows<{ id: number; mid: number; flds: string }>('select id, mid, flds from notes')) notes.set(Number(n.id), { mid: Number(n.mid), flds: String(n.flds).split('\x1f') })
    const cardRows = rows<{ nid: number; did: number; odid: number; ord: number; type: number; queue: number; due: number; ivl: number; factor: number; reps: number; lapses: number }>(
      'select nid, did, odid, ord, type, queue, due, ivl, factor, reps, lapses from cards order by did, nid, ord',
    )
    const dayZero = new Date(crt * 1000)
    const out: AnkiCard[] = []
    const fileBase = name.replace(/\.(apkg|colpkg)$/i, '').trim() || 'Anki deck'
    const allDefault = cardRows.every((c) => /^default$/i.test(decks.get(Number(c.odid) || Number(c.did)) ?? 'Default'))
    const deckOf = (c: (typeof cardRows)[number]) => {
      const raw = decks.get(Number(c.odid) || Number(c.did)) ?? 'Default'
      return allDefault || /^default$/i.test(raw) ? fileBase : deckName(raw)
    }
    // progress: review cards (type 2) keep their interval and next day; learning ones are due today
    const progressOf = (c: (typeof cardRows)[number]): AnkiCard['progress'] => {
      if (Number(c.type) === 2 && Number(c.queue) !== -1)
        return { interval: Math.max(1, Number(c.ivl)), ease: Math.max(1.3, Number(c.factor) / 1000 || 2.5), reps: Math.max(1, Number(c.reps)), lapses: Number(c.lapses) || 0, due: toDateKey(addDays(dayZero, Number(c.due))) }
      if (Number(c.type) === 1 || Number(c.type) === 3) return { interval: 0, ease: Math.max(1.3, Number(c.factor) / 1000 || 2.5), reps: 0, lapses: Number(c.lapses) || 0, due: toDateKey(today) }
      return null
    }
    for (const c of cardRows) {
      const note = notes.get(Number(c.nid))
      if (!note) continue
      const m = models.get(note.mid)
      if (!m) continue
      const fields: Record<string, string> = {}
      m.fields.forEach((f, i) => (fields[f] = note.flds[i] ?? ''))
      // a picture with parts covered: this card asks for one of them
      const covered = m.fields.map((f) => fields[f]).find((x) => /::image-occlusion:/i.test(x))
      if (covered) {
        const boxes = [...occlusionBoxes(covered)].sort((a, b) => a[0] - b[0])
        const at = boxes.findIndex(([n]) => n === Number(c.ord) + 1)
        const clean = at < 0 ? null : cleanBoxes(boxes.map(([, b]) => b))
        const image = m.fields.map((f) => htmlToText(fields[f]).images[0]).find(Boolean)
        if (!clean || !image) continue
        await mediaFor(image)
        if (!media.has(image)) continue
        const say = (f: string) => htmlToText(fields[m.fields.find((x) => x.toLowerCase() === f) ?? ''] ?? '')
        out.push({ deck: deckOf(c), front: say('header').text || 'What’s covered here?', back: say('back extra').text, frontImages: [image], backImages: say('back extra').images, sounds: [], progress: progressOf(c), cover: { boxes: clean, at } })
        continue
      }
      let qHtml: string
      let aHtml: string
      if (m.cloze) {
        const n = Number(c.ord) + 1
        const tpl = m.templates[0] ?? { q: '{{cloze:Text}}', a: '{{cloze:Text}}' }
        const filled: Record<string, string> = { ...fields }
        const filledA: Record<string, string> = { ...fields }
        for (const f of m.fields)
          if (/\{\{c\d+::/.test(fields[f] ?? '')) {
            const r = renderCloze(fields[f], n)
            filled[f] = r.q
            filledA[f] = r.a
          }
        qHtml = renderTemplate(tpl.q, filled)
        aHtml = renderTemplate(tpl.a, filledA, qHtml)
      } else {
        const tpl = m.templates.find((t) => t.ord === Number(c.ord)) ?? m.templates[0]
        if (!tpl) continue
        qHtml = renderTemplate(tpl.q, fields)
        aHtml = renderTemplate(tpl.a, fields, qHtml)
      }
      // the answer side usually repeats the question first: keep what's after <hr id=answer>
      const cut = aHtml.search(/<hr[^>]*id\s*=\s*["']?answer["']?[^>]*>/i)
      if (cut >= 0 && !m.cloze) aHtml = aHtml.slice(cut).replace(/<hr[^>]*>/i, '')
      else if (cut >= 0) aHtml = aHtml.slice(cut).replace(/<hr[^>]*>/i, '')
      const q = htmlToText(qHtml)
      const a = htmlToText(aHtml)
      if (!q.text && !q.images.length) continue
      for (const f of [...q.images, ...a.images, ...q.sounds, ...a.sounds]) await mediaFor(f)
      out.push({ deck: deckOf(c), front: q.text || ' ', back: a.text || ' ', frontImages: q.images, backImages: a.images.filter((x) => !q.images.includes(x)), sounds: [...new Set([...q.sounds, ...a.sounds])], progress: progressOf(c), ...(fields[PAGE_FIELD] ? { page: htmlToText(fields[PAGE_FIELD]).text } : {}) })
    }
    const counts = new Map<string, number>()
    for (const c of out) counts.set(c.deck, (counts.get(c.deck) ?? 0) + 1)
    return { cards: out, decks: [...counts].map(([n, count]) => ({ name: n, count })), media }
  } finally {
    sdb.close()
  }
}

const mimeOf = (n: string) => {
  const e = n.split('.').pop()?.toLowerCase() ?? ''
  return (
    ({ jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', gif: 'image/gif', webp: 'image/webp', svg: 'image/svg+xml', mp3: 'audio/mpeg', m4a: 'audio/mp4', ogg: 'audio/ogg', wav: 'audio/wav' } as Record<string, string>)[e] ?? 'application/octet-stream'
  )
}

/** put an Anki package's cards into Orbit; `into` = one deck for all (otherwise Anki's decks); chunked, with progress */
export async function importAnkiCards(
  pkg: AnkiPackage,
  opts: { keepProgress: boolean; into?: string },
  onProgress?: (done: number, total: number) => void,
): Promise<{ added: number; decks: string[] }> {
  const now = nowIso()
  const fileIds = new Map<string, string>()
  const fileRows: StoredFile[] = []
  for (const [n, b] of pkg.media) {
    const id = newId()
    fileIds.set(n, id)
    fileRows.push({ id, name: n, type: mimeOf(n), size: b.length, blob: new Blob([b as BlobPart], { type: mimeOf(n) }), createdAt: now })
  }
  for (let i = 0; i < fileRows.length; i += 50) await db.files.bulkAdd(fileRows.slice(i, i + 50))
  const today = toDateKey()
  const ids = (xs: string[]) => xs.map((x) => fileIds.get(x)).filter((x): x is string => !!x)
  // the page a card came from, when that notebook is here (a classmate's deck: it isn't)
  const pages = new Set<string>()
  for (const id of new Set(pkg.cards.flatMap((c) => (c.page ? [c.page.split('/')[0]] : [])))) for (const p of (await db.documents.get(id))?.pages ?? []) pages.add(`${id}/${p.id}`)
  const from = (page?: string) => (page && pages.has(page) ? { documentId: page.split('/')[0], pageId: page.split('/')[1] } : {})
  const rows: Flashcard[] = pkg.cards.map((c, i) => {
    const at = new Date(Date.parse(now) + i).toISOString()
    const p = opts.keepProgress ? c.progress : null
    return {
      id: newId(),
      deck: opts.into?.trim() || c.deck,
      front: c.front,
      back: c.back,
      due: p?.due ?? today,
      interval: p?.interval ?? 0,
      ease: p?.ease ?? 2.5,
      reps: p?.reps ?? 0,
      lapses: p?.lapses ?? 0,
      createdAt: at,
      updatedAt: at,
      source: 'anki',
      ...(c.frontImages.length ? { frontImages: ids(c.frontImages) } : {}),
      ...(c.backImages.length ? { backImages: ids(c.backImages) } : {}),
      ...(c.cover && c.frontImages.some((x) => fileIds.has(x)) ? { cover: c.cover } : {}),
      ...(c.sounds.length ? { audio: ids(c.sounds) } : {}),
      ...from(c.page),
    }
  })
  for (let i = 0; i < rows.length; i += 500) {
    await db.cards.bulkAdd(rows.slice(i, i + 500))
    onProgress?.(Math.min(rows.length, i + 500), rows.length)
    // let the page breathe between chunks
    await new Promise((r) => setTimeout(r, 0))
  }
  return { added: rows.length, decks: [...new Set(rows.map((r) => r.deck))] }
}

// ---- writing an .apkg

const SCHEMA = `
CREATE TABLE col (id integer primary key, crt integer not null, mod integer not null, scm integer not null, ver integer not null, dty integer not null, usn integer not null, ls integer not null, conf text not null, models text not null, decks text not null, dconf text not null, tags text not null);
CREATE TABLE notes (id integer primary key, guid text not null, mid integer not null, mod integer not null, usn integer not null, tags text not null, flds text not null, sfld integer not null, csum integer not null, flags integer not null, data text not null);
CREATE TABLE cards (id integer primary key, nid integer not null, did integer not null, ord integer not null, mod integer not null, usn integer not null, type integer not null, queue integer not null, due integer not null, ivl integer not null, factor integer not null, reps integer not null, lapses integer not null, left integer not null, odue integer not null, odid integer not null, flags integer not null, data text not null);
CREATE TABLE revlog (id integer primary key, cid integer not null, usn integer not null, ease integer not null, ivl integer not null, lastIvl integer not null, factor integer not null, time integer not null, type integer not null);
CREATE TABLE graves (usn integer not null, oid integer not null, type integer not null);
CREATE INDEX ix_notes_usn on notes (usn);
CREATE INDEX ix_cards_usn on cards (usn);
CREATE INDEX ix_revlog_usn on revlog (usn);
CREATE INDEX ix_cards_nid on cards (nid);
CREATE INDEX ix_cards_sched on cards (did, queue, due);
CREATE INDEX ix_revlog_cid on revlog (cid);
CREATE INDEX ix_notes_csum on notes (csum);
`

const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/\n/g, '<br>')

async function sha1Int(text: string): Promise<number> {
  const h = new Uint8Array(await crypto.subtle.digest('SHA-1', new TextEncoder().encode(text)))
  return ((h[0] << 24) >>> 0) + (h[1] << 16) + (h[2] << 8) + h[3]
}

/** a picture with its labels covered, the asked one in colour (PNG); null where pictures can't be drawn */
async function coveredPicture(blob: Blob, cover: CardCover): Promise<Uint8Array | null> {
  try {
    const img = await createImageBitmap(blob)
    const cv = document.createElement('canvas')
    cv.width = img.width
    cv.height = img.height
    const g = cv.getContext('2d')
    if (!g) return null
    g.drawImage(img, 0, 0)
    cover.boxes.forEach(([x, y, w, h], i) => {
      g.fillStyle = i === cover.at ? '#0a84ff' : '#c9ccd1'
      g.fillRect(x * cv.width, y * cv.height, w * cv.width, h * cv.height)
    })
    const out = await new Promise<Blob | null>((r) => cv.toBlob(r, 'image/png'))
    return out ? new Uint8Array(await out.arrayBuffer()) : null
  } catch {
    return null
  }
}

/** a deck as an Anki .apkg (Basic notes "Front"/"Back", pictures included) */
export async function exportAnkiDeck(deck: string): Promise<File> {
  const cards = await db.cards.where('deck').equals(deck).sortBy('createdAt')
  const SQL = await sqlite()
  const sdb = new SQL.Database()
  try {
    sdb.run(SCHEMA)
    const nowS = Math.floor(Date.now() / 1000)
    const mid = 1700000000000 + Math.floor(Math.random() * 1e6)
    const did = mid + 7
    const withPages = cards.some((c) => c.documentId && c.pageId)
    const model = {
      [mid]: {
        id: mid,
        name: 'Orbit Basic',
        type: 0,
        mod: nowS,
        usn: -1,
        sortf: 0,
        did,
        tmpls: [{ name: 'Card 1', ord: 0, qfmt: '{{Front}}', afmt: '{{FrontSide}}\n\n<hr id=answer>\n\n{{Back}}', did: null, bqfmt: '', bafmt: '' }],
        flds: [
          { name: 'Front', ord: 0, sticky: false, rtl: false, font: 'Arial', size: 20, media: [] },
          { name: 'Back', ord: 1, sticky: false, rtl: false, font: 'Arial', size: 20, media: [] },
          ...(withPages ? [{ name: PAGE_FIELD, ord: 2, sticky: false, rtl: false, font: 'Arial', size: 12, media: [] }] : []),
        ],
        css: '.card { font-family: arial; font-size: 20px; text-align: center; color: black; background-color: white; }',
        latexPre: '\\documentclass[12pt]{article}\n\\special{papersize=3in,5in}\n\\usepackage[utf8]{inputenc}\n\\usepackage{amssymb,amsmath}\n\\pagestyle{empty}\n\\setlength{\\parindent}{0in}\n\\begin{document}\n',
        latexPost: '\\end{document}',
        latexsvg: false,
        tags: [],
        vers: [],
        req: [[0, 'any', [0]]],
      },
    }
    const deckJson = (id: number, name: string) => ({ id, name, mod: nowS, usn: -1, lrnToday: [0, 0], revToday: [0, 0], newToday: [0, 0], timeToday: [0, 0], collapsed: false, browserCollapsed: false, desc: '', dyn: 0, conf: 1, extendNew: 10, extendRev: 50 })
    const decks = { 1: deckJson(1, 'Default'), [did]: deckJson(did, deck.replace(/ · /g, '::')) }
    const dconf = {
      1: {
        id: 1,
        name: 'Default',
        replayq: true,
        lapse: { delays: [10], mult: 0, minInt: 1, leechFails: 8, leechAction: 0 },
        rev: { perDay: 200, ease4: 1.3, fuzz: 0.05, minSpace: 1, ivlFct: 1, maxIvl: 36500, bury: false, hardFactor: 1.2 },
        timer: 0,
        maxTaken: 60,
        usn: 0,
        new: { delays: [1, 10], ints: [1, 4, 7], initialFactor: 2500, separate: true, order: 1, perDay: 20, bury: false },
        mod: 0,
        autoplay: true,
        dyn: false,
      },
    }
    const conf = { nextPos: cards.length + 1, estTimes: true, activeDecks: [1], sortType: 'noteFld', timeLim: 0, sortBackwards: false, addToCur: true, curDeck: 1, newBury: true, newSpread: 0, dueCounts: true, curModel: String(mid), collapseTime: 1200 }
    const dayStart = Math.floor(new Date(new Date().toDateString()).getTime() / 1000)
    sdb.run('insert into col values (1, ?, ?, ?, 11, 0, 0, 0, ?, ?, ?, ?, ?)', [dayStart, nowS * 1000, nowS * 1000, JSON.stringify(conf), JSON.stringify(model), JSON.stringify(decks), JSON.stringify(dconf), '{}'])
    // media: picture files named 0, 1, 2… with a JSON map
    const media: Record<string, string> = {}
    const zipFiles: Record<string, Uint8Array> = {}
    const mediaName = async (fileId: string) => {
      const f = await db.files.get(fileId)
      if (!f) return null
      const n = f.name && !Object.values(media).includes(f.name) ? f.name : `${fileId}.${f.type.split('/')[1] ?? 'bin'}`
      const k = String(Object.keys(media).length)
      media[k] = n
      zipFiles[k] = new Uint8Array(await f.blob.arrayBuffer())
      return n
    }
    let i = 0
    for (const c of cards) {
      const nid = Date.now() * 1000 + i
      const pics = async (ids?: string[]) => {
        let s = ''
        for (const id of ids ?? []) {
          const n = await mediaName(id)
          if (n) s += `<br><img src="${n}">`
        }
        return s
      }
      let front = esc(c.front)
      let back = esc(c.back)
      if (c.cover && c.frontImages?.length) {
        // covered labels: the boxes are drawn into the question's picture; the answer has the whole one
        const f = await db.files.get(c.frontImages[0])
        const png = f && (await coveredPicture(f.blob, c.cover))
        if (png) {
          const k = String(Object.keys(media).length)
          media[k] = `${c.id}-covered.png`
          zipFiles[k] = png
          front += `<br><img src="${media[k]}">`
        }
        back += await pics(c.frontImages)
      } else front += await pics(c.frontImages)
      back += await pics(c.backImages)
      for (const id of c.audio ?? []) {
        const n = await mediaName(id)
        if (n) back += `[sound:${n}]`
      }
      const guid = newId().slice(0, 10)
      sdb.run('insert into notes values (?, ?, ?, ?, -1, ?, ?, ?, ?, 0, ?)', [nid, guid, mid, nowS, '', `${front}\x1f${back}${withPages ? `\x1f${c.documentId && c.pageId ? `${c.documentId}/${c.pageId}` : ''}` : ''}`, c.front, await sha1Int(c.front), ''])
      // progress goes with it: a card Orbit has learnt is a review card in Anki
      const learnt = c.interval > 0 && c.reps > 0
      const dueDays = learnt ? Math.max(0, Math.round((Date.parse(c.due) - dayStart * 1000) / 864e5)) : i + 1
      sdb.run('insert into cards values (?, ?, ?, 0, ?, -1, ?, ?, ?, ?, ?, ?, ?, 0, 0, 0, 0, ?)', [nid + 1, nid, did, nowS, learnt ? 2 : 0, learnt ? 2 : 0, dueDays, learnt ? c.interval : 0, learnt ? Math.round(c.ease * 1000) : 0, c.reps, c.lapses, ''])
      i++
    }
    const col = sdb.export()
    const { zipSync } = await import('fflate')
    const zipped = zipSync({ 'collection.anki2': col, media: new TextEncoder().encode(JSON.stringify(media)), ...zipFiles }, { level: 6 })
    const base = deck.replace(/[\\/:*?"<>|]+/g, ' ').replace(/\s+/g, ' ').trim() || 'Deck'
    return new File([zipped as BlobPart], `${base}.apkg`, { type: 'application/octet-stream' })
  } finally {
    sdb.close()
  }
}
