import { db } from '../../db/db'
import { Capacitor } from '@capacitor/core'
import { OrbitNative, isIosApp, trail } from '../../native'
import { copyPictureToNative, ensureCopied } from '../../pdf/nativePdf'
import type { CanvasObject } from '../../db/types'

/**
 * Sync folders: Orbit's library kept in a folder you pick in iCloud Drive, Google Drive, OneDrive or anywhere in
 * Files, so your devices share it through that service (on top of, or without, the Orbit account's own sync).
 *
 * In the folder ("Orbit Sync"):
 *   library.json            every record of the library's tables (not notebook ink), and deletions
 *   notebooks/<id>.json     one notebook's (or whiteboard's) items, and their deletions
 *   files/<id>              the PDFs and pictures, each written once
 *
 * When: the library is read when Orbit opens and written when a notebook closes; a notebook's items are read when
 * it opens and written when it closes (as asked: no work in between). Merging: for each record the newest wins
 * (updatedAt); a deletion wins over anything older than it.
 */
const LIB_TABLES = ['workspaces', 'boards', 'documents', 'tasks', 'projects', 'goals', 'events', 'habits', 'habitLogs', 'dayPlans', 'focusSessions', 'notes', 'videoCategories', 'videos', 'playlists', 'folders'] as const
type Rec = { id: string; updatedAt?: string; createdAt?: string; ownerId?: string } & Record<string, unknown>
type Tomb = Record<string, Record<string, string>> // table → id → when deleted
interface LibraryFile {
  v: 1
  at: string
  tables: Record<string, Record<string, Rec>>
  deleted: Tomb
}
interface ItemsFile {
  v: 1
  at: string
  items: Record<string, Rec>
  deleted: Record<string, string>
}

const stamp = (r: Rec | undefined) => r?.updatedAt ?? r?.createdAt ?? ''
const nowIso = () => new Date().toISOString()

// ---- deletions made here, remembered until written to the folders

const TOMB_KEY = 'folderSyncDeleted'
let tombs: Tomb | undefined
async function localTombs(): Promise<Tomb> {
  if (!tombs) tombs = ((await db.syncMeta.get(TOMB_KEY))?.value as Tomb | undefined) ?? {}
  return tombs
}
let tombTimer: ReturnType<typeof setTimeout> | undefined
function noteDeleted(table: string, id: string) {
  void localTombs().then((t) => {
    ;(t[table] ??= {})[id] = nowIso()
    clearTimeout(tombTimer)
    tombTimer = setTimeout(() => void db.syncMeta.put({ key: TOMB_KEY, value: t }), 500)
  })
}
/** while the merge itself writes, its deletions aren't "made here" */
let merging = false

let started = false
let slotsOn: string[] = []

export async function syncSlotsOn(): Promise<string[]> {
  if (!isIosApp) return []
  try {
    slotsOn = (await OrbitNative.syncSlots()).on
  } catch {
    slotsOn = []
  }
  return slotsOn
}

/** at start: watch deletions, read the library from every sync folder */
export async function startFolderSync() {
  if (started || !isIosApp) return
  started = true
  for (const t of [...LIB_TABLES, 'canvasObjects'] as const) {
    db.table(t).hook('deleting', (pk, obj) => {
      if (merging) return
      const o = obj as Rec | undefined
      // notebook items are remembered under their notebook
      if (t === 'canvasObjects') noteDeleted(`items:${notebookOf(o?.ownerId ?? '')}`, String(pk))
      else noteDeleted(t, String(pk))
    })
  }
  if (!(await syncSlotsOn()).length) return
  await syncLibrary(false).catch((e) => console.warn('[orbit] sync folder: library', e))
}

function notebookOf(ownerId: string) {
  return ownerId.split(':')[0]
}

async function readJson<T>(slot: string, path: string): Promise<T | null> {
  const r = await OrbitNative.syncRead({ slot, path })
  if (!r.exists || !r.text) return null
  try {
    return JSON.parse(r.text) as T
  } catch {
    return null
  }
}

/** merge the folder's records into here; returns what the folder should hold afterwards */
async function mergeRecords(table: string, remote: Record<string, Rec>, remoteDeleted: Record<string, string>, localRows: Rec[], localDeleted: Record<string, string>, put: (r: Rec[]) => Promise<unknown>, del: (ids: string[]) => Promise<unknown>) {
  const local = new Map(localRows.map((r) => [r.id, r]))
  const deleted: Record<string, string> = { ...remoteDeleted }
  for (const [id, at] of Object.entries(localDeleted)) if (!deleted[id] || deleted[id] < at) deleted[id] = at
  const toPut: Rec[] = []
  const toDel: string[] = []
  for (const [id, r] of Object.entries(remote)) {
    const mine = local.get(id)
    if ((deleted[id] ?? '') >= stamp(r)) continue
    if (!mine || stamp(r) > stamp(mine)) toPut.push(r)
  }
  for (const [id, at] of Object.entries(deleted)) {
    const mine = local.get(id)
    if (mine && at >= stamp(mine)) toDel.push(id)
  }
  merging = true
  try {
    if (toPut.length) await put(toPut)
    if (toDel.length) await del(toDel)
  } finally {
    merging = false
  }
  void table
  // what the folder holds now: everything here that isn't deleted, and the deletions
  const out: Record<string, Rec> = {}
  for (const r of [...localRows.filter((r) => !toDel.includes(r.id)), ...toPut]) if (!((deleted[r.id] ?? '') >= stamp(r))) out[r.id] = r
  // forget deletions older than 60 days (every device has seen them by then)
  const old = new Date(Date.now() - 60 * 864e5).toISOString()
  for (const id of Object.keys(deleted)) if (deleted[id] < old) delete deleted[id]
  return { out, deleted, changed: toPut.length + toDel.length }
}

