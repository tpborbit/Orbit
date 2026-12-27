import type { Table } from 'dexie'
import type { DocPage, OrbitDocument } from './types'

/**
 * A notebook's pages are one list in its record, and sync keeps the newest record. Pages added on two devices while
 * one was offline: the newer list won, and the other device's pages were gone (their ink with no page to be on).
 *
 * So each notebook remembers the pages really taken out of it (`gonePages`). When two copies meet, a page missing
 * from the newest one that nobody took out is put back in its place.
 */
type Doc = Pick<OrbitDocument, 'pages' | 'gonePages'>
const MOST = 1000

/** the list of removed pages after a change from `was` to `now` */
export function goneAfter(was: DocPage[], now: DocPage[], gone: string[] = []): string[] {
  const here = new Set(now.map((p) => p.id))
  const out = new Set(gone.filter((id) => !here.has(id)))
  for (const p of was) if (!here.has(p.id)) out.add(p.id)
  return [...out].slice(-MOST)
}

/** `newest` with the pages only `other` has; the same object when there are none.
 *  (A copy from an Orbit that didn't keep the list yet can't say what was taken out: then the newest is used as it is.) */
export function withPagesOf<T extends Doc>(newest: T, other: Doc | undefined): T {
  if (!other?.pages || !newest.pages || !newest.gonePages) return newest
  const have = new Set(newest.pages.map((p) => p.id))
  const gone = new Set([...newest.gonePages, ...(other.gonePages ?? [])])
  if (!other.pages.some((p) => !have.has(p.id) && !gone.has(p.id))) return newest
  const pages = [...newest.pages]
  other.pages.forEach((p, i) => {
    if (have.has(p.id) || gone.has(p.id)) return
    // after the page it followed (the nearest one before it that's still there)
    let at = 0
    for (let k = i - 1; k >= 0; k--) {
      const j = pages.findIndex((x) => x.id === other.pages[k].id)
      if (j >= 0) {
        at = j + 1
        break
      }
    }
    pages.splice(at, 0, p)
    have.add(p.id)
  })
  const kept = [...gone].filter((id) => !have.has(id)).slice(-MOST)
  return { ...newest, pages, gonePages: kept }
}

/** A notebook's record changes with every stroke (its date), so "the newest" is whoever wrote last — and a new name or
 *  folder given on another iPad went away with it. `ownAt` says when the notebook's own things (name, folder, cover,
 *  star…) were last changed: they come from the copy that has the latest ones. */
type Own = Doc & { ownAt?: string; updatedAt?: string; lastPageId?: string; [k: string]: unknown }
const NOT_OWN = new Set(['updatedAt', 'pages', 'gonePages', 'lastPageId', 'lastOpenedAt', 'openedAt', 'ownAt', 'id', 'createdAt'])

/** two copies of a notebook's record put together: `newest` itself when the other one adds nothing */
export function joinDocs<T extends Doc>(newest: T, other: T | undefined): T {
  const out = withPagesOf(newest, other)
  const a = out as unknown as Own
  const b = other as unknown as Own | undefined
  if (!b || (b.ownAt ?? '') <= (a.ownAt ?? '')) return out
  const own: Own = { ...a, ownAt: b.ownAt }
  for (const k of new Set([...Object.keys(a), ...Object.keys(b)])) {
    if (NOT_OWN.has(k)) continue
    if (b[k] === undefined) delete own[k]
    else own[k] = b[k]
  }
  return own as unknown as T
}

/** every change of a notebook's pages, wherever it's made, keeps the list right */
export function watchPages(table: Table) {
  table.hook('creating', (_pk, obj) => {
    const d = obj as Doc
    if (Array.isArray(d.pages) && !d.gonePages) d.gonePages = []
  })
  table.hook('updating', (mods, _pk, obj) => {
    const m = mods as Partial<Own>
    const was = obj as Own
    // its name, folder, cover… changed (a copy that comes from elsewhere brings its own date along)
    const own = !('ownAt' in m) && Object.keys(m).some((k) => !NOT_OWN.has(k.split('.')[0])) ? { ownAt: m.updatedAt ?? new Date().toISOString() } : undefined
    if (!Array.isArray(m.pages)) {
      // (from before the list, or replaced by a copy from an older Orbit: from now on it's kept)
      if (!was.gonePages || ('gonePages' in m && !m.gonePages)) return { gonePages: was.gonePages ?? [], ...own }
      return own
    }
    return { gonePages: goneAfter(was.pages ?? [], m.pages, m.gonePages ?? was.gonePages), ...own }
  })
}
