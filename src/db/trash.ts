/* Recycle Bin: deleted notebooks, PDFs, folders (with their contents), typed notes, boards and recordings are
 * kept for 30 days, then removed for good. Restoring puts them back exactly where they were.
 *
 * Moving an item to the bin moves only its own record into the `trash` table (synced, so every
 * device shows the same bin). Its ink, pages, thumbnails and PDF file stay in their tables,
 * unreachable, so a restore is instant and nothing large is copied; removing it for good deletes
 * them too. */
import { purgeTx } from './wipe'
import { db } from './db'
import { newId, nowIso } from '../lib/util'
import type { DocFolder, Note, OrbitDocument, Recording, TrashItem } from './types'

export const TRASH_DAYS = 30
const DAY = 86_400_000

export const daysLeft = (t: Pick<TrashItem, 'deletedAt'>, now = Date.now()) => Math.max(0, Math.ceil((Date.parse(t.deletedAt) + TRASH_DAYS * DAY - now) / DAY))

function entry(kind: TrashItem['kind'], itemId: string, name: string, payload: TrashItem['payload']): TrashItem {
  const now = nowIso()
  return { id: newId(), kind, itemId, name, deletedAt: now, payload, createdAt: now, updatedAt: now }
}

/* ------------------------------- to the bin ------------------------------- */

export async function trashDocument(doc: OrbitDocument) {
  await db.transaction('rw', db.documents, db.trash, async () => {
    // (as it is now: pages may have been added since this copy of it was read)
    const now = (await db.documents.get(doc.id)) ?? doc
    await db.trash.add(entry('document', doc.id, now.title || 'Untitled', { document: now }))
    await db.documents.delete(doc.id)
  })
}

export async function trashNote(note: Note) {
  await db.transaction('rw', db.notes, db.trash, async () => {
    await db.trash.add(entry('note', note.id, note.title || 'Untitled note', { note }))
    await db.notes.delete(note.id)
  })
}

export async function trashBoard(id: string) {
  await db.transaction('rw', db.boards, db.trash, async () => {
    const board = await db.boards.get(id)
    if (!board) return
    await db.trash.add(entry('board', id, board.name || 'Untitled board', { board }))
    await db.boards.delete(id)
  })
}

/** a voice recording goes to the bin (its audio is kept until it's removed for good) */
export async function trashRecording(r: Recording) {
  await db.transaction('rw', db.recordings, db.trash, async () => {
    await db.trash.add(entry('recording', r.id, r.title || 'Recording', { recording: r }))
    await db.recordings.delete(r.id)
  })
}

/** a handwriting (Settings › My handwriting) goes to the bin; ink already written with it stays on the pages */
export async function trashHandwriting(id: string) {
  await db.transaction('rw', db.handwritings, db.trash, async () => {
    const h = await db.handwritings.get(id)
    if (!h) return
    await db.trash.add(entry('handwriting', id, h.name || 'My handwriting', { handwriting: h }))
    await db.handwritings.delete(id)
  })
}

/** a folder goes to the bin with everything inside it (sub-folders and their documents) */
export async function trashFolder(folder: DocFolder) {
  await db.transaction('rw', db.folders, db.documents, db.trash, async () => {
    const all = await db.folders.toArray()
    const ids = new Set([folder.id])
    for (let grew = true; grew; ) {
      grew = false
      for (const f of all)
        if (f.parentId && ids.has(f.parentId) && !ids.has(f.id)) {
          ids.add(f.id)
          grew = true
        }
    }
    const folders = all.filter((f) => ids.has(f.id))
    const documents = await db.documents.filter((d) => !!d.folderId && ids.has(d.folderId)).toArray()
    await db.trash.add(entry('folder', folder.id, folder.name || 'Folder', { folders, documents }))
    await db.documents.bulkDelete(documents.map((d) => d.id))
    await db.folders.bulkDelete([...ids])
  })
}

/* --------------------------------- restore -------------------------------- */

/** put an item back where it was (to the top level if its folder is gone) */
export async function restoreTrash(t: TrashItem) {
  await db.transaction('rw', [db.documents, db.folders, db.notes, db.boards, db.recordings, db.handwritings, db.trash], async () => {
    const folderExists = async (id?: string) => !id || !!(await db.folders.get(id))
    const p = t.payload
    // (written in on another device since: it's back already, newer than the copy in the bin)
    if (p.document && !(await db.documents.get(p.document.id))) {
      const d = p.document
      await db.documents.put({ ...d, folderId: (await folderExists(d.folderId)) ? d.folderId : undefined, updatedAt: nowIso() })
    }
    if (p.note) await db.notes.put({ ...p.note, updatedAt: nowIso() })
    if (p.board) await db.boards.put({ ...p.board, updatedAt: nowIso() })
    if (p.recording) await db.recordings.put({ ...p.recording, updatedAt: nowIso() })
    if (p.handwriting) await db.handwritings.put({ ...p.handwriting, updatedAt: nowIso() })
    if (p.folders?.length) {
      const top = p.folders.find((f) => f.id === t.itemId)
      for (const f of p.folders) {
        const parentId = f.id === top?.id && !(await folderExists(f.parentId)) ? undefined : f.parentId
        await db.folders.put({ ...f, parentId, updatedAt: nowIso() })
      }
      for (const d of p.documents ?? []) if (!(await db.documents.get(d.id))) await db.documents.put({ ...d, updatedAt: nowIso() })
    }
    await db.trash.delete(t.id)
  })
}

/* ---------------------------- remove for good ----------------------------- */

