import { db } from '../../db/db'

/**
 * The native editor keeps its own copy of each notebook on the iPad (like GoodNotes): it opens from
 * that copy straight away instead of the web app reading, converting and sending every stroke.
 *
 * This file knows when that copy is out of date: any change to a notebook's items that didn't come from
 * the native editor itself (cloud sync, the classic editor, imports…) marks the notebook "stale", and the
 * next open sends everything again and rewrites the copy. Shared by every window (localStorage).
 */
const KEY = 'orbit-native-stale'

function read(): Set<string> {
  try {
    return new Set(JSON.parse(localStorage.getItem(KEY) ?? '[]') as string[])
  } catch {
    return new Set()
  }
}

function write(s: Set<string>) {
  try {
    localStorage.setItem(KEY, JSON.stringify([...s]))
  } catch {
    /* ignore */
  }
}

export function isStale(docId: string): boolean {
  return read().has(docId)
}

export function markStale(docId: string) {
  const s = read()
  if (s.has(docId)) return
  s.add(docId)
  write(s)
}

export function markFresh(docId: string) {
  const s = read()
  if (!s.delete(docId)) return
  write(s)
}

/** items being stored from the native editor right now (they're already in its copy) */
const fromNative = new Set<string>()
/** notebooks open in the native editor in this window: their changes reach it (and its copy) live */
const live = new Map<string, number>()

export async function storingFromNative<T>(ids: string[], run: () => Promise<T>): Promise<T> {
  ids.forEach((id) => fromNative.add(id))
  try {
    return await run()
  } finally {
    ids.forEach((id) => fromNative.delete(id))
  }
}

export function setLive(docId: string, on: boolean) {
  const n = (live.get(docId) ?? 0) + (on ? 1 : -1)
  if (n > 0) live.set(docId, n)
  else live.delete(docId)
}

let hooked = false
export function watchNativeCopies() {
  if (hooked) return
  hooked = true
  const touch = (id: unknown, ownerId: unknown) => {
    if (typeof id === 'string' && fromNative.has(id)) return
    if (typeof ownerId !== 'string') return
    const docId = ownerId.split(':')[0]
    if (!docId || live.has(docId)) return
    markStale(docId)
  }
  const t = db.canvasObjects
  t.hook('creating', (pk, obj) => touch(pk ?? (obj as { id?: string }).id, (obj as { ownerId?: string }).ownerId))
  t.hook('updating', (mods, pk, obj) => {
    touch(pk, (obj as { ownerId?: string }).ownerId)
    // moved to another notebook (a page moved): that one too
    const to = (mods as { ownerId?: string }).ownerId
    if (to) touch(pk, to)
  })
  t.hook('deleting', (pk, obj) => touch(pk, (obj as { ownerId?: string } | undefined)?.ownerId))
}
