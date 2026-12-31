// Importing one file as a notebook, the way GoodNotes does it: a blank notebook opens at once and says how far the
// import is; its pages come in when they are ready. You can leave it meanwhile, it goes on by itself.
import { db } from '../../db/db'
import type { DocPage, OrbitDocument } from '../../db/types'
import { uniqueDocTitle } from '../../db/uniqueTitle'
import { importAnyFile } from '../../pdf/ImportDialog'
import { newId, nowIso } from '../../lib/util'
import { keepPages } from '../plan/plan'
import { importingNow, setImporting } from '../nativeEditor/importState'

const LEFT = 'samut-importing' // notebooks still blank, waiting for their file (ids)
const left = (): string[] => {
  try {
    return JSON.parse(localStorage.getItem(LEFT) || '[]') as string[]
  } catch {
    return []
  }
}
const setLeft = (ids: string[]) => {
  try {
    localStorage.setItem(LEFT, JSON.stringify(ids))
  } catch {
    /* only the clean-up after Samut was ended then */
  }
}

/** can it open blank first? Not cards, a zip of several files, a board, pages for an open notebook, or Samut's own file (it
 *  has its own paper and layers, and is quick) */
export function opensFirst(name: string, c: Record<string, unknown>): boolean {
  if (/\.(apkg|colpkg|zip|orbit|samut)$/i.test(name)) return false
  return c.as !== 'into' && c.as !== 'board'
}

/** the notebook is still as it was made: one page, nothing on it */
async function untouched(d: OrbitDocument, page: string) {
  return d.pages.length === 1 && d.pages[0].id === page && !(await db.canvasObjects.where('ownerId').equals(`${d.id}:${page}`).count())
}

/** open a blank notebook with this name, then fill it. `open` shows the notebook and answers when it is on screen. */
export async function importOpened(name: string, file: () => Promise<File>, c: Record<string, unknown>, open: (docId: string) => Promise<unknown>): Promise<OrbitDocument> {
  const str = (k: string) => (typeof c[k] === 'string' ? (c[k] as string) : '')
  const folderId = str('folderId') || undefined
  const now = nowIso()
  const blank: DocPage = { id: newId(), source: { kind: 'template', template: 'blank' }, width: 595, height: 842, rotation: 0 }
  const id = newId()
  const plain = name.replace(/\.[^.]+$/, '') || 'Imported notebook'
  const title = await uniqueDocTitle(plain, folderId)
  setLeft([...left(), id])
  setImporting(id, { name: plain, words: 'Getting the file…' })
  await db.documents.add({ id, title, kind: 'notebook', pages: [blank], favorite: false, paper: 'white', isPlanner: false, folderId, createdAt: now, updatedAt: now })
  const say = (words: string, part?: number) => setImporting(id, { name: plain, words, part })
  try {
    // (reading a big file keeps the web app busy: the notebook is shown first)
    await open(id)
    const f = await file()
    say('Reading the file…')
    const { doc: got } = await importAnyFile(f, folderId, { as: (str('as') || 'notebook') as 'notebook', projectId: str('projectId'), onProgress: say })
    await keepPages(got, Number(c.maxPages) || 0)
    say('Putting in the pages…', 0.95)
    const first = await fill(id, title, blank.id, got)
    setImporting(id, null, true)
    // left meanwhile: the blank copy the iPad kept ready isn't it any more
    void import('../nativeEditor/nativeEditor').then((m) => m.forgetWarm(id)).catch(() => {})
    window.dispatchEvent(new CustomEvent('orbit:doc-pages', { detail: { docId: id, focus: first, title: (await db.documents.get(id))?.title, all: true } }))
    return (await db.documents.get(id)) ?? got
  } catch (e) {
    const d = await db.documents.get(id)
    if (d && (await untouched(d, blank.id))) await db.documents.delete(id)
    const why = e instanceof Error ? e.message : String(e)
    if (importingNow(id)) setImporting(id, { name: plain, words: '', failed: why })
    // (told once by the open notebook, or by whoever asked when it was left)
    setTimeout(() => setImporting(id, null), 60_000)
    throw e
  } finally {
    setLeft(left().filter((x) => x !== id))
  }
}

/** what came in moves into the notebook that is open; the one it came in as goes. Answers with the first page's id */
async function fill(id: string, title: string, blank: string, got: OrbitDocument): Promise<string | undefined> {
  const objs = await db.canvasObjects.where('ownerId').startsWith(`${got.id}:`).toArray()
  await db.transaction('rw', db.documents, db.canvasObjects, db.recordings, async () => {
    const now = await db.documents.get(id)
    // thrown away meanwhile: what came in stays as its own notebook
    if (!now) return
    for (const o of objs) await db.canvasObjects.update(o.id, { ownerId: `${id}:${o.ownerId.slice(got.id.length + 1)}` })
    await db.recordings.where('ownerKey').equals(got.id).modify({ ownerKey: id })
    const empty = await untouched(now, blank)
    const { id: _i, createdAt: _c, updatedAt: _u, title: name, folderId: _f, favorite: _v, pages, lastPageId: _l, ...rest } = got
    await db.documents.update(id, {
      ...rest,
      // a page you already wrote on stays, after what came in
      pages: empty ? pages : [...pages, ...now.pages],
      // (renamed meanwhile: your name)
      ...(now.title === title ? { title: name } : {}),
      updatedAt: nowIso(),
    })
    await db.documents.delete(got.id)
  })
  return got.pages[0]?.id
}

/** Samut was ended in the middle of an import: the blank notebook it left goes */
export async function clearLeftImports() {
  const ids = left()
  if (!ids.length) return
  for (const id of ids) {
    if (importingNow(id)) continue
    const d = await db.documents.get(id)
    if (d && d.pages.length === 1 && (await untouched(d, d.pages[0].id))) await db.documents.delete(id)
  }
  setLeft(ids.filter((id) => importingNow(id)))
}
