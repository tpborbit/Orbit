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
const LIB_TABLES = ['workspaces', 'boards', 'documents', 'tasks', 'projects', 'goals', 'events', 'habits', 'habitLogs', 'dayPlans', 'focusSessions', 'notes', 'videoCategories', 'videos', 'playlists', 'folders', 'cards'] as const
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
  if (!slotsOn.length) return // no sync folder: nothing to tell one
  void localTombs().then((t) => {
    ;(t[table] ??= {})[id] = nowIso()
    clearTimeout(tombTimer)
    tombTimer = setTimeout(() => void db.syncMeta.put({ key: TOMB_KEY, value: t }), 500)
  })
}
/** while the merge itself writes, its deletions aren't "made here" */
let merging = false

// ---- records made or changed here and not yet written to every sync folder: no sync removes them

const NEW_KEY = 'folderSyncNew'
let fresh: Tomb | undefined
async function localNew(): Promise<Tomb> {
  if (!fresh) fresh = ((await db.syncMeta.get(NEW_KEY))?.value as Tomb | undefined) ?? {}
  return fresh
}
let newTimer: ReturnType<typeof setTimeout> | undefined
function noteNew(table: string, id: string) {
  if (!slotsOn.length) return // no sync folder (the default): every stroke would grow this list for nothing
  void localNew().then((t) => {
    ;(t[table] ??= {})[id] = nowIso()
    clearTimeout(newTimer)
    newTimer = setTimeout(() => void db.syncMeta.put({ key: NEW_KEY, value: t }), 300)
  })
}
async function forgetNew(tables: string[], since: string) {
  const t = await localNew()
  // only what was already there when the write started (newer changes wait for the next one)
  for (const k of tables) for (const [id, at] of Object.entries(t[k] ?? {})) if (at <= since) delete t[k][id]
  await db.syncMeta.put({ key: NEW_KEY, value: t })
}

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
    const made = (pk: unknown, obj: unknown) => {
      if (merging) return
      const o = obj as Rec | undefined
      noteNew(t === 'canvasObjects' ? `items:${notebookOf(o?.ownerId ?? '')}` : t, String(pk ?? o?.id))
    }
    db.table(t).hook('creating', (pk, obj) => made(pk ?? (obj as Rec).id, obj))
    db.table(t).hook('updating', (_m, pk, obj) => made(pk, obj))
  }
  if (!(await syncSlotsOn()).length) {
    // nothing syncs: drop what an earlier build noted while sync was off
    await db.syncMeta.delete(NEW_KEY).catch(() => {})
    return
  }
  await syncLibrary(false).catch((e) => console.warn('[orbit] sync folder: library', e))
}

function notebookOf(ownerId: string) {
  return ownerId.split(':')[0]
}

/** a file in the folder: its contents, null when the folder doesn't have it, or 'wait' when it can't be trusted yet
 *  (iCloud hasn't downloaded it, the folder can't be reached, or it doesn't read whole) — then nothing is merged
 *  from or written over that folder this time */
async function readJson<T>(slot: string, path: string): Promise<T | null | 'wait'> {
  const r = await OrbitNative.syncRead({ slot, path }).catch(() => ({ exists: true, pending: true }) as { exists: boolean; pending?: boolean; text?: string; error?: string })
  if (r.pending || r.error) return 'wait'
  if (!r.exists) return null
  if (!r.text) return 'wait'
  try {
    return JSON.parse(r.text) as T
  } catch {
    return 'wait'
  }
}

