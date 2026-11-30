/**
 * The Orbit file: "Notes.orbit.pdf". It is a normal PDF — every app (GoodNotes, Notability, Files, Preview…)
 * opens it and shows the pages with all annotations — and it carries Orbit's own data inside as a PDF
 * comment line after the end of the PDF ("%ORBIT-NOTEBOOK-1 …"): the notebook, every page's items (strokes, text, shapes, pictures),
 * recordings and the original files. Orbit opens it fully editable.
 */
import { db } from '../db/db'
import type { CanvasObject, DocPage, OrbitDocument, Recording } from '../db/types'
import { newId, nowIso } from '../lib/util'
import { exportDocumentPdf } from '../pdf/export'
import { pushAll } from '../lib/arr'
import { uniqueDocTitle } from '../db/uniqueTitle'

const MARK = '%ORBIT-NOTEBOOK-1 '

type Bundle = {
  orbit: 1
  doc: OrbitDocument
  objects: CanvasObject[]
  recordings: Recording[]
  files: Array<{ id: string; name: string; type: string; b64: string }>
}

function toB64(bytes: Uint8Array) {
  let s = ''
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000))
  return btoa(s)
}
function fromB64(b64: string) {
  const bin = atob(b64)
  const out = new Uint8Array(bin.length)
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i)
  return out
}

/** the files an item uses (pictures, stickers, GIFs) */
function objectFileIds(o: CanvasObject): string[] {
  const d = o.data as unknown as Record<string, unknown> | undefined
  return d && typeof d.fileId === 'string' && d.fileId ? [d.fileId] : []
}

