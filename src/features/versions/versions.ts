/* Version history: a notebook as it was, kept on this iPad (not synced).
 * Saved every few minutes while it changes, then thinned out: every 10 minutes for the last 2 hours,
 * hourly for the last day, daily for 30 days. Restoring first saves the notebook as it is now, so a
 * restore can itself be undone from the list. */
import { db } from '../../db/db'
import type { CanvasObject, DocPage, DocVersion, OrbitDocument } from '../../db/types'
import { newId, nowIso } from '../../lib/util'

const MIN = 60_000
const HOUR = 60 * MIN
const DAY = 24 * HOUR
const SPACING = 10 * MIN

async function pack(value: unknown): Promise<{ blob: Blob; gz: boolean }> {
  const json = new Blob([JSON.stringify(value)], { type: 'application/json' })
  if (typeof CompressionStream === 'undefined') return { blob: json, gz: false }
  const stream = json.stream().pipeThrough(new CompressionStream('gzip'))
  return { blob: await new Response(stream).blob(), gz: true }
}

async function unpack(v: DocVersion): Promise<{ doc: OrbitDocument; objects: CanvasObject[] }> {
  const stream = v.gz ? v.blob.stream().pipeThrough(new DecompressionStream('gzip')) : v.blob.stream()
  return JSON.parse(await new Response(stream).text())
}

const objectsOf = (docId: string) => db.canvasObjects.where('ownerId').startsWith(`${docId}:`).toArray()

export async function latestVersion(docId: string): Promise<DocVersion | undefined> {
  return db.versions.where('docId').equals(docId).reverse().sortBy('at').then((l) => l[0])
}

/** a notebook's versions for its list, newest first (without the packed copies) */
export async function versionList(docId: string): Promise<Pick<DocVersion, 'id' | 'at' | 'pages' | 'changed'>[]> {
  const list = await db.versions.where('docId').equals(docId).toArray()
  return list.map(({ id, at, pages, changed }) => ({ id, at, pages, changed })).sort((a, b) => b.at - a.at)
}

/** saves the notebook as it is now (skipped if nothing changed since the last version, unless `force`) */
export async function snapshotDoc(docId: string, force = false): Promise<boolean> {
  const doc = await db.documents.get(docId)
  if (!doc) return false
  const last = await latestVersion(docId)
  const changedAt = Date.parse(doc.updatedAt) || 0
  if (!force && last && changedAt <= last.at) return false
  if (!force && last && Date.now() - last.at < SPACING) return false
  const objects = await objectsOf(docId)
  const since = last?.at ?? 0
  const changed = last ? objects.filter((o) => (Date.parse(o.updatedAt) || 0) > since).length : objects.length
  const { blob, gz } = await pack({ doc, objects })
  await db.versions.add({ id: newId(), docId, at: Date.now(), title: doc.title, pages: doc.pages.length, changed, blob, gz })
  await pruneVersions(docId)
  return true
}

/** thins out old versions: every 10 min for 2 hours, hourly for a day, daily for 30 days */
export async function pruneVersions(docId: string) {
  const list = (await db.versions.where('docId').equals(docId).sortBy('at')).reverse()
  const now = Date.now()
  const keep = new Set<string>()
  const seen = new Set<string>()
  for (const v of list) {
    const age = now - v.at
    if (age > 30 * DAY) continue
    const bucket = age < 2 * HOUR ? `m${Math.floor(v.at / SPACING)}` : age < DAY ? `h${Math.floor(v.at / HOUR)}` : `d${new Date(v.at).toDateString()}`
    if (seen.has(bucket)) continue
    seen.add(bucket)
    keep.add(v.id)
  }
  // the newest always stays
  if (list[0]) keep.add(list[0].id)
  const drop = list.filter((v) => !keep.has(v.id)).map((v) => v.id)
  if (drop.length) await db.versions.bulkDelete(drop)
}

/** puts a version back: over the notebook (after saving it as it is now), or as a new copy */
export async function restoreVersion(id: string, asCopy: boolean): Promise<string | null> {
  const v = await db.versions.get(id)
  if (!v) return null
  const { doc, objects } = await unpack(v)
  if (asCopy) {
    const docId = newId()
    const pageMap = new Map<string, string>()
    const pages: DocPage[] = doc.pages.map((p) => {
      const pid = newId()
      pageMap.set(p.id, pid)
      return { ...p, id: pid }
    })
    const when = new Date(v.at).toLocaleString(undefined, { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' })
    const now = nowIso()
    // locked since that version: the copy is locked too
    const locked = (await db.documents.get(v.docId))?.locked ?? doc.locked
    const copy: OrbitDocument = { ...doc, locked, id: docId, pages, title: `${doc.title} (${when})`, favorite: false, lastPageId: undefined, createdAt: now, updatedAt: now }
    const items = objects.map((o) => {
      const [, pageId] = o.ownerId.split(':')
      return { ...o, id: newId(), ownerId: `${docId}:${pageMap.get(pageId) ?? pageId}`, updatedAt: now } as CanvasObject
    })
    await db.transaction('rw', [db.documents, db.canvasObjects], async () => {
      await db.documents.add(copy)
      if (items.length) await db.canvasObjects.bulkAdd(items)
    })
    return docId
  }
  await snapshotDoc(v.docId, true)
  const now = nowIso()
  await db.transaction('rw', [db.documents, db.canvasObjects], async () => {
    const current = await objectsOf(v.docId)
    const keepIds = new Set(objects.map((o) => o.id))
    const gone = current.filter((o) => !keepIds.has(o.id)).map((o) => o.id)
    if (gone.length) await db.canvasObjects.bulkDelete(gone)
    if (objects.length) await db.canvasObjects.bulkPut(objects.map((o) => ({ ...o, updatedAt: now })))
    const live = await db.documents.get(v.docId)
    await db.documents.put({ ...doc, favorite: live?.favorite ?? doc.favorite, folderId: live ? live.folderId : doc.folderId, locked: live ? live.locked : doc.locked, updatedAt: now })
  })
  return v.docId
}

export async function deleteVersions(docId: string) {
  await db.versions.where('docId').equals(docId).delete()
}

let timer: ReturnType<typeof setInterval> | undefined
/** every few minutes: notebooks that changed get a new version */
export function startVersioning() {
  if (timer) return
  const pass = async () => {
    const since = Date.now() - 2 * DAY
    const docs = await db.documents.where('updatedAt').above(new Date(since).toISOString()).toArray()
    for (const d of docs) {
      await snapshotDoc(d.id).catch(() => false)
      await new Promise((r) => setTimeout(r, 30))
    }
  }
  setTimeout(() => void pass(), 20_000)
  timer = setInterval(() => void pass(), 5 * MIN)
}
