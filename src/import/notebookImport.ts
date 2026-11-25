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
import { Archive, bv41, nums, parseBplist, pbF32, pbFields, pbRecords, pbStr, rtfText, tpl, type TplValue } from './formats'

export const isForeignNotebook = (f: File) => /\.(note|goodnotes)$/i.test(f.name)

type Zip = Record<string, Uint8Array>

/** a stroke in page points: [x, y, x, y…] */
interface Ink {
  pts: number[]
  color: string
  width: number
  alpha: number
}

interface Built {
  title: string
  pages: DocPage[]
  objects: CanvasObject[]
}

const hex2 = (n: number) => Math.max(0, Math.min(255, Math.round(n))).toString(16).padStart(2, '0')
const rgbHex = (r: number, g: number, b: number) => `#${hex2(r)}${hex2(g)}${hex2(b)}`

const PAPER: Record<string, [number, number]> = { a4: [595, 842], letter: [612, 792], a5: [420, 595], legal: [612, 1008], b5: [499, 709] }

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

async function storePicture(bytes: Uint8Array, name: string) {
  const type = bytes[0] === 0x89 ? 'image/png' : bytes[0] === 0x47 ? 'image/gif' : 'image/jpeg'
  return storeImage(new File([bytes as BlobPart], name, { type }), name)
}

function inkObjects(owner: string, list: Ink[], z: { n: number }): CanvasObject[] {
  const out: CanvasObject[] = []
  for (const s of list) {
    if (s.pts.length < 2) continue
    const abs: number[] = []
    for (let i = 0; i < s.pts.length; i += 2) abs.push(s.pts[i], s.pts[i + 1], 0.5)
    if (abs.length === 3) abs.push(abs[0] + 0.01, abs[1], 0.5)
    const tool: InkTool = s.alpha < 0.95 ? 'highlighter' : 'ballpoint'
    const geom = strokeGeometry(abs, { tool, color: s.color, size: Math.max(0.3, s.width), opacity: tool === 'highlighter' ? Math.max(0.2, s.alpha) : INK_PRESETS[tool].opacity, pressure: false })
    out.push(makeObject('stroke', owner, z.n++, geom, geom.data) as CanvasObject)
  }
  return out
}