/** build "<title>.orbit.pdf" for a document (all pages, with annotations, plus Orbit's data inside) */
export async function exportOrbitPdf(
  doc: OrbitDocument,
  data: Parameters<typeof exportDocumentPdf>[1],
  onProgress?: (f: number) => void,
): Promise<File> {
  const visible = await exportDocumentPdf(doc, data, { mode: 'vector', annotations: true, background: true, onProgress: (a, t) => onProgress?.((a / t) * 0.7) })
  const objects: CanvasObject[] = []
  for (const p of doc.pages) pushAll(objects, await db.canvasObjects.where('ownerId').equals(`${doc.id}:${p.id}`).toArray())
  const recordings = await db.recordings.where('ownerKey').equals(doc.id).toArray()
  const ids = new Set<string>()
  if (doc.fileId) ids.add(doc.fileId)
  for (const p of doc.pages) if (p.source.kind === 'pdf' && p.source.fileId) ids.add(p.source.fileId)
  for (const o of objects) objectFileIds(o).forEach((x) => ids.add(x))
  for (const r of recordings) ids.add(r.fileId)
  const files: Bundle['files'] = []
  for (const id of ids) {
    const f = await db.files.get(id)
    if (f) files.push({ id, name: f.name, type: f.type, b64: toB64(new Uint8Array(await f.blob.arrayBuffer())) })
  }
  onProgress?.(0.85)
  const bundle: Bundle = { orbit: 1, doc, objects, recordings, files }
  // Orbit's data is added as one more object in a standard incremental update at the end of the PDF
  // (so %%EOF stays last and every PDF app reads the file as before); a comment marks it for Orbit
  const { deflateSync } = await import('fflate')
  const packed = deflateSync(new TextEncoder().encode(JSON.stringify(bundle)), { level: 6 })
  const bytes = appendObject(visible, packed)
  onProgress?.(1)
  const base = doc.title.replace(/[\\/:*?"<>|]+/g, ' ').trim() || 'Notebook'
  return new File([bytes as BlobPart], `${base}.orbit.pdf`, { type: 'application/pdf' })
}

/** an incremental update holding one stream object (the packed bundle) */
function appendObject(pdf: Uint8Array, packed: Uint8Array): Uint8Array {
  const tailText = new TextDecoder('latin1').decode(pdf.subarray(Math.max(0, pdf.length - 4096)))
  const prev = Number(/startxref\s+(\d+)\s*%%EOF\s*$/.exec(tailText)?.[1] ?? NaN)
  // the newest trailer / xref-stream dictionary has /Size and /Root
  const dictText = new TextDecoder('latin1').decode(pdf.subarray(Math.max(0, Number.isFinite(prev) ? prev : pdf.length - 4096)))
  const size = Number(/\/Size\s+(\d+)/.exec(dictText)?.[1] ?? NaN)
  const root = /\/Root\s+(\d+\s+\d+\s+R)/.exec(dictText)?.[1]
  const info = /\/Info\s+(\d+\s+\d+\s+R)/.exec(dictText)?.[1]
  if (!Number.isFinite(prev) || !Number.isFinite(size) || !root) throw new Error('This PDF can’t hold the Orbit data')
  const enc = new TextEncoder()
  const head = enc.encode(`\n${MARK}${packed.length}\n${size} 0 obj\n<< /Length ${packed.length} /Filter /FlateDecode /Type /OrbitNotebook >>\nstream\n`)
  const objStart = pdf.length + 1 + MARK.length + String(packed.length).length + 1
  const after = enc.encode('\nendstream\nendobj\n')
  const xrefAt = pdf.length + head.length + packed.length + after.length
  const xref = enc.encode(
    `xref\n0 1\n0000000000 65535 f \n${size} 1\n${String(objStart).padStart(10, '0')} 00000 n \n` +
      `trailer\n<< /Size ${size + 1} /Root ${root}${info ? ` /Info ${info}` : ''} /Prev ${prev} >>\nstartxref\n${xrefAt}\n%%EOF\n`,
  )
  const out = new Uint8Array(pdf.length + head.length + packed.length + after.length + xref.length)
  let o = 0
  for (const part of [pdf, head, packed, after, xref]) {
    out.set(part, o)
    o += part.length
  }
  return out
}

/** Orbit's data inside a PDF (null when it's an ordinary PDF) */
export async function readOrbitBundle(file: File): Promise<Bundle | null> {
  try {
    const bytes = new Uint8Array(await file.arrayBuffer())
    const at = lastIndexOf(bytes, MARK)
    if (at < 0) return null
    let i = at + MARK.length
    let len = 0
    while (i < bytes.length && bytes[i] >= 48 && bytes[i] <= 57) len = len * 10 + (bytes[i++] - 48)
    const st = indexOfFrom(bytes, 'stream\n', i)
    if (st < 0 || !len) return null
    const { inflateSync } = await import('fflate')
    const b = JSON.parse(new TextDecoder().decode(inflateSync(bytes.subarray(st + 7, st + 7 + len)))) as Bundle
    return b && b.orbit === 1 && b.doc && Array.isArray(b.doc.pages) ? b : null
  } catch (e) {
    console.warn('[orbit file] not readable', e)
    return null
  }
}

function indexOfFrom(bytes: Uint8Array, text: string, from: number) {
  const t = Array.from(text, (c) => c.charCodeAt(0))
  outer: for (let i = from; i + t.length <= bytes.length; i++) {
    for (let k = 0; k < t.length; k++) if (bytes[i + k] !== t[k]) continue outer
    return i
  }
  return -1
}

function lastIndexOf(bytes: Uint8Array, text: string) {
  const t = Array.from(text, (c) => c.charCodeAt(0))
  outer: for (let i = bytes.length - t.length; i >= 0; i--) {
    for (let k = 0; k < t.length; k++) if (bytes[i + k] !== t[k]) continue outer
    return i
  }
  return -1
}

/** a new, fully editable notebook from an Orbit file (new ids throughout, so it never clashes) */
export async function importOrbitBundle(b: Bundle, folderId?: string): Promise<OrbitDocument> {
  const fileMap = new Map<string, string>()
  for (const f of b.files) fileMap.set(f.id, newId())
  const pageMap = new Map<string, string>()
  const docId = newId()
  const now = nowIso()
  const pages: DocPage[] = b.doc.pages.map((p) => {
    const id = newId()
    pageMap.set(p.id, id)
    const source = p.source.kind === 'pdf' && p.source.fileId ? { ...p.source, fileId: fileMap.get(p.source.fileId) ?? p.source.fileId } : p.source
    return { ...p, id, source }
  })
  const doc: OrbitDocument = {
    ...b.doc,
    id: docId,
    pages,
    fileId: b.doc.fileId ? fileMap.get(b.doc.fileId) ?? b.doc.fileId : undefined,
    folderId: folderId || undefined,
    workspaceId: undefined,
    projectId: undefined,
    lastPageId: undefined,
    favorite: false,
    createdAt: now,
    updatedAt: now,
  }
  const objects: CanvasObject[] = b.objects.map((o) => {
    const [, pageId] = o.ownerId.split(':')
    const d = o.data as unknown as Record<string, unknown> | undefined
    const data = d && typeof d.fileId === 'string' && fileMap.has(d.fileId) ? { ...d, fileId: fileMap.get(d.fileId) } : o.data
    return { ...o, id: newId(), ownerId: `${docId}:${pageMap.get(pageId) ?? pageId}`, data } as CanvasObject
  })
  const recordings: Recording[] = b.recordings.map((r) => ({ ...r, id: newId(), ownerKey: docId, fileId: fileMap.get(r.fileId) ?? r.fileId }))
  await db.transaction('rw', [db.files, db.documents, db.canvasObjects, db.recordings], async () => {
    for (const f of b.files) {
      const bytes = fromB64(f.b64)
      await db.files.add({ id: fileMap.get(f.id)!, name: f.name, type: f.type, size: bytes.length, blob: new Blob([bytes as BlobPart], { type: f.type }), createdAt: now })
    }
    doc.title = await uniqueDocTitle(doc.title, doc.folderId)
    await db.documents.add(doc)
    if (objects.length) await db.canvasObjects.bulkAdd(objects)
    if (recordings.length) await db.recordings.bulkAdd(recordings)
  })
  return doc
}
