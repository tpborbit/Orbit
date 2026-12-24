/* A PDF or picture that arrived from another app ("Open in Orbit", Share, Android "Open with")
 * waits here while the person chooses where it goes (ImportTargetDialog). */
import { create } from 'zustand'
import { db } from '../../db/db'
import type { CanvasObject, DocPage, OrbitDocument } from '../../db/types'
import { storeImage } from '../../lib/files'
import { newId, nowIso } from '../../lib/util'
import { makeObject } from '../../canvas/store'
import { uniqueDocTitle } from '../../db/uniqueTitle'

/** files waiting for "where should these go?" — several can arrive together ("Open in Orbit" with
 * many selected sends them one by one, a moment apart): they gather into one list, one question */
export const useIncoming = create<{ file: File | null; files: File[]; preferNew?: boolean; show: (f: File) => void; showMany: (fs: File[]) => void; clear: () => void }>((set) => ({
  file: null,
  files: [],
  /** "Import as New Document" was chosen in the iPad editor: the dialog opens on that choice */
  preferNew: false,
  show: (f) => set((s) => (s.files.some((x) => x.name === f.name && x.size === f.size) ? s : { files: [...s.files, f], file: s.file ?? f })),
  showMany: (fs) => set((s) => ({ files: [...s.files, ...fs], file: s.file ?? fs[0] ?? null })),
  clear: () => set({ file: null, files: [], preferNew: false }),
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
  let pdf: Awaited<ReturnType<typeof openPdfBlob>>
  try {
    pdf = await openPdfBlob(file)
  } catch (e) {
    // a locked PDF: its password, then the unlocked copy is what's kept
    const { isLockedError, unlockPdf } = await import('../../import/locked')
    if (!isLockedError(e)) throw e
    const open = await unlockPdf(file)
    if (!open) throw new Error('Locked PDF — not imported')
    file = open
    pdf = await openPdfBlob(open)
  }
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
  await db.transaction('rw', db.documents, db.canvasObjects, async () => {
    // the pages as they are now (reading a big file takes a while: some may have been added meanwhile)
    const cur = await db.documents.get(doc.id)
    if (!cur) throw new Error('That notebook is gone')
    const i = cur.pages.findIndex((p) => p.id === pageId)
    const at = where === 'end' || i < 0 ? cur.pages.length : where === 'before' ? i : i + 1
    const pages = [...cur.pages.slice(0, at), ...added, ...cur.pages.slice(at)]
    if (objects.length) await db.canvasObjects.bulkAdd(objects)
    await db.documents.update(doc.id, { pages, updatedAt: nowIso() })
  })
  return added[0].id
}

/** several PDFs / pictures into a document, in the order given, all at one spot; returns the first new page */
export async function addManyToDocument(docId: string, files: File[], where: Where, pageId: string | null): Promise<string | null> {
  let first: string | null = null
  let anchor = pageId
  let w = where
  for (const f of files) {
    const doc = await db.documents.get(docId)
    if (!doc) break
    const before = new Set(doc.pages.map((p) => p.id))
    const id = await addToDocument(doc, f, w, anchor)
    first ??= id
    // the next file goes right after the one just added (before / after keep their order)
    if (w !== 'end') {
      const now = await db.documents.get(docId)
      let i = now?.pages.findIndex((p) => p.id === id) ?? -1
      while (now && i >= 0 && i + 1 < now.pages.length && !before.has(now.pages[i + 1].id)) i++
      anchor = now && i >= 0 ? now.pages[i].id : anchor
      w = 'after'
    }
  }
  return first
}

/** a new notebook from pictures: one page per picture, in order */
export async function notebookFromPictures(files: File[], title: string, folderId?: string): Promise<OrbitDocument> {
  const id = newId()
  const made: Array<{ page: DocPage; obj: CanvasObject }> = []
  for (const f of files) made.push(await picturePage(id, f))
  const now = nowIso()
  const doc: OrbitDocument = { id, title: title.trim() || 'Pictures', kind: 'notebook', pages: made.map((m) => m.page), favorite: false, paper: 'white', isPlanner: false, folderId: folderId || undefined, createdAt: now, updatedAt: now }
  await db.transaction('rw', db.documents, db.canvasObjects, async () => {
    doc.title = await uniqueDocTitle(doc.title, doc.folderId)
    await db.documents.add(doc)
    await db.canvasObjects.bulkAdd(made.map((m) => m.obj))
  })
  return doc
}

/** a new notebook made from a picture (one page), in a folder */
export async function notebookFromPicture(file: File, title: string, folderId?: string): Promise<OrbitDocument> {
  const id = newId()
  const { page, obj } = await picturePage(id, file)
  const now = nowIso()
  const doc: OrbitDocument = { id, title: title.trim() || 'Picture', kind: 'notebook', pages: [page], favorite: false, paper: 'white', isPlanner: false, folderId: folderId || undefined, createdAt: now, updatedAt: now }
  await db.transaction('rw', db.documents, db.canvasObjects, async () => {
    doc.title = await uniqueDocTitle(doc.title, doc.folderId)
    await db.documents.add(doc)
    await db.canvasObjects.add(obj)
  })
  return doc
}
