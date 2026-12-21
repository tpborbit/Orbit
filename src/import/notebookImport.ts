/* Open Notability (.note) and GoodNotes (.goodnotes) notebooks in Orbit: pages, PDF backgrounds, pictures,
 * typed text and handwriting as editable Orbit ink. Both apps' formats are private, so this reads what was
 * worked out from real files (see formats.ts); anything it can't read is left out rather than guessed. */
import { unzipSync } from 'fflate'
import { db } from '../db/db'
import type { CanvasObject, DocPage, InkTool, OrbitDocument } from '../db/types'
import { makeObject } from '../canvas/store'
import { strokeGeometry } from '../canvas/geometry'
import { INK_PRESETS } from '../canvas/ink'
import { storeImage } from '../lib/files'
import { newId, nowIso } from '../lib/util'
import { Archive, bv41, nums, parseBplist, parsePlist, pbF32, pbFields, pbRecords, pbStr, rtfText, tpl, type TplValue } from './formats'
import { maxOf, minOf, pushAll } from '../lib/arr'
import { uniqueDocTitle } from '../db/uniqueTitle'

export const isForeignNotebook = (f: File) => /\.(note|goodnotes)$/i.test(f.name)

type Zip = Record<string, Uint8Array>

/** a stroke in page points: [x, y, x, y…] */
interface Ink {
  pts: number[]
  color: string
  width: number
  alpha: number
  /** GoodNotes' pencil (its own stroke format): kept as Orbit's pencil */
  tool?: InkTool
}

interface Built {
  title: string
  pages: DocPage[]
  objects: CanvasObject[]
  /** voice recordings: the audio is stored already, they're added to the notebook */
  recordings: Array<{ fileId: string; title: string; startedAt: number; durationMs: number }>
}

async function storeAudio(bytes: Uint8Array, name: string) {
  const id = newId()
  const blob = new Blob([bytes as BlobPart], { type: 'audio/mp4' })
  await db.files.add({ id, name, type: 'audio/mp4', size: bytes.length, blob, createdAt: nowIso() })
  return id
}

const textObject = (owner: string, z: number, x: number, y: number, w: number, h: number, text: string, fontSize: number, color = '#1d1d1f') =>
  makeObject('text', owner, z, { x, y, width: Math.max(40, w), height: Math.max(20, h) }, { variant: 'text', text, fontSize: Math.max(8, Math.round(fontSize * 10) / 10), color, fill: '', align: 'left', bold: false }) as CanvasObject

const hex2 = (n: number) => Math.max(0, Math.min(255, Math.round(n))).toString(16).padStart(2, '0')
const rgbHex = (r: number, g: number, b: number) => `#${hex2(r)}${hex2(g)}${hex2(b)}`

/** Notability's page sits 15.5 document units left of its ink and media origin: measured on real notes against
 *  Notability's own PDF exports (A4 forms and landscape slides alike, whatever the page width) */
const NB_X = 15.5

const PAPER: Record<string, [number, number]> = { a4: [595, 842], letter: [612, 792], a5: [420, 595], legal: [612, 1008], b5: [499, 709] }

/** a page's height in Notability's document coordinates: its shape at the note's page width, rounded UP to a whole
 *  unit (measured on real notes against Notability's exports: slides 959.76×540 at width 583.8 are 329 units tall,
 *  not 328.47 — without the rounding, ink drifted ~0.5 units further down on every page) */
export const nbPageHeight = (pw: number, w: number, h: number) => Math.ceil((pw * h) / w - 1e-6)

async function storePdf(bytes: Uint8Array, name: string) {
  const { openPdfBlob, readPageInfo } = await import('../pdf/pdf')
  const blob = new Blob([bytes as BlobPart], { type: 'application/pdf' })
  const pdf = await openPdfBlob(blob as File)
  const info = await readPageInfo(pdf)
  void (pdf as unknown as { destroy?: () => Promise<void> }).destroy?.()
  const id = newId()
  await db.files.add({ id, name, type: 'application/pdf', size: bytes.length, blob, createdAt: nowIso() })
  return { id, info }
}

/** what kind of picture the bytes are (camera photos are often HEIC, which used to be stored as "JPEG" and failed) */
function pictureType(b: Uint8Array): string {
  if (b[0] === 0x89 && b[1] === 0x50) return 'image/png'
  if (b[0] === 0x47 && b[1] === 0x49) return 'image/gif'
  if (b[0] === 0xff && b[1] === 0xd8) return 'image/jpeg'
  if (b[0] === 0x52 && b[1] === 0x49 && b[8] === 0x57 && b[9] === 0x45) return 'image/webp'
  const brand = String.fromCharCode(...b.subarray(4, 12))
  if (brand.startsWith('ftyp')) return /avif/.test(brand) ? 'image/avif' : 'image/heic'
  if (b[0] === 0x49 && b[1] === 0x49 && b[2] === 0x2a) return 'image/tiff'
  if (b[0] === 0x4d && b[1] === 0x4d && b[2] === 0) return 'image/tiff'
  return 'image/jpeg'
}