/** a PDF file is still needed by a document, or by a document waiting in the bin (leaving out one document,
 *  the one being removed) */
export async function fileInUse(fid: string, ignoreTrashId: string, ignoreDocId = '') {
  const uses = (d: OrbitDocument) => d.id !== ignoreDocId && (d.fileId === fid || d.pages.some((p) => p.source?.kind === 'pdf' && p.source.fileId === fid))
  if ((await db.documents.filter(uses).count()) > 0) return true
  const binned = await db.trash.filter((t) => t.id !== ignoreTrashId && [t.payload.document, ...(t.payload.documents ?? [])].some((d) => !!d && uses(d))).count()
  return binned > 0
}

/** which of these files does anything here still use? (PDFs, pictures, stickers, recordings, flash card pictures and
 *  sounds, also in the bin). One look through the handwriting for all of them. `leaving`: records ("trash:id") about
 *  to be removed as well, which don't count */
export async function filesNeeded(ids: string[], leaving: ReadonlySet<string> = new Set()): Promise<Set<string>> {
  const need = new Set<string>()
  const rest = () => ids.filter((id) => !need.has(id))
  if (!ids.length) return need
  const inText = (x: unknown) => {
    const s = JSON.stringify(x) ?? ''
    for (const id of rest()) if (s.includes(id)) need.add(id)
  }
  const stays = (table: string, id: string) => !leaving.has(`${table}:${id}`)
  await db.documents.each((d) => {
    if (!stays('documents', d.id)) return
    for (const f of [d.fileId, ...d.pages.map((p) => (p.source?.kind === 'pdf' ? p.source.fileId : undefined))]) if (f && ids.includes(f)) need.add(f)
    if (d.cover) inText(d.cover)
  })
  await db.recordings.each((r) => stays('recordings', r.id) && ids.includes(r.fileId) && need.add(r.fileId))
  await db.stickers.each((s) => stays('stickers', s.id) && ids.includes(s.fileId) && need.add(s.fileId))
  await db.cards.each((c) => stays('cards', c.id) && [...(c.frontImages ?? []), ...(c.backImages ?? []), ...(c.audio ?? [])].forEach((f) => ids.includes(f) && need.add(f)))
  await db.trash.each((t) => stays('trash', t.id) && inText(t.payload))
  await db.folders.each((f) => f.icon && inText(f.icon))
  // (strokes are the many, and never have a file)
  if (rest().length) await db.canvasObjects.filter((o) => o.type !== 'stroke' && stays('canvasObjects', o.id)).each((o) => inText(o.data))
  return need
}

/** still a notebook, or in the bin a second time: its ink isn't this bin item's to erase (deleted on one device while
 *  it was written in on another, it's in the library and in the bin at once) */
async function documentKept(id: string, trashId: string) {
  if (await db.documents.get(id)) return true
  return (await db.trash.filter((t) => t.id !== trashId && [t.payload.document, ...(t.payload.documents ?? [])].some((d) => d?.id === id)).count()) > 0
}

async function eraseDocumentData(doc: OrbitDocument, trashId: string) {
  for (const p of doc.pages) {
    await db.canvasObjects.where('ownerId').equals(`${doc.id}:${p.id}`).delete()
    await db.thumbs.delete(`${doc.id}:${p.id}`)
  }
  const fids = new Set<string>()
  if (doc.fileId) fids.add(doc.fileId)
  for (const p of doc.pages) if (p.source.kind === 'pdf' && p.source.fileId) fids.add(p.source.fileId)
  for (const fid of fids) if (!(await fileInUse(fid, trashId))) await db.files.delete(fid)
}

/** remove one item from the bin for good (its ink, pages and unused PDF files too) */
export async function purgeTrash(t: TrashItem) {
  const erased: string[] = []
  await db.transaction('rw', [db.trash, db.documents, db.boards, db.files, db.canvasObjects, db.thumbs, db.dayPlans, db.recordings], async (tx) => {
    purgeTx.add(tx)
    const p = t.payload
    for (const d of [p.document, ...(p.documents ?? [])]) {
      if (!d || (await documentKept(d.id, t.id))) continue
      await eraseDocumentData(d, t.id)
      erased.push(d.id)
    }
    // the audio goes only when no other recording (a duplicated notebook's, or one in the bin) still plays it
    if (p.recording) {
      const fid = p.recording.fileId
      const others = (await db.recordings.filter((r) => r.fileId === fid).count()) + (await db.trash.filter((x) => x.id !== t.id && x.payload.recording?.fileId === fid).count())
      if (!others) await db.files.delete(fid)
    }
    if (p.board && !(await db.boards.get(p.board.id)) && !(await db.trash.filter((x) => x.id !== t.id && x.payload.board?.id === p.board!.id).count())) {
      const id = p.board.id
      await db.canvasObjects.where('ownerId').equals(id).delete()
      await db.dayPlans.toCollection().modify((plan) => {
        if (plan.boardId === id) delete plan.boardId
      })
    }
    await db.trash.delete(t.id)
  })
  // its Version history goes too
  for (const id of erased) await db.versions.where('docId').equals(id).delete()
}

export async function emptyTrash() {
  for (const t of await db.trash.toArray()) await purgeTrash(t)
}

/** remove what has been in the bin for more than 30 days (run at start-up and once a day) */
export async function purgeExpired(now = Date.now()) {
  const cutoff = new Date(now - TRASH_DAYS * DAY).toISOString()
  for (const t of await db.trash.where('deletedAt').below(cutoff).toArray()) await purgeTrash(t)
}
