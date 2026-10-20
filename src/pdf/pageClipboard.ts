import type { CanvasObject, DocPage, OrbitDocument } from '../db/types'
import { newId, nowIso } from '../lib/util'

/**
 * Page clipboard: copied pages (with their annotations) that can be pasted into
 * this or any other document. Kept for the browser session.
 */
export interface PageClip {
  fromTitle: string
  pages: Array<{ page: DocPage; objects: CanvasObject[] }>
}

const KEY = 'orbit-page-clipboard'
let clip: PageClip | null = null
const listeners = new Set<() => void>()

function load(): PageClip | null {
  if (clip) return clip
  try {
    const raw = sessionStorage.getItem(KEY)
    clip = raw ? (JSON.parse(raw) as PageClip) : null
  } catch {
    clip = null
  }
  return clip
}

export function pageClipboard(): PageClip | null {
  return load()
}

export function onPageClipboard(fn: () => void) {
  listeners.add(fn)
  return () => void listeners.delete(fn)
}

/**
 * Copy pages. `objects` should be the editor's current objects so unsaved ink is included.
 * PDF pages remember which file they came from, so they can be pasted into other documents.
 */
export function copyPages(doc: OrbitDocument, pageIds: string[], objects: CanvasObject[]): number {
  const pages = doc.pages.filter((p) => pageIds.includes(p.id))
  clip = {
    fromTitle: doc.title,
    pages: pages.map((p) => {
      const src = p.source.kind === 'pdf' ? { ...p.source, fileId: p.source.fileId ?? doc.fileId } : { ...p.source }
      return {
        page: { ...p, source: src },
        objects: objects.filter((o) => o.ownerId === `${doc.id}:${p.id}` && o.type !== 'connector').map((o) => structuredClone(o)),
      }
    }),
  }
  try {
    sessionStorage.setItem(KEY, JSON.stringify(clip))
  } catch {
    // too large for session storage — still available in memory for this tab
  }
  listeners.forEach((f) => f())
  return pages.length
}

/**
 * Build the pages and annotations to insert into `doc` after page index `after`.
 * Returns the new page list plus the cloned objects (new ids, owned by the new pages).
 */
export function preparePaste(doc: OrbitDocument, after: number): { pages: DocPage[]; inserted: DocPage[]; objects: CanvasObject[] } | null {
  const c = load()
  if (!c?.pages.length) return null
  const now = nowIso()
  const inserted: DocPage[] = []
  const objects: CanvasObject[] = []
  for (const { page, objects: objs } of c.pages) {
    const np: DocPage = { ...page, id: newId(), source: { ...page.source } }
    // Same file as the target document → no per-page file reference needed.
    if (np.source.kind === 'pdf' && np.source.fileId === doc.fileId) delete np.source.fileId
    inserted.push(np)
    const groups = new Map<string, string>()
    for (const o of objs) {
      let groupId = o.groupId
      if (groupId) {
        if (!groups.has(groupId)) groups.set(groupId, newId())
        groupId = groups.get(groupId)
      }
      objects.push({ ...structuredClone(o), id: newId(), ownerId: `${doc.id}:${np.id}`, groupId, locked: false, createdAt: now, updatedAt: now } as CanvasObject)
    }
  }
  const pages = [...doc.pages]
  pages.splice(Math.max(0, Math.min(pages.length, after + 1)), 0, ...inserted)
  return { pages, inserted, objects }
}