async function storePicture(bytes: Uint8Array, name: string) {
  const type = pictureType(bytes)
  try {
    return await storeImage(new File([bytes as BlobPart], name, { type }), name)
  } catch (e) {
    // the web view couldn't read it (some HEIC / TIFF): keep the file anyway, sized from the box it sits in;
    // the iPad's own editor draws it
    if (bytes.length > 60 * 1024 * 1024) throw e
    const id = newId()
    await db.files.add({ id, name, type, size: bytes.length, blob: new File([bytes as BlobPart], name, { type }), createdAt: nowIso() })
    return { id, width: 0, height: 0 }
  }
}

function inkObjects(owner: string, list: Ink[], z: { n: number }): CanvasObject[] {
  const out: CanvasObject[] = []
  for (const s of list) {
    if (s.pts.length < 2) continue
    const abs: number[] = []
    for (let i = 0; i < s.pts.length; i += 2) abs.push(s.pts[i], s.pts[i + 1], 0.5)
    if (abs.length === 3) abs.push(abs[0] + 0.01, abs[1], 0.5)
    const tool: InkTool = s.tool ?? (s.alpha < 0.95 ? 'highlighter' : 'ballpoint')
    const geom = strokeGeometry(abs, { tool, color: s.color, size: Math.max(0.3, s.width), opacity: tool === 'highlighter' ? Math.max(0.2, s.alpha) : INK_PRESETS[tool].opacity, pressure: false })
    out.push(makeObject('stroke', owner, z.n++, geom, geom.data) as CanvasObject)
  }
  return out
}

// ---------------- Notability ----------------

type PlistValue = import('./formats').PlistValue