/** merge the folder's records into here; returns what the folder should hold afterwards */
async function mergeRecords(table: string, remote: Record<string, Rec>, remoteDeleted: Record<string, string>, localRows: Rec[], localDeleted: Record<string, string>, put: (r: Rec[]) => Promise<unknown>, del: (ids: string[]) => Promise<unknown>, madeHere: Record<string, string> = {}) {
  const local = new Map(localRows.map((r) => [r.id, r]))
  const deleted: Record<string, string> = { ...remoteDeleted }
  for (const [id, at] of Object.entries(localDeleted)) if (!deleted[id] || deleted[id] < at) deleted[id] = at
  // made or changed here and not in the folders yet: kept, whatever the folder says
  for (const id of Object.keys(madeHere)) if (local.has(id)) delete deleted[id]
  const toPut: Rec[] = []
  const toDel: string[] = []
  for (const [id, r] of Object.entries(remote)) {
    const mine = local.get(id)
    if (deleted[id] !== undefined && deleted[id] >= stamp(r)) continue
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
  for (const r of [...localRows.filter((r) => !toDel.includes(r.id)), ...toPut]) if (!(deleted[r.id] !== undefined && deleted[r.id] >= stamp(r))) out[r.id] = r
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
  const mine = await localNew()
  const since = nowIso()
  let all = true
  for (const slot of slots) {
    const remote = await readJson<LibraryFile>(slot, 'library.json')
    if (remote === 'wait') {
      all = false
      continue
    }
    const next: LibraryFile = { v: 1, at: nowIso(), tables: {}, deleted: {} }
    for (const t of LIB_TABLES) {
      const table = db.table(t)
      const rows = (await table.toArray()) as Rec[]
      const { out, deleted } = await mergeRecords(t, remote?.tables?.[t] ?? {}, remote?.deleted?.[t] ?? {}, rows, lt[t] ?? {}, (r) => table.bulkPut(r), (ids) => table.bulkDelete(ids), { ...(mine[t] ?? {}) })
      next.tables[t] = out
      next.deleted[t] = deleted
    }
    // the PDFs and pictures: missing ones come from the folder; new ones go there (once each)
    await syncFiles(slot, write).catch((e) => console.warn('[orbit] sync folder: files', e))
    if (write || !remote) {
      const w = await OrbitNative.syncWrite({ slot, path: 'library.json', text: JSON.stringify(next) }).catch(() => ({ ok: false }))
      if (!w.ok) all = false
    } else all = false
  }
  // only once every folder has it: forget what was deleted and made here
  if (write && all) {
    for (const t of LIB_TABLES) delete lt[t]
    await db.syncMeta.put({ key: TOMB_KEY, value: lt })
    await forgetNew([...LIB_TABLES], since)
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
  const mine = await localNew()
  const since = nowIso()
  let all = true
  const ownedHere = async () =>
    ((await db.canvasObjects.where('ownerId').startsWith(`${id}:`).toArray()) as unknown as Rec[]).concat((await db.canvasObjects.where('ownerId').equals(id).toArray()) as unknown as Rec[])
  for (const slot of slots) {
    const path = `notebooks/${id}.json`
    const remote = await readJson<ItemsFile>(slot, path)
    if (remote === 'wait') {
      all = false
      continue
    }
    if (!remote && !write) continue
    const { out, deleted, changed } = await mergeRecords(
      key,
      remote?.items ?? {},
      remote?.deleted ?? {},
      await ownedHere(),
      lt[key] ?? {},
      (r) => db.canvasObjects.bulkPut(r as unknown as CanvasObject[]),
      (ids) => db.canvasObjects.bulkDelete(ids),
      { ...(mine[key] ?? {}) },
    )
    changes += changed
    if (write) {
      const w = await OrbitNative.syncWrite({ slot, path, text: JSON.stringify({ v: 1, at: nowIso(), items: out, deleted } satisfies ItemsFile) }).catch(() => ({ ok: false }))
      if (!w.ok) all = false
    }
  }
  if (write && all) {
    delete lt[key]
    await db.syncMeta.put({ key: TOMB_KEY, value: lt })
    await forgetNew([key], since)
  }
  return changes
}

async function syncFiles(slot: string, write: boolean) {
  trail(`sync folders: files ${write ? 'write' : 'read'}`)
  const there = new Set((await OrbitNative.syncList({ slot, dir: 'files' })).names)
  const read = await readJson<Record<string, { name: string; type: string; size: number; createdAt: string }>>(slot, 'files.json')
  if (read === 'wait') return // iCloud hasn't brought the folder's list yet: never written over
  const index = read ?? {}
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

/** the simulator's checks (ORBITTEST): sync folder "other" points at an empty test folder */
export async function selfTestSync() {
  const log = (name: string, ok: boolean, more = '') => console.log(`ORBITTEST sync ${name} ${ok ? 'PASS' : 'FAIL'} ${more}`)
  try {
    await startFolderSync()
    const slots = await syncSlotsOn()
    log('test folder on', slots.includes('other'), slots.join(','))
    log('unreachable folder waits', (await readJson('gdrive', 'library.json')) === 'wait')
    // a notebook made here; the folder says it was deleted later (another device, a wrong clock): it stays
    const id = `selftest-new-${Date.now()}`
    const now = nowIso()
    await db.table('documents').add({ id, title: 'Sync test', kind: 'notebook', pages: [], favorite: false, paper: 'white', isPlanner: false, createdAt: now, updatedAt: now })
    await new Promise((r) => setTimeout(r, 600))
    const later = new Date(Date.now() + 3600e3).toISOString()
    await OrbitNative.syncWrite({ slot: 'other', path: 'library.json', text: JSON.stringify({ v: 1, at: later, tables: {}, deleted: { documents: { [id]: later } } }) })
    await syncLibrary(false)
    log('new work kept', !!(await db.documents.get(id)))
    // a folder file that doesn't read whole (as iCloud's half-downloaded copy): never written over
    await OrbitNative.syncWrite({ slot: 'other', path: 'library.json', text: '{"v":1,"tab' })
    await syncLibrary(true)
    const after = await OrbitNative.syncRead({ slot: 'other', path: 'library.json' })
    log('unread file not overwritten', after.text === '{"v":1,"tab', String(after.text?.length))
    log('still waiting to sync', !!(await localNew()).documents?.[id])
    // the folder readable again: written, with the notebook, and then no longer "waiting"
    await OrbitNative.syncWrite({ slot: 'other', path: 'library.json', text: JSON.stringify({ v: 1, at: now, tables: {}, deleted: {} }) })
    await syncLibrary(true)
    const lib = JSON.parse((await OrbitNative.syncRead({ slot: 'other', path: 'library.json' })).text ?? '{}') as LibraryFile
    log('written to folder', !!lib.tables?.documents?.[id])
    log('no longer waiting', !(await localNew()).documents?.[id])
    // a record with no dates still goes to the folder
    const { out } = await mergeRecords('t', {}, {}, [{ id: 'x' }], {}, async () => {}, async () => {})
    log('undated record kept', !!out.x)
    await db.documents.delete(id)
  } catch (e) {
    log('error', false, String(e))
  }
}
