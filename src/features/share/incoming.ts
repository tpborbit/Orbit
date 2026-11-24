/* A PDF or picture that arrived from another app ("Open in Orbit", Share, Android "Open with")
 * waits here while the person chooses where it goes (ImportTargetDialog). */
import { create } from 'zustand'
import { db } from '../../db/db'
import type { CanvasObject, DocPage, OrbitDocument } from '../../db/types'
import { storeImage } from '../../lib/files'
import { newId, nowIso } from '../../lib/util'
import { makeObject } from '../../canvas/store'

export const useIncoming = create<{ file: File | null; show: (f: File) => void; clear: () => void }>((set) => ({
  file: null,
  show: (file) => set({ file }),
  clear: () => set({ file: null }),
}))

/** the notebook and page open right now (set by the notebook screen) */
export const useCurrentPage = create<{ docId: string | null; pageId: string | null; set: (docId: string | null, pageId: string | null) => void }>((set) => ({
  docId: null,
  pageId: null,
  set: (docId, pageId) => set({ docId, pageId }),
}))

export const isPdfFile = (f: File) => f.type === 'application/pdf' || /\.pdf$/i.test(f.name)
export const isImageFile = (f: File) => f.type.startsWith('image/') || /\.(png|jpe?g|heic|heif|gif|webp)$/i.test(f.name)

export type Where = 'before' | 'after' | 'end'

/** A4 width in PDF points: picture pages are this wide, as tall as the picture needs */
const PAGE_W = 595

/** a page holding one picture, filling it (like "insert picture as a page" in Goodnotes) */
async function picturePage(docId: string, file: File, width = PAGE_W) {
  const img = await storeImage(file, file.name)
  const height = Math.round((width * img.height) / Math.max(1, img.width))
  const page: DocPage = { id: newId(), source: { kind: 'template', template: 'blank' }, width, height, rotation: 0 }
  const obj = makeObject('image', `${docId}:${page.id}`, 1, { x: 0, y: 0, width, height }, { fileId: img.id, naturalWidth: img.width, naturalHeight: img.height })
  return { page, obj }
}

/** a PDF's pages, ready to go into a document (the file is stored once) */
async function pdfPages(file: File): Promise<{ fileId: string; pages: DocPage[] }> {
  const { openPdfBlob, readPageInfo } = await import('../../pdf/pdf')
  const pdf = await openPdfBlob(file)
  const info = await readPageInfo(pdf)
  void (pdf as unknown as { destroy?: () => Promise<void> }).destroy?.()
  const fileId = newId()
  await db.files.add({ id: fileId, name: file.name, type: 'application/pdf', size: file.size, blob: file, createdAt: nowIso() })
  return { fileId, pages: info.map((p, index) => ({ id: newId(), source: { kind: 'pdf', index, fileId }, width: p.width, height: p.height, rotation: p.rotation })) }
}

/** put a PDF's pages or a picture into a document, before/after a page or at the end; returns the first new page */
export async function addToDocument(doc: OrbitDocument, file: File, where: Where, pageId: string | null): Promise<string> {
  let added: DocPage[]
  const objects: CanvasObject[] = []
  if (isPdfFile(file)) added = (await pdfPages(file)).pages
  else {
    const ref = doc.pages.find((p) => p.id === pageId) ?? doc.pages[0]
    const { page, obj } = await picturePage(doc.id, file, ref?.width ?? PAGE_W)
    added = [page]
    objects.push(obj)
  }
  const i = doc.pages.findIndex((p) => p.id === pageId)
  const at = where === 'end' || i < 0 ? doc.pages.length : where === 'before' ? i : i + 1
  const pages = [...doc.pages.slice(0, at), ...added, ...doc.pages.slice(at)]
  await db.transaction('rw', db.documents, db.canvasObjects, async () => {
    if (objects.length) await db.canvasObjects.bulkAdd(objects)
    await db.documents.update(doc.id, { pages, updatedAt: nowIso() })
  })
  return added[0].id
}

/** a new notebook made from a picture (one page), in a folder */
export async function notebookFromPicture(file: File, title: string, folderId?: string): Promise<OrbitDocument> {
  const id = newId()
  const { page, obj } = await picturePage(id, file)
  const now = nowIso()
  const doc: OrbitDocument = { id, title: title.trim() || 'Picture', kind: 'notebook', pages: [page], favorite: false, paper: 'white', isPlanner: false, folderId: folderId || undefined, createdAt: now, updatedAt: now }
  await db.transaction('rw', db.documents, db.canvasObjects, async () => {
    await db.documents.add(doc)
    await db.canvasObjects.add(obj)
  })
  return doc
}