async function fromNotability(zip: Zip, fileName: string, docId: string): Promise<Built> {
  const sessionPath = Object.keys(zip).find((k) => /(^|\/)Session\.plist$/.test(k))
  if (!sessionPath) throw new Error('This Notability file has no note inside.')
  const root = sessionPath.slice(0, -'Session.plist'.length)
  const a = new Archive(parseBplist(zip[sessionPath]))
  const pw = Number(a.get(a.withKey('pageWidthInDocumentCoordsKey')[0]?.pageWidthInDocumentCoordsKey)) || 574
  const layoutHolder = a.withKey('pageLayoutArray').find((o) => 'documentPaperAttributes' in o) ?? a.withKey('pageLayoutArray')[0]
  const paperAttrs = a.obj(layoutHolder?.documentPaperAttributes)
  const paperKey = (a.str(paperAttrs?.paperSize) ?? 'letter').toLowerCase()
  let [paperW, paperH] = PAPER[paperKey] ?? PAPER.letter
  if (a.str(paperAttrs?.paperOrientation) === 'landscape') [paperW, paperH] = [paperH, paperW]

  // the pages: a PDF page or blank paper, stacked top to bottom in "document" coordinates
  const pdfs = new Map<string, { id: string; info: Array<{ width: number; height: number; rotation: number }> }>()
  const layout = a.array(layoutHolder?.pageLayoutArray).map((p) => a.dict(p))
  const pages: DocPage[] = []
  const tops: number[] = []
  const scale: number[] = []
  let y = 0
  for (const p of layout) {
    const fn = a.str(p.kPageLayoutPDFFileNameKey)
    const idx = Number(a.get(p.kPageLayoutPDFPageNumberKey)) - 1
    let page: DocPage | null = null
    if (fn && zip[`${root}PDFs/${fn}`]) {
      if (!pdfs.has(fn)) pdfs.set(fn, await storePdf(zip[`${root}PDFs/${fn}`], fn))
      const f = pdfs.get(fn)!
      const info = f.info[idx]
      if (info) page = { id: newId(), source: { kind: 'pdf', index: idx, fileId: f.id }, width: info.width, height: info.height, rotation: info.rotation }
    }
    page ??= { id: newId(), source: { kind: 'template', template: 'blank' }, width: paperW, height: paperH, rotation: 0 }
    pages.push(page)
    tops.push(y)
    scale.push(page.width / pw)
    // PDF pages: rounded up like Notability's own layout; its blank paper is not (measured on a form with both)
    y += page.source.kind === 'pdf' ? nbPageHeight(pw, page.width, page.height) : (pw * page.height) / page.width
  }

  // handwriting
  const ink: Ink[][] = pages.map(() => [])
  // the note itself (not a text box's own text store): its handwriting and typed text
  const media = a.withKey('mediaObjects').find((o) => Array.isArray(a.array(o.mediaObjects)) && a.array(o.mediaObjects).length) ?? a.withKey('mediaObjects')[0]
  const boxStores = new Set(a.withKey('textStore').map((m) => a.obj(m.textStore)))
  const mainNote = a.withKey('NBAttributedBackingString').find((o) => !boxStores.has(o)) ?? null
  const cur = a.obj(a.obj(mainNote?.['Handwriting Overlay'])?.SpatialHash) ?? a.withKey('curvespoints').sort((x, y) => Number(a.get(y.numcurves)) - Number(a.get(x.numcurves)))[0]
  const extra = (doc: number) => {
    // past the last page (older notes have no page list): add blank pages as needed
    while (doc >= y) {
      pages.push({ id: newId(), source: { kind: 'template', template: 'blank' }, width: paperW, height: paperH, rotation: 0 })
      tops.push(y)
      scale.push(paperW / pw)
      ink.push([])
      y += (pw * paperH) / paperW
    }
  }
  if (cur) {
    const counts = a.bytes(cur.curvesnumpoints)
    const pts = a.bytes(cur.curvespoints)
    const widths = a.bytes(cur.curveswidth)
    const colors = a.bytes(cur.curvescolors)
    if (counts && pts) {
      const n = counts.length / 4
      const cv = new DataView(counts.buffer, counts.byteOffset, counts.byteLength)
      const pv = new DataView(pts.buffer, pts.byteOffset, pts.byteLength)
      const wv = widths ? new DataView(widths.buffer, widths.byteOffset, widths.byteLength) : null
      let k = 0
      for (let c = 0; c < n; c++) {
        const np = cv.getInt32(c * 4, true)
        const xs: number[] = []
        for (let j = 0; j < np && (k + j) * 8 + 8 <= pts.length; j++) xs.push(pv.getFloat32((k + j) * 8, true), pv.getFloat32((k + j) * 8 + 4, true))
        k += np
        if (!xs.length) continue
        extra(xs[1])
        let pi = 0
        while (pi + 1 < tops.length && xs[1] >= tops[pi + 1]) pi++
        const s = scale[pi]
        const local: number[] = []
        for (let j = 0; j < xs.length; j += 2) local.push((xs[j] + NB_X) * s, (xs[j + 1] - tops[pi]) * s)
        const col = colors ? colors.subarray(c * 4, c * 4 + 4) : new Uint8Array([0, 0, 0, 255])
        ink[pi].push({ pts: local, color: rgbHex(col[0], col[1], col[2]), alpha: col[3] / 255, width: (wv ? wv.getFloat32(c * 4, true) : 1) * s })
      }
    }
  }

  const objects: CanvasObject[] = []
  const z = { n: 1 }
  // pictures
  for (const m of a.array(media?.mediaObjects).map((x) => a.obj(x))) {
    if (!m || !('documentOrigin' in m)) continue
    const [x, yy] = nums(a.str(m.documentOrigin))
    const [w, h] = nums(a.str(m.unscaledContentSize))
    const fig = a.obj(m.figure)
    const bg = a.obj(fig?.FigureBackgroundObjectKey)
    const snap = a.obj(bg?.kImageObjectSnapshotKey)
    const rel = a.str(snap?.relativePath)
    const bytes = rel ? zip[root + rel] : undefined
    if (!bytes || !(w > 0 && h > 0)) continue
    extra(yy)
    let pi = 0
    while (pi + 1 < tops.length && yy >= tops[pi + 1]) pi++
    const s = scale[pi]
    // the visible part of the picture, in its own pixels ({{x, y}, {w, h}}); the box shows only that part
    const [cx, cy, cw, ch] = nums(a.str(fig?.FigureCropRectKey))
    try {
      const img = await storePicture(bytes, rel!.split('/').pop() || 'Picture.jpg')
      const nw = img.width || 0
      const nh = img.height || 0
      const whole = nw > 0 && nh > 0 && Math.abs(cx) < 1 && Math.abs(cy) < 1 && Math.abs(cw - nw) < 2 && Math.abs(ch - nh) < 2
      const crop = cw > 0 && ch > 0 && !whole ? { x: cx, y: cy, width: cw, height: ch } : undefined
      objects.push(
        makeObject('image', `${docId}:${pages[pi].id}`, z.n++, { x: (x + NB_X) * s, y: (yy - tops[pi]) * s, width: w * s, height: h * s, rotation: Number(a.get(m.rotationDegrees)) || 0 }, {
          fileId: img.id,
          naturalWidth: nw || (crop ? Math.round(cx + cw) : 0),
          naturalHeight: nh || (crop ? Math.round(cy + ch) : 0),
          ...(crop ? { crop } : {}),
        }) as CanvasObject,
      )
    } catch {
      /* a picture that won't open is skipped */
    }
  }
  // typed text: the note's own text (top of the first page) and text boxes
  const textOf = (store: Record<string, PlistValue> | null) => {
    const as = a.dict(store?.attributedString)
    const text = (a.str(as.stringKey) ?? '').replace(/\uFFFC/g, '').trim()
    // the first run's font size and colour
    const run = a.dict(a.array(as.subRangesKey)[0])
    const font = a.dict(run.subRangeFontKey)
    const size = Object.values(font).map((v) => a.get(v)).find((v): v is number => typeof v === 'number') ?? 16
    const rgb = nums(a.str(run.subRangeColorCrossPlatformKey))
    const color = rgb.length >= 3 ? rgbHex(rgb[0] * 255, rgb[1] * 255, rgb[2] * 255) : '#1d1d1f'
    return { text, size, color }
  }
  const main = textOf(mainNote)
  if (main.text && pages[0]) {
    const s0 = scale[0]
    objects.push(textObject(`${docId}:${pages[0].id}`, z.n++, 24 * s0, 24 * s0, (pw - 48) * s0, Math.min(main.text.split('\n').length * 24, 600) * s0, main.text, main.size * s0, main.color))
  }
  for (const m of a.array(media?.mediaObjects).map((x) => a.obj(x))) {
    if (!m || !('textStore' in m)) continue
    const t = textOf(a.obj(m.textStore))
    if (!t.text) continue
    const [x, yy] = nums(a.str(m.documentOrigin))
    const [w, h] = nums(a.str(m.unscaledContentSize))
    extra(yy)
    let pi = 0
    while (pi + 1 < tops.length && yy >= tops[pi + 1]) pi++
    const s = scale[pi]
    objects.push(textObject(`${docId}:${pages[pi].id}`, z.n++, (x + NB_X) * s, (yy - tops[pi]) * s, w * s, h * s, t.text, t.size * s, t.color))
  }
  pages.forEach((p, i) => pushAll(objects, inkObjects(`${docId}:${p.id}`, ink[i], z)))
  if (!pages.length) pages.push({ id: newId(), source: { kind: 'template', template: 'blank' }, width: paperW, height: paperH, rotation: 0 })

  // voice recordings
  const recordings: Built['recordings'] = []
  const lib = zip[`${root}Recordings/library.plist`]
  if (lib) {
    try {
      const recs = ((parsePlist(lib) as Record<string, PlistValue>)?.recordings ?? {}) as Record<string, Record<string, PlistValue>>
      for (const r of Object.values(recs)) {
        const path = typeof r.filepath === 'string' ? r.filepath : ''
        const bytes = zip[`${root}Recordings/${path}`]
        if (!bytes) continue
        const name = (typeof r.userFacingName === 'string' && r.userFacingName) || (typeof r.name === 'string' && r.name) || 'Recording'
        const started = r.createddate instanceof Date ? r.createddate.getTime() : Date.now()
        recordings.push({ fileId: await storeAudio(bytes, path), title: name, startedAt: started, durationMs: Math.round(Number(r.duration ?? 0) * 1000) })
      }
    } catch {
      /* recordings that can't be read are left out */
    }
  }
  return { title: root.replace(/\/$/, '').split('/').pop() || fileName.replace(/\.note$/i, ''), pages, objects, recordings }
}