/** the library: read every sync folder, merge, and (write) put the merged library back */
export async function syncLibrary(write: boolean) {
  trail(`sync folders: library ${write ? 'write' : 'read'}`)
  const slots = slotsOn.length ? slotsOn : await syncSlotsOn()
  if (!slots.length) return
  const lt = await localTombs()
  for (const slot of slots) {
    const remote = await readJson<LibraryFile>(slot, 'library.json')
    const next: LibraryFile = { v: 1, at: nowIso(), tables: {}, deleted: {} }
    for (const t of LIB_TABLES) {
      const table = db.table(t)
      const rows = (await table.toArray()) as Rec[]
      const { out, deleted } = await mergeRecords(t, remote?.tables?.[t] ?? {}, remote?.deleted?.[t] ?? {}, rows, lt[t] ?? {}, (r) => table.bulkPut(r), (ids) => table.bulkDelete(ids))
      next.tables[t] = out
      next.deleted[t] = deleted
    }
    // the PDFs and pictures: missing ones come from the folder; new ones go there (once each)
    await syncFiles(slot, write).catch((e) => console.warn('[orbit] sync folder: files', e))
    if (write || !remote) await OrbitNative.syncWrite({ slot, path: 'library.json', text: JSON.stringify(next) })
  }
  if (write) {
    for (const t of LIB_TABLES) delete lt[t]
    await db.syncMeta.put({ key: TOMB_KEY, value: lt })
  }
}

/** a notebook's (or whiteboard's) items: before it opens (read) and when it closes (write) */
export async function syncNotebook(id: string, write: boolean): Promise<number> {
  trail(`sync folders: notebook ${write ? 'write' : 'read'}`)
  const slots = slotsOn.length ? slotsOn : await syncSlotsOn()
  if (!slots.length) return 0
  let changes = 0
  const lt = await localTombs()
  const key = `items:${id}`
  const ownedHere = async () =>
    ((await db.canvasObjects.where('ownerId').startsWith(`${id}:`).toArray()) as unknown as Rec[]).concat((await db.canvasObjects.where('ownerId').equals(id).toArray()) as unknown as Rec[])
  for (const slot of slots) {
    const path = `notebooks/${id}.json`
    const remote = await readJson<ItemsFile>(slot, path)
    if (!remote && !write) continue
    const { out, deleted, changed } = await mergeRecords(
      key,
      remote?.items ?? {},
      remote?.deleted ?? {},
      await ownedHere(),
      lt[key] ?? {},
      (r) => db.canvasObjects.bulkPut(r as unknown as CanvasObject[]),
      (ids) => db.canvasObjects.bulkDelete(ids),
    )
    changes += changed
    if (write) await OrbitNative.syncWrite({ slot, path, text: JSON.stringify({ v: 1, at: nowIso(), items: out, deleted } satisfies ItemsFile) })
  }
  if (write) {
    delete lt[key]
    await db.syncMeta.put({ key: TOMB_KEY, value: lt })
  }
  return changes
}

async function syncFiles(slot: string, write: boolean) {
  trail(`sync folders: files ${write ? 'write' : 'read'}`)
  const there = new Set((await OrbitNative.syncList({ slot, dir: 'files' })).names)
  const index = (await readJson<Record<string, { name: string; type: string; size: number; createdAt: string }>>(slot, 'files.json')) ?? {}
  // the folder's files this device doesn't have: copied file to file by the iPad into its own storage, then read
  // from there as a file (never as text, which ran the app out of memory on big PDFs)
  for (const id of Object.keys(index)) {
    if (!there.has(id) || (await db.files.get(id))) continue
    const m = index[id]
    const r = await OrbitNative.syncCopy({ slot, path: `files/${id}`, fileId: id, pdf: m.type === 'application/pdf', toFolder: false }).catch(() => ({ ok: false, path: undefined }))
    if (!r.ok || !r.path) continue
    const blob = await fetch(Capacitor.convertFileSrc(r.path)).then((x) => (x.ok ? x.blob() : null)).catch(() => null)
    if (!blob) continue
    merging = true
    try {
      await db.files.put({ id, name: m.name, type: m.type, size: m.size, createdAt: m.createdAt, blob: new Blob([blob], { type: m.type }) })
    } finally {
      merging = false
    }
  }
  if (!write) return
  // this device's files the folder doesn't have (each written once)
  let changed = false
  await db.files.each((f) => {
    if (!index[f.id]) {
      index[f.id] = { name: f.name, type: f.type, size: f.size, createdAt: f.createdAt }
      changed = true
    }
  })
  for (const id of Object.keys(index)) {
    if (there.has(id)) continue
    const f = await db.files.get(id)
    if (!f) continue
    // the iPad's own copy (made once, in small pieces), then copied file to file into the folder
    const pdf = f.type === 'application/pdf'
    if (pdf) await ensureCopied(id).catch(() => {})
    else await copyPictureToNative(id).catch(() => '')
    await OrbitNative.syncCopy({ slot, path: `files/${id}`, fileId: id, pdf, toFolder: true }).catch(() => {})
  }
  if (changed) await OrbitNative.syncWrite({ slot, path: 'files.json', text: JSON.stringify(index) })
}

/** a notebook closed: its items, then the library (and new files), to every sync folder — in the background */
export function syncAfterClose(id: string) {
  if (!slotsOn.length) return
  setTimeout(() => {
    void syncNotebook(id, true)
      .then(() => syncLibrary(true))
      .catch((e) => console.warn('[orbit] sync folder after close', e))
  }, 1500)
}