// ---------------- Notability ----------------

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
    y += (pw * page.height) / page.width
  }

  // handwriting
  const ink: Ink[][] = pages.map(() => [])
  const cur = a.withKey('curvespoints')[0]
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
        for (let j = 0; j < xs.length; j += 2) local.push(xs[j] * s, (xs[j + 1] - tops[pi]) * s)
        const col = colors ? colors.subarray(c * 4, c * 4 + 4) : new Uint8Array([0, 0, 0, 255])
        ink[pi].push({ pts: local, color: rgbHex(col[0], col[1], col[2]), alpha: col[3] / 255, width: (wv ? wv.getFloat32(c * 4, true) : 1) * s })
      }
    }
  }

  const objects: CanvasObject[] = []
  const z = { n: 1 }
  // pictures
  const media = a.withKey('mediaObjects')[0]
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
    try {
      const img = await storePicture(bytes, rel!.split('/').pop() || 'Picture.jpg')
      objects.push(makeObject('image', `${docId}:${pages[pi].id}`, z.n++, { x: x * s, y: (yy - tops[pi]) * s, width: w * s, height: h * s, rotation: Number(a.get(m.rotationDegrees)) || 0 }, { fileId: img.id, naturalWidth: img.width, naturalHeight: img.height }) as CanvasObject)
    } catch {
      /* a picture that won't open is skipped */
    }
  }
  pages.forEach((p, i) => objects.push(...inkObjects(`${docId}:${p.id}`, ink[i], z)))
  if (!pages.length) pages.push({ id: newId(), source: { kind: 'template', template: 'blank' }, width: paperW, height: paperH, rotation: 0 })
  return { title: root.replace(/\/$/, '').split('/').pop() || fileName.replace(/\.note$/i, ''), pages, objects }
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
    if (d.has(30) || d.has(31)) {
      const name = pbStr(pbFields(pbFields(one(d.has(31) ? 31 : 30)).get(2)?.[0]).get(1)?.[0])
      if (name) title = name
    }
  }
  const attachment = (id: string | null) => (id && files.has(id) ? zip[`${root}attachments/${files.get(id)}`] : undefined)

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
    const strokes = new Map<string, { vals: TplValue[]; rgba: number[]; gone: boolean }>()
    const pictures = new Map<string, { att: string; x: number; y: number; w: number; h: number; gone: boolean }>()
    const texts = new Map<string, { rtf: string; x: number; y: number; w: number; h: number; gone: boolean }>()
    const rect = (b: number | Uint8Array | undefined) => {
      const r = pbFields(b)
      const o = pbFields(r.get(1)?.[0])
      const s = pbFields(r.get(2)?.[0])
      return { x: pbF32(o.get(1)?.[0]), y: pbF32(o.get(2)?.[0]), w: pbF32(s.get(1)?.[0]), h: pbF32(s.get(2)?.[0]) }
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
          const path = e.get(2)?.[0]
          if (!(path instanceof Uint8Array) || path.length < 4) continue
          const raw = path[0] === 0x62 ? bv41(path) : path
          const c = pbFields(e.get(4)?.[0])
          const rgba = [1, 2, 3, 4].map((f) => (c.has(f) ? pbF32(c.get(f)![0]) : f === 4 ? 1 : 0))
          strokes.set(pbStr(e.get(1)?.[0]), { vals: tpl(raw).vals, rgba, gone: Number(e.get(14)?.[0]) === 1 })
        } else if (d.size === 1 && d.has(1) && d.get(1)![0] instanceof Uint8Array) {
          const e = pbFields(d.get(1)![0])
          if (!e.has(2) || !e.has(4)) continue
          pictures.set(pbStr(e.get(1)?.[0]), { att: pbStr(e.get(4)![0]), ...rect(e.get(2)![0]), gone: Number(e.get(14)?.[0]) === 1 })
        } else if (d.size === 1 && d.has(8) && d.get(8)![0] instanceof Uint8Array) {
          const e = pbFields(d.get(8)![0])
          texts.set(pbStr(e.get(1)?.[0]), { rtf: pbStr(e.get(6)?.[0]), ...rect(e.get(2)?.[0]), gone: Number(e.get(14)?.[0]) === 1 })
        }
      } catch {
        /* an item this importer can't read is left out */
      }
    }
    for (const [id, p] of pictures) {
      const bytes = attachment(p.att)
      if (p.gone || removed.has(id) || !bytes || !(p.w > 0 && p.h > 0)) continue
      try {
        const img = await storePicture(bytes, 'Picture')
        objects.push(makeObject('image', owner, z.n++, { x: p.x * k, y: p.y * k, width: p.w * k, height: p.h * k }, { fileId: img.id, naturalWidth: img.width, naturalHeight: img.height }) as CanvasObject)
      } catch {
        /* skipped */
      }
    }
    for (const [id, t] of texts) {
      const text = rtfText(t.rtf)
      if (t.gone || removed.has(id) || !text) continue
      const size = Number(t.rtf.match(/\\fs(\d+)/)?.[1] ?? 24) / 2
      objects.push(
        makeObject('text', owner, z.n++, { x: t.x * k, y: t.y * k, width: Math.max(40, t.w * k), height: Math.max(20, Math.min(t.h, 2000) * k) }, {
          variant: 'text',
          text,
          fontSize: Math.max(8, Math.round(size * k * 10) / 10),
          color: '#1d1d1f',
          fill: '',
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
      let si = 0
      let qi = 0
      let cur: number[] | null = null
      const flush = () => {
        if (cur && cur.length >= 2) ink.push({ pts: cur.map((v) => v * k), color, alpha: s.rgba[3], width: width * k })
      }
      for (const kd of kinds) {
        if (kd === 0 && starts[si]) {
          flush()
          cur = [starts[si][0], starts[si][1]]
          si++
        } else if (kd === 1 && quads[qi] && cur) {
          const q = quads[qi++]
          quadPoints(cur, cur[cur.length - 2], cur[cur.length - 1], q[0], q[1], q[2], q[3])
        }
      }
      flush()
    }
    objects.push(...inkObjects(owner, ink, z))
  }
  if (!pages.length) throw new Error('No pages could be read from this GoodNotes file.')
  return { title: title || fileName.replace(/\.goodnotes$/i, ''), pages, objects }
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
  await db.transaction('rw', db.documents, db.canvasObjects, async () => {
    await db.documents.add(doc)
    if (built.objects.length) await db.canvasObjects.bulkAdd(built.objects)
  })
  return doc
}