// ---------------- GoodNotes ----------------

const nextId = (id: string) => {
  // a page's content file is named after the page id + 1 (last group, as a hex number)
  const i = id.lastIndexOf('-')
  const last = id.slice(i + 1)
  const n = (BigInt('0x' + last) + 1n) % (1n << BigInt(last.length * 4))
  return id.slice(0, i + 1) + n.toString(16).toUpperCase().padStart(last.length, '0')
}

function quadPoints(out: number[], x0: number, y0: number, cx: number, cy: number, x1: number, y1: number) {
  const n = Math.max(2, Math.min(10, Math.ceil(Math.hypot(x1 - x0, y1 - y0) / 2)))
  for (let i = 1; i <= n; i++) {
    const t = i / n
    const u = 1 - t
    out.push(u * u * x0 + 2 * u * t * cx + t * t * x1, u * u * y0 + 2 * u * t * cy + t * t * y1)
  }
}

async function fromGoodNotes(zip: Zip, fileName: string, docId: string): Promise<Built> {
  const evPath = Object.keys(zip).find((k) => /(^|\/)index\.events\.pb$/.test(k))
  if (!evPath) throw new Error('This GoodNotes file has no pages inside.')
  const root = evPath.slice(0, -'index.events.pb'.length)
  const files = new Map<string, string>()
  const papers = new Map<string, { att: string | null; page: number; w: number; h: number }>()
  const pageDefs = new Map<string, { paper: string; key: string }>()
  const deleted = new Set<string>()
  const audio: Array<{ att: string; created: number; units: number }> = []
  let title = ''
  for (const r of pbRecords(zip[evPath])) {
    const d = pbFields(r)
    const one = (f: number) => d.get(f)?.[0]
    if (d.has(6)) {
      const e = pbFields(one(6))
      files.set(pbStr(e.get(1)?.[0]), pbStr(e.get(2)?.[0]))
    }
    if (d.has(2) && d.size === 2) {
      const e = pbFields(one(2))
      const sz = pbFields(e.get(8)?.[0])
      if (sz.size) papers.set(pbStr(e.get(2)?.[0]), { att: e.has(4) ? pbStr(e.get(4)![0]) : null, page: Number(e.get(5)?.[0] ?? 1), w: pbF32(sz.get(1)?.[0]), h: pbF32(sz.get(2)?.[0]) })
    }
    if (d.has(54)) {
      const e = pbFields(one(54))
      pageDefs.set(pbStr(e.get(2)?.[0]), { paper: pbStr(pbFields(e.get(3)?.[0]).get(1)?.[0]), key: pbStr(pbFields(e.get(4)?.[0]).get(1)?.[0]) })
    }
    if (d.has(55)) {
      const e = pbFields(one(55))
      const p = pageDefs.get(pbStr(e.get(2)?.[0]))
      if (p) p.key = pbStr(pbFields(e.get(3)?.[0]).get(1)?.[0])
    }
    if (d.has(56)) {
      const e = pbFields(one(56))
      if (Number(pbFields(e.get(3)?.[0]).get(1)?.[0]) === 1) deleted.add(pbStr(e.get(2)?.[0]))
    }
    if (d.has(160)) {
      // a voice recording: its audio attachment, length (1/705600000 s) and when it was made
      const e = pbFields(one(160))
      const created = e.get(10)?.[0]
      audio.push({ att: pbStr(e.get(2)?.[0]), units: Number(e.get(4)?.[0] ?? 0), created: created instanceof Uint8Array && created.length === 8 ? new DataView(created.buffer, created.byteOffset, 8).getFloat64(0, true) : Date.now() })
    }
    if (d.has(30) || d.has(31)) {
      const name = pbStr(pbFields(pbFields(one(d.has(31) ? 31 : 30)).get(2)?.[0]).get(1)?.[0])
      if (name) title = name
    }
  }
  // a picture or paper: through GoodNotes' list of attachments, or stored under its own id (newer files)
  const attachment = (id: string | null) => {
    if (!id) return undefined
    return (files.has(id) ? zip[`${root}attachments/${files.get(id)}`] : undefined) ?? zip[`${root}attachments/${id}`] ?? zip[`${root}attachments/${id.toLowerCase()}`] ?? zip[`${root}attachments/${id.toUpperCase()}`]
  }

  const order = [...pageDefs.entries()].filter(([id]) => !deleted.has(id)).sort((x, y) => (x[1].key < y[1].key ? -1 : x[1].key > y[1].key ? 1 : 0))
  const pdfs = new Map<string, { id: string; info: Array<{ width: number; height: number; rotation: number }> }>()
  const pages: DocPage[] = []
  const objects: CanvasObject[] = []
  const z = { n: 1 }
  for (const [pid, def] of order) {
    const paper = papers.get(def.paper) ?? { att: null, page: 1, w: 595, h: 842 }
    const bg = attachment(paper.att)
    let page: DocPage | null = null
    if (bg && bg[0] === 0x25 && bg[1] === 0x50) {
      // a PDF page (a document you imported, or GoodNotes' own paper template)
      if (!pdfs.has(paper.att!)) pdfs.set(paper.att!, await storePdf(bg, fileName.replace(/\.goodnotes$/i, '') + '.pdf'))
      const f = pdfs.get(paper.att!)!
      const info = f.info[paper.page - 1]
      if (info) page = { id: newId(), source: { kind: 'pdf', index: paper.page - 1, fileId: f.id }, width: info.width, height: info.height, rotation: info.rotation }
    }
    page ??= { id: newId(), source: { kind: 'template', template: 'blank' }, width: 595, height: Math.round((595 * paper.h) / Math.max(1, paper.w)), rotation: 0 }
    pages.push(page)
    const k = page.width / Math.max(1, paper.w)
    const owner = `${docId}:${page.id}`
    if (bg && bg[0] !== 0x25) {
      // a picture as the paper
      try {
        const img = await storePicture(bg, 'Page.jpg')
        objects.push(makeObject('image', owner, z.n++, { x: 0, y: 0, width: page.width, height: page.height }, { fileId: img.id, naturalWidth: img.width, naturalHeight: img.height }) as CanvasObject)
      } catch {
        /* skipped */
      }
    }

    const notes = zip[`${root}notes/${nextId(pid)}`]
    if (!notes) continue
    // the page's items, latest version of each; "removed" marks (field 3 = 1) hide erased ones
    const removed = new Set<string>()
    const strokes = new Map<string, { vals: TplValue[]; rgba: number[]; gone: boolean; dx: number; dy: number }>()
    // GoodNotes' shapes (held / shape tool): circles and ellipses, lines and polygons
    const gnShapes = new Map<string, { ellipse?: { cx: number; cy: number; rx: number; ry: number; rot: number }; pts?: number[]; width: number; rgba: number[]; gone: boolean; dx: number; dy: number }>()
    const pictures = new Map<string, { att: string; x: number; y: number; w: number; h: number; gone: boolean }>()
    const texts = new Map<string, { rtf: string; x: number; y: number; w: number; h: number; gone: boolean; fill: string }>()
    const rect = (b: number | Uint8Array | undefined) => {
      const r = pbFields(b)
      const o = pbFields(r.get(1)?.[0])
      const s = pbFields(r.get(2)?.[0])
      return { x: pbF32(o.get(1)?.[0]), y: pbF32(o.get(2)?.[0]), w: pbF32(s.get(1)?.[0]), h: pbF32(s.get(2)?.[0]) }
    }
    // newer GoodNotes: a picture names an image id (field 4); a record of its own ties that id (field 4) to
    // the attachment file (field 7)
    const imageFiles = new Map<string, string>()
    for (const r of pbRecords(notes)) {
      const d = pbFields(r)
      const ref = d.get(4)?.[0]
      const file = d.get(7)?.[0]
      if (d.has(1) && ref instanceof Uint8Array && file instanceof Uint8Array && !d.has(3)) {
        const id = pbStr(ref)
        const f = pbStr(file)
        if (/^[0-9A-F-]{36}$/i.test(id) && /^[0-9A-F-]{36}$/i.test(f)) imageFiles.set(id, f)
      }
    }
    for (const r of pbRecords(notes)) {
      const d = pbFields(r)
      if (d.has(1) && d.has(2)) {
        if (Number(d.get(3)?.[0]) === 1) removed.add(pbStr(d.get(1)![0]))
        continue
      }
      try {
        if (d.has(7)) {
          const e = pbFields(d.get(7)![0])
          const c = pbFields(e.get(4)?.[0])
          const rgba = [1, 2, 3, 4].map((f) => (c.has(f) ? pbF32(c.get(f)![0]) : f === 4 ? 1 : 0))
          // moved with the lasso: the whole item is offset by field 6 (x, y)
          const off = pbFields(e.get(6)?.[0])
          const dx = off.has(1) ? pbF32(off.get(1)![0]) : 0
          const dy = off.has(2) ? pbF32(off.get(2)![0]) : 0
          const gone = Number(e.get(14)?.[0]) === 1
          const sh = e.get(9)?.[0]
          if (sh instanceof Uint8Array && sh.length) {
            const g = pbFields(sh)
            const width = g.has(15) ? pbF32(g.get(15)![0]) : 2
            const pt = (b: number | Uint8Array | undefined) => {
              const q = pbFields(b)
              return [pbF32(q.get(1)?.[0]), pbF32(q.get(2)?.[0])]
            }
            if (g.has(4)) {
              const el = pbFields(g.get(4)![0])
              const [cx, cy] = pt(el.get(1)?.[0])
              const [rx, ry] = pt(el.get(2)?.[0])
              gnShapes.set(pbStr(e.get(1)?.[0]), { ellipse: { cx, cy, rx, ry, rot: el.has(3) ? pbF32(el.get(3)![0]) : 0 }, width, rgba, gone, dx, dy })
            } else if (g.has(1)) {
              const pts: number[] = []
              for (const v of g.get(1)!) pushAll(pts, pt(v))
              if (pts.length >= 4) gnShapes.set(pbStr(e.get(1)?.[0]), { pts, width, rgba, gone, dx, dy })
            }
            continue
          }
          const path = e.get(2)?.[0]
          if (!(path instanceof Uint8Array) || path.length < 4) continue
          const raw = path[0] === 0x62 ? bv41(path) : path
          strokes.set(pbStr(e.get(1)?.[0]), { vals: tpl(raw).vals, rgba, gone, dx, dy })
        } else if (d.has(1) && !d.has(8) && d.get(1)![0] instanceof Uint8Array) {
          // a picture (newer GoodNotes adds more fields beside it)
          const e = pbFields(d.get(1)![0])
          if (!e.has(2) || !e.has(4)) continue
          pictures.set(pbStr(e.get(1)?.[0]), { att: pbStr(e.get(4)![0]), ...rect(e.get(2)![0]), gone: Number(e.get(14)?.[0]) === 1 })
        } else if (d.size === 1 && d.has(8) && d.get(8)![0] instanceof Uint8Array) {
          const e = pbFields(d.get(8)![0])
          // field 9: the box's background colour (r, g, b, a)
          const bg = pbFields(e.get(9)?.[0])
          const ba = bg.has(4) ? pbF32(bg.get(4)![0]) : 0
          const fill = bg.size && ba > 0.05 ? rgbHex(pbF32(bg.get(1)?.[0]) * 255, pbF32(bg.get(2)?.[0]) * 255, pbF32(bg.get(3)?.[0]) * 255) : ''
          texts.set(pbStr(e.get(1)?.[0]), { rtf: pbStr(e.get(6)?.[0]), ...rect(e.get(2)?.[0]), gone: Number(e.get(14)?.[0]) === 1, fill })
        }
      } catch {
        /* an item this importer can't read is left out */
      }
    }
    for (const [id, p] of pictures) {
      const bytes = attachment(imageFiles.get(p.att) ?? p.att) ?? attachment(p.att)
      if (p.gone || removed.has(id) || !bytes || !(p.w > 0 && p.h > 0)) continue
      try {
        const img = await storePicture(bytes, 'Picture')
        objects.push(makeObject('image', owner, z.n++, { x: p.x * k, y: p.y * k, width: p.w * k, height: p.h * k }, { fileId: img.id, naturalWidth: img.width || Math.round(p.w * 2), naturalHeight: img.height || Math.round(p.h * 2) }) as CanvasObject)
      } catch {
        /* skipped */
      }
    }
    for (const [id, t] of texts) {
      const text = rtfText(t.rtf)
      if (t.gone || removed.has(id) || !text) continue
      const size = Number(t.rtf.match(/\\fs(\d+)/)?.[1] ?? 24) / 2
      objects.push(
        makeObject('text', owner, z.n++, { x: Math.max(0, t.x * k), y: Math.max(0, t.y * k), width: Math.max(40, t.w * k), height: Math.max(20, Math.min(t.h, 2000) * k) }, {
          variant: 'text',
          text,
          fontSize: Math.max(8, Math.round(size * k * 10) / 10),
          color: '#1d1d1f',
          fill: t.fill,
          align: 'left',
          bold: false,
        }) as CanvasObject,
      )
    }
    const ink: Ink[] = []
    for (const [id, s] of strokes) {
      const [, width, kinds, starts, quads] = s.vals as [number, number, number[], number[][], number[][]]
      if (s.gone || removed.has(id) || !(width > 0) || !Array.isArray(kinds)) continue
      const color = rgbHex(s.rgba[0] * 255, s.rgba[1] * 255, s.rgba[2] * 255)
      // GoodNotes' pencil (and other textured pens) use a second layout: each point carries its tilt and
      // pressure — start [x, y, a, b, w], segment [?, cx, cy, a, b, w, x, y, a, b, w]
      const rich = Array.isArray(starts?.[0]) && starts[0].length === 5 && Array.isArray(quads?.[0]) && quads[0].length === 11
      let wSum = 0
      let wN = 0
      let si = 0
      let qi = 0
      let cur: number[] | null = null
      const flush = () => {
        if (!cur || cur.length < 2) return
        // the pencil's line is the base width times its points' pressure
        const w = rich ? width * (wN ? wSum / wN : 0.33) : width
        ink.push({ pts: cur.map((v, j) => (v + (j % 2 === 0 ? s.dx : s.dy)) * k), color, alpha: s.rgba[3], width: w * k, tool: rich ? 'pencil' : undefined })
      }
      for (const kd of kinds) {
        if (kd === 0 && starts[si]) {
          flush()
          wSum = 0
          wN = 0
          cur = [starts[si][0], starts[si][1]]
          if (rich && Number.isFinite(starts[si][4])) (wSum += starts[si][4]), wN++
          si++
        } else if (kd === 1 && quads[qi] && cur) {
          const q = quads[qi++]
          if (rich) {
            quadPoints(cur, cur[cur.length - 2], cur[cur.length - 1], q[1], q[2], q[6], q[7])
            if (Number.isFinite(q[10])) (wSum += q[10]), wN++
          } else quadPoints(cur, cur[cur.length - 2], cur[cur.length - 1], q[0], q[1], q[2], q[3])
        }
      }
      flush()
    }
    pushAll(objects, inkObjects(owner, ink, z))
    for (const [id, g] of gnShapes) {
      if (g.gone || removed.has(id)) continue
      const color = rgbHex(g.rgba[0] * 255, g.rgba[1] * 255, g.rgba[2] * 255)
      const base = { stroke: color, fill: '', strokeWidth: Math.max(0.5, g.width * k), opacity: g.rgba[3] < 0.95 ? Math.max(0.2, g.rgba[3]) : 1 }
      if (g.ellipse) {
        const e = g.ellipse
        const rx = Math.abs(e.rx) * k
        const ry = Math.abs(e.ry) * k
        const cx = (e.cx + g.dx) * k
        const cy = (e.cy + g.dy) * k
        // turned about its middle: Orbit turns about the top-left corner, so place that corner accordingly
        const r = e.rot
        const x = cx - (rx * Math.cos(r) - ry * Math.sin(r))
        const y = cy - (rx * Math.sin(r) + ry * Math.cos(r))
        const o = makeObject('shape', owner, z.n++, { x, y, width: rx * 2, height: ry * 2 }, { kind: 'ellipse', ...base }) as CanvasObject
        o.rotation = (r * 180) / Math.PI
        objects.push(o)
      } else if (g.pts) {
        const xs: number[] = []
        const ys: number[] = []
        for (let i = 0; i < g.pts.length; i += 2) xs.push((g.pts[i] + g.dx) * k), ys.push((g.pts[i + 1] + g.dy) * k)
        const x0 = minOf(xs)
        const y0 = minOf(ys)
        const x1 = maxOf(xs)
        const y1 = maxOf(ys)
        const rel: number[] = []
        for (let i = 0; i < xs.length; i++) rel.push(xs[i] - x0, ys[i] - y0)
        const closed = xs.length > 2 && Math.hypot(xs[0] - xs[xs.length - 1], ys[0] - ys[ys.length - 1]) < 2
        objects.push(makeObject('shape', owner, z.n++, { x: x0, y: y0, width: Math.max(1, x1 - x0), height: Math.max(1, y1 - y0) }, { kind: xs.length === 2 ? 'line' : closed ? 'polygon' : 'line', points: rel, ...base }) as CanvasObject)
      }
    }
  }
  if (!pages.length) throw new Error('No pages could be read from this GoodNotes file.')
  const recordings: Built['recordings'] = []
  let n = 0
  for (const r of audio.sort((x, y) => x.created - y.created)) {
    const bytes = zip[`${root}attachments/${files.get(r.att) ?? r.att}`]
    if (!bytes) continue
    const durationMs = Math.round(r.units / 705600)
    recordings.push({ fileId: await storeAudio(bytes, `Recording ${++n}.m4a`), title: `Recording ${n}`, startedAt: Math.round(r.created - durationMs), durationMs })
  }
  return { title: title || fileName.replace(/\.goodnotes$/i, ''), pages, objects, recordings }
}

/** a Notability or GoodNotes file → a new Orbit notebook (in a folder) */
export async function importForeignNotebook(file: File, folderId?: string, title?: string): Promise<OrbitDocument> {
  let zip: Zip
  try {
    zip = unzipSync(new Uint8Array(await file.arrayBuffer()))
  } catch {
    throw new Error('This file could not be opened. Export it again from the other app and try once more.')
  }
  const docId = newId()
  const built = /\.goodnotes$/i.test(file.name) ? await fromGoodNotes(zip, file.name, docId) : await fromNotability(zip, file.name, docId)
  const now = nowIso()
  const doc: OrbitDocument = {
    id: docId,
    title: title?.trim() || built.title,
    kind: 'notebook',
    pages: built.pages,
    favorite: false,
    paper: 'white',
    isPlanner: false,
    folderId: folderId || undefined,
    createdAt: now,
    updatedAt: now,
  }
  await db.transaction('rw', db.documents, db.canvasObjects, db.recordings, async () => {
    doc.title = await uniqueDocTitle(doc.title, doc.folderId)
    await db.documents.add(doc)
    if (built.objects.length) await db.canvasObjects.bulkAdd(built.objects)
    for (const r of built.recordings) await db.recordings.add({ id: newId(), ownerKey: docId, fileId: r.fileId, title: r.title, startedAt: r.startedAt, durationMs: r.durationMs, createdAt: now, updatedAt: now })
  })
  return doc
}


