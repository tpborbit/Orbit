import Dexie, { type Table, type Transaction } from 'dexie'
import { db } from '../../db/db'
import { Capacitor } from '@capacitor/core'
import { OrbitNative, isAndroidApp, isIosApp, trail } from '../../native'
import { copyPictureToNative, ensureCopied } from '../../pdf/nativePdf'
import { joinDocs } from '../../db/pagesMerge'
import { create } from 'zustand'
import { setNotebooksInCloud } from '../../sync/held'
import { bringFrom, fileCame } from '../../sync/bring'
import { purgeTx, remoteTx, wipeTx } from '../../db/wipe'
import { filesNeeded } from '../../db/trash'
import type { CanvasObject, OrbitDocument } from '../../db/types'

/** where there is a folder to keep in step with: the iPad and iPhone apps, and Android (one chosen folder) */
const hasFolders = () => isIosApp || isAndroidApp

/**
 * Sync folders: Orbit's library kept in a folder you pick in iCloud Drive, Google Drive, OneDrive or anywhere in
 * Files, so your devices share it through that service (on top of, or without, the Orbit account's own sync).
 *
 * In the folder ("Orbit Sync"):
 *   library.json            every record of the library's tables (not notebook ink), and deletions
 *   notebooks/<id>.json     one notebook's (or whiteboard's) items, and their deletions
 *   files/<id>              the PDFs and pictures, each written once
 *
 * When: a change to the library goes a few seconds after the last one, a notebook's items when it closes (and now and
 * then while it is open, in a pause); everything when Samut is left. Read when Samut opens or comes back, when a
 * notebook opens, and as soon as the folder's files have changed (looked at every half minute). Merging: for each record the newest wins
 * (updatedAt); a deletion wins over anything older than it.
 */
const LIB_TABLES = ['workspaces', 'boards', 'documents', 'tasks', 'projects', 'goals', 'events', 'habits', 'habitLogs', 'dayPlans', 'focusSessions', 'notes', 'videoCategories', 'videos', 'playlists', 'folders', 'cards', 'handwritings', 'recordings', 'stickers', 'trash'] as const
/** a table's key: a day's plan has no id, its date is its key (kept by id they all fell onto one another) */
const keyOf = (r: Rec): string => r.id ?? String(r.date ?? '')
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

// ---- deletions made here, and records made or changed here, remembered until every sync folder has them

const TOMB_KEY = 'folderSyncDeleted'
const NEW_KEY = 'folderSyncNew'

/** A list kept in syncMeta, read once and then changed in memory (saved a moment later). Called from the tables'
 *  hooks, which run inside the app's own transaction: syncMeta isn't part of that one, so it's read and written
 *  outside it (inside, every read failed with "object store was not found" and the note was lost). */
function remembered(key: string, wait: number) {
  let list: Tomb | undefined
  let loading: Promise<Tomb> | undefined
  let timer: ReturnType<typeof setTimeout> | undefined
  const load = (): Promise<Tomb> => {
    if (list) return Promise.resolve(list)
    // (one read, however many ask at once: a second one used to replace the list the first had already added to)
    loading ??= Dexie.ignoreTransaction(async () => {
      try {
        return (list = ((await db.syncMeta.get(key))?.value as Tomb | undefined) ?? {})
      } finally {
        loading = undefined
      }
    })
    return loading
  }
  const save = () => db.syncMeta.put({ key, value: list ?? {} })
  const note = (table: string, id: string, tries = 0) => {
    const at = nowIso()
    load().then(
      (t) => {
        ;(t[table] ??= {})[id] = at
        clearTimeout(timer)
        timer = setTimeout(() => void save().catch((e) => console.warn('[orbit] sync folder: note not saved', e)), wait)
        soon(table)
      },
      // the database is busy: a moment later again
      () => tries < 5 && setTimeout(() => note(table, id, tries + 1), 1000),
    )
  }
  /** the list as it is now (what a pass takes along) */
  const now = async (): Promise<Tomb> => structuredClone(await load())
  /** these notes are in the folders now (one made since then waits for the next time). Not by the clock: one that was
   *  a day ahead kept everything noted meanwhile waiting for a day */
  const forget = async (tables: string[], taken: Tomb) => {
    const t = await load()
    for (const k of tables) for (const [id, at] of Object.entries(taken[k] ?? {})) if (t[k]?.[id] === at) delete t[k][id]
    await save()
  }
  const clear = async () => {
    clearTimeout(timer)
    list = {}
    await db.syncMeta.delete(key)
  }
  return { load, now, note, forget, clear }
}
// (a deletion is written down at once: Samut ended half a second later brought the thing back)
const tombs = remembered(TOMB_KEY, 0)
const news = remembered(NEW_KEY, 300)
const localTombs = tombs.load
const localNew = news.load

/** (until the iPad has said which folders are on, changes are noted: they may matter) */
const watching = () => !slotsKnown || slotsOn.length > 0 || slotsWanted.length > 0
/** deletions are noted also while the folder is switched off, once there was one: it doesn't bring them back when it's on again */
const USED = 'orbit-sync-folder-used'
let used = false
try {
  used = localStorage.getItem(USED) === '1'
} catch {
  /* not kept then */
}
const setUsed = (v: boolean) => {
  used = v
  try {
    if (v) localStorage.setItem(USED, '1')
    else localStorage.removeItem(USED)
  } catch {
    /* only until Samut closes then */
  }
}
/** what the merge itself writes isn't "made here" */
const mergeTx = new WeakSet<Transaction>()

let started = false
/** something that runs by itself didn't work this time: it's tried again later */
const late = (e: unknown) => console.warn('[orbit] sync folder', e)
let slotsOn: string[] = []
let slotsKnown = false
/** switched on by the person, whether the iPad can reach them now or not */
let slotsWanted: string[] = []

export async function syncSlotsOn(): Promise<string[]> {
  if (!hasFolders()) return []
  try {
    const r = await OrbitNative.syncSlots()
    slotsOn = r.on
    slotsWanted = r.wanted ?? r.on
    slotsKnown = true
    if (slotsWanted.length && !used) setUsed(true)
  } catch {
    slotsOn = []
  }
  return slotsOn
}

let watched = false
/** note what is made, changed and deleted from here on */
export function watchChanges() {
  if (watched || !hasFolders()) return
  watched = true
  // a PDF or picture deleted for good: the folder must not bring it back
  db.files.hook('deleting', (pk, _obj, tx) => {
    if ((watching() || used) && !mergeTx.has(tx) && !wipeTx.has(tx)) tombs.note('files', String(pk))
  })
  db.files.hook('creating', (pk, obj, tx) => {
    if (watching() && !mergeTx.has(tx) && !remoteTx.has(tx)) news.note('files', String(pk ?? obj.id))
  })
  for (const t of [...LIB_TABLES, 'canvasObjects'] as const) {
    // notebook items are remembered under their notebook
    const listOf = (o: Rec | undefined) => (t === 'canvasObjects' ? `items:${notebookOf(o?.ownerId ?? '')}` : t)
    const skip = (tx: Transaction) => !watching() || mergeTx.has(tx) || wipeTx.has(tx) || remoteTx.has(tx)
    const skipGone = (tx: Transaction) => !(watching() || used) || mergeTx.has(tx) || wipeTx.has(tx)
    db.table(t).hook('deleting', (pk, obj, tx) => {
      // (a notebook removed from the bin: another iPad may have it back, so its handwriting isn't deleted there)
      if (!skipGone(tx) && !(t === 'canvasObjects' && purgeTx.has(tx))) tombs.note(listOf(obj as Rec | undefined), String(pk))
    })
    db.table(t).hook('creating', (pk, obj, tx) => {
      if (!skip(tx)) news.note(listOf(obj as Rec), String(pk ?? keyOf(obj as Rec)))
    })
    db.table(t).hook('updating', (_m, pk, obj, tx) => {
      if (!skip(tx)) news.note(listOf(obj as Rec), String(pk))
    })
  }
}

/** at start: read the library from every sync folder, then keep in step with it */
export async function startFolderSync() {
  if (started || !hasFolders()) return
  started = true
  watchChanges()
  keepInStep()
  // something couldn't get across, or the folder couldn't be found: tried again by itself
  setInterval(() => {
    if (document.visibilityState === 'visible' && useFolders.getState().phase === 'waiting' && navigator.onLine) void fillFolders().catch(late)
  }, 10 * 60_000)
  // everything is in the folder and only the cloud's own upload is left: looked at more often, so Settings doesn't go
  // on saying it isn't finished for ten minutes after it is
  setInterval(() => {
    const s = useFolders.getState()
    if (document.visibilityState !== 'visible' || s.phase !== 'waiting' || s.problem || s.out || s.in || !s.up || filling) return
    void uploadsLeft(s.on).then((up) => {
      if (up === 0) void checkFolders().catch(late)
      else if (up !== undefined && useFolders.getState().phase === 'waiting') useFolders.setState({ up })
    })
  }, 20_000)
  if (!(await syncSlotsOn()).length) {
    if (!slotsKnown) return
    if (slotsWanted.length) {
      // a folder was chosen, but the iPad can't find it any more: what waits for it is kept, and until it's back
      // Orbit's cloud (when signed in) has the notebooks again
      setNotebooksInCloud(true)
      useFolders.setState({ on: slotsWanted, phase: 'waiting', problem: 'folder' })
      return
    }
    // nothing syncs: drop what an earlier build noted while sync was off
    await news.clear().catch(() => {})
    useFolders.setState({ on: [], phase: 'off' })
    return
  }
  useFolders.setState({ on: slotsOn, phase: 'working' })
  await syncLibrary(false).catch((e) => console.warn('[orbit] sync folder: library', e))
  // whatever didn't get across last time (Orbit closed too soon, the folder out of reach), once Orbit has settled
  setTimeout(() => void fillFolders().catch(late), 15_000)
}

// ---- the whole library in the folder

export interface FoldersState {
  on: string[]
  /** waiting: something couldn't get across yet (it's tried again) */
  phase: 'off' | 'working' | 'waiting' | 'done'
  /** notebooks and files looked at, of how many */
  done: number
  total: number
  /** still to go to the folder, and still to come from it */
  out: number
  in: number
  /** in the folder here, but iCloud hasn't taken it up yet */
  up: number
  problem: '' | 'folder' | 'full'
  /** when everything was last seen to be in the folder */
  at: number
}
export const useFolders = create<FoldersState>(() => ({ on: [], phase: 'off', done: 0, total: 0, out: 0, in: 0, up: 0, problem: '', at: 0 }))

const ALL_KEY = 'folderSyncAll'
/** 'write': the next fill writes every notebook (a folder just switched on: what changed while it was off wasn't
 *  noted). 'keep': and nothing here is taken away by an old deletion in the folder (a backup was restored) */
type All = { how: 'write' | 'keep'; at: number }
const wantAll = async () => (await db.syncMeta.get(ALL_KEY))?.value as All | undefined
const askAll = async (how: All['how']) => db.syncMeta.put({ key: ALL_KEY, value: { how, at: Date.now() + Math.random() } satisfies All })
/** the library ('library') and notebooks whose last write didn't reach every folder */
const unfinished = new Set<string>()

let filling: Promise<void> | undefined
/** Every notebook into the folder, and those only the folder has into here. (A notebook's own file is written when it
 *  closes: the ones made before the folder was chosen, and never opened since, were missing from it.) */
export function fillFolders(): Promise<void> {
  return (filling ??= fill()
    .catch((e) => {
      console.warn('[orbit] sync folder: fill', e)
      useFolders.setState({ phase: 'waiting', problem: 'folder' })
    })
    .finally(() => (filling = undefined)))
}

/** the notebooks and whiteboards that have something on their pages */
async function drawnOn(): Promise<Set<string>> {
  const here = await booksHere()
  try {
    const owners = (await db.canvasObjects.orderBy('ownerId').uniqueKeys()) as string[]
    return new Set(owners.map(notebookOf).filter((id) => here.has(id)))
  } catch {
    // (WebKit now and then can't walk through the list: "Unable to open cursor". Then each notebook is asked for)
    const out = new Set<string>()
    for (const id of here) if ((await db.canvasObjects.where('ownerId').equals(id).count()) || (await db.canvasObjects.where('ownerId').startsWith(`${id}:`).count())) out.add(id)
    return out
  }
}

/** every notebook and whiteboard here, those in the Recycle Bin too (another iPad can bring them back) */
async function booksHere(): Promise<Set<string>> {
  const ids = new Set([...(await db.documents.toCollection().primaryKeys()), ...(await db.boards.toCollection().primaryKeys())] as string[])
  for (const t of await db.trash.toArray()) for (const d of [t.payload.document, ...(t.payload.documents ?? []), t.payload.board]) if (d) ids.add(d.id)
  return ids
}

/** none switched on, or the one that is can't be found */
function noFolder() {
  if (slotsWanted.length) useFolders.setState({ on: slotsWanted, phase: 'waiting', problem: 'folder' })
  else useFolders.setState({ on: [], phase: 'off' })
}

async function fill() {
  const slots = await syncSlotsOn()
  if (!slots.length) return noFolder()
  useFolders.setState({ on: slots, phase: 'working', done: 0, total: 0, problem: '' })
  await syncLibrary(true)
  const drawn = await drawnOn()
  const here = await booksHere()
  const all = await wantAll()
  // true: written (and read), false: only read
  const todo = new Map<string, boolean>()
  for (const slot of slots) {
    const have = new Set((await OrbitNative.syncList({ slot, dir: 'notebooks' })).names.map((n) => n.replace(/\.json$/, '')))
    for (const id of drawn) if (all || !have.has(id)) todo.set(id, true)
    for (const id of have) if (here.has(id) && !drawn.has(id) && !todo.has(id)) todo.set(id, false)
  }
  // the last write didn't reach the folder
  for (const id of unfinished) {
    if (id === 'library') continue
    if (here.has(id)) todo.set(id, true)
    else unfinished.delete(id)
  }
  // changed since they last got there
  for (const list of [await localNew(), await localTombs()])
    for (const [k, v] of Object.entries(list)) if (k.startsWith('items:') && Object.keys(v).length && here.has(k.slice(6))) todo.set(k.slice(6), true)
  useFolders.setState({ total: todo.size })
  for (const [id, write] of todo) {
    if (!slotsOn.length) return // (switched off meanwhile)
    await syncNotebook(id, write)
    useFolders.setState((s) => ({ done: s.done + 1 }))
    // (never in the way of writing)
    await new Promise((r) => setTimeout(r, 30))
  }
  // every notebook read and written, in every folder: only then is this over (asked for again meanwhile: once more)
  if (all && !unfinished.has('library') && ![...todo.keys()].some((id) => unfinished.has(id)) && (await wantAll())?.at === all.at) await db.syncMeta.delete(ALL_KEY)
  await checkFolders()
}

/** files the cloud still has to take up (undefined: it can't be asked now) */
async function uploadsLeft(slots: string[]): Promise<number | undefined> {
  let up = 0
  for (const slot of slots) {
    const h = await OrbitNative.syncHealth({ slot }).catch(() => undefined)
    if (!h || h.full) return undefined
    up += h.uploading ?? 0
  }
  return up
}

/** is everything there, and everything here? */
export async function checkFolders(): Promise<FoldersState> {
  const slots = slotsOn.length ? slotsOn : await syncSlotsOn()
  if (!slots.length) {
    noFolder()
    return useFolders.getState()
  }
  let out = 0
  let into = 0
  let up = 0
  let problem: FoldersState['problem'] = ''
  const drawn = await drawnOn()
  const files = new Set((await db.files.toCollection().primaryKeys()) as string[])
  const here = await booksHere()
  const waiting = await localNew()
  const goneHere = await localTombs()
  // records (notebooks' names and pages, recordings, tasks…) not in the folder yet
  for (const t of LIB_TABLES) out += Object.keys(waiting[t] ?? {}).length + Object.keys(goneHere[t] ?? {}).length
  out += unfinished.size
  if (!out && (await wantAll())) out = 1
  const docs = (await db.documents.toCollection().primaryKeys()) as string[]
  for (const slot of slots) {
    try {
      const lib = await readJson<LibraryFile>(slot, 'library.json')
      if (lib === 'wait' || !lib) out++
      else for (const id of docs) if (!lib.tables?.documents?.[id]) out++
      const books = new Set((await OrbitNative.syncList({ slot, dir: 'notebooks' })).names.map((n) => n.replace(/\.json$/, '')))
      for (const id of drawn) if (!books.has(id) || Object.keys(waiting[`items:${id}`] ?? {}).length) out++
      for (const id of books) if (here.has(id) && !drawn.has(id)) {
        // (an emptied notebook has a file without anything in it)
        const r = await readJson<ItemsFile>(slot, `notebooks/${id}.json`)
        // (what is in it may all be erased by now)
        if (r === 'wait' || Object.entries(r?.items ?? {}).some(([k, x]) => !(r?.deleted?.[k] !== undefined && r.deleted[k] >= stamp(x)))) into++
      }
      const there = new Set((await OrbitNative.syncList({ slot, dir: 'files' })).names)
      const index = await readJson<Record<string, unknown>>(slot, 'files.json')
      const gone = await goneFiles(slot)
      if (index === 'wait' || gone === 'wait') out++
      else {
        for (const id of files) if (!there.has(id) && !gone[id] && ((await db.files.get(id))?.size ?? 0) > 0) out++
        // (listed, but its iPad couldn't copy it into the folder yet: nothing to wait for here)
        for (const id of Object.keys(index ?? {})) if (!files.has(id) && !gone[id] && there.has(id)) into++
      }
      const h = await OrbitNative.syncHealth({ slot }).catch(() => ({ full: false, uploading: 0 }))
      if (h.full) problem = 'full'
      up += h.uploading ?? 0
    } catch {
      problem ||= 'folder'
    }
  }
  const all = !out && !problem
  useFolders.setState((s) => ({ on: slots, out, in: into, up, problem, phase: all && !into && !up ? 'done' : 'waiting', at: all ? Date.now() : s.at }))
  return useFolders.getState()
}

/** PDFs and pictures deleted for good on one of the devices (id → when) */
async function goneFiles(slot: string): Promise<Record<string, string> | 'wait'> {
  const r = await readJson<Record<string, string>>(slot, 'files-deleted.json')
  return r === 'wait' ? r : (r ?? {})
}

/** Settings › Where your notes are kept: this folder on (it's picked first when there's none) or off */
export async function chooseFolder(slot: string, on: boolean, home = false): Promise<boolean> {
  if (on && (home || !slotsOn.includes(slot))) await askAll((await wantAll())?.how ?? 'write')
  const r = await OrbitNative.syncSet({ slot, on, ...(home ? { home } : {}) })
  known.clear()
  await syncSlotsOn()
  if (!slotsWanted.length) {
    // no folder of their own any more: Orbit's cloud (when signed in) carries the notebooks again
    setNotebooksInCloud(true)
    useFolders.setState({ on: [], phase: 'off', out: 0, in: 0, up: 0, problem: '' })
  } else void Promise.resolve(filling).then(fillFolders).catch(() => {}) // (one that's running doesn't know this folder)
  return r.on
}

/** every sync folder off (another account starts here, or a backup was restored). `keep`: when one is switched on
 *  again, what is here now stays, whatever was deleted in the folder before */
export async function foldersOff(keep = false): Promise<string[]> {
  if (!hasFolders()) return []
  await syncSlotsOn()
  clearTimeout(soonTimer)
  const was = slotsWanted
  for (const slot of was) await OrbitNative.syncSet({ slot, on: false })
  if (keep) await askAll('keep')
  else await db.syncMeta.delete(ALL_KEY)
  await syncSlotsOn()
  // what is running ends first: nothing from the folder arrives after this
  await filling
  while (turns.size) await Promise.all(turns.values())
  unfinished.clear()
  setNotebooksInCloud(true)
  // (before a restore they are kept until it worked: forgetFolderNotes)
  if (!keep) await forgetFolderNotes()
  useFolders.setState({ on: [], phase: 'off', out: 0, in: 0, up: 0, problem: '' })
  return was
}

/** what was noted for the folder (made and deleted here) no longer counts */
export async function forgetFolderNotes() {
  setUsed(slotsWanted.length > 0)
  await tombs.clear()
  await news.clear()
}

function notebookOf(ownerId: string) {
  return ownerId.split(':')[0]
}

/** what was joined from several versions of a file → which read it was (written back, exactly those are settled) */
const joined = new WeakMap<object, number>()

/** what two versions of one of the folder's files hold together: of each record the newest, every deletion */
export function joinVersions<T>(path: string, a: T, b: T): T {
  const newest = (table: string, x: Record<string, Rec> = {}, y: Record<string, Rec> = {}) => {
    const out = { ...x }
    for (const [id, r] of Object.entries(y)) {
      const mine = out[id]
      if (!mine) out[id] = r
      else {
        const [top, other] = stamp(r) > stamp(mine) ? [r, mine] : [mine, r]
        out[id] = table === 'documents' ? (joinDocs(top as unknown as OrbitDocument, other as unknown as OrbitDocument) as unknown as Rec) : top
      }
    }
    return out
  }
  const latest = (x: Record<string, string> = {}, y: Record<string, string> = {}) => {
    const out = { ...x }
    for (const [id, at] of Object.entries(y)) if (!out[id] || out[id] < at) out[id] = at
    return out
  }
  if (path === 'library.json') {
    const [x, y] = [a, b] as unknown as LibraryFile[]
    const names = new Set([...Object.keys(x.tables ?? {}), ...Object.keys(y.tables ?? {}), ...Object.keys(x.deleted ?? {}), ...Object.keys(y.deleted ?? {})])
    const out: LibraryFile = { ...x, tables: {}, deleted: {} }
    for (const t of names) {
      out.tables[t] = newest(t, x.tables?.[t], y.tables?.[t])
      out.deleted[t] = latest(x.deleted?.[t], y.deleted?.[t])
    }
    return out as unknown as T
  }
  if (path.startsWith('notebooks/')) {
    const [x, y] = [a, b] as unknown as ItemsFile[]
    return { ...x, items: newest('items', x.items, y.items), deleted: latest(x.deleted, y.deleted) } as unknown as T
  }
  if (path === 'files-deleted.json') return latest(a as Record<string, string>, b as Record<string, string>) as unknown as T
  return { ...(b as object), ...(a as object) } as T
}

async function writeJson(slot: string, path: string, value: unknown, from?: object | null): Promise<boolean> {
  const settled = from ? joined.get(from) : undefined
  return (await OrbitNative.syncWrite({ slot, path, text: JSON.stringify(value), ...(settled ? { settled } : {}) }).catch(() => ({ ok: false }))).ok
}

/** a file in the folder: its contents, null when the folder doesn't have it, or 'wait' when it can't be trusted yet
 *  (iCloud hasn't downloaded it, the folder can't be reached, or it doesn't read whole) — then nothing is merged
 *  from or written over that folder this time */
async function readJson<T>(slot: string, path: string): Promise<T | null | 'wait'> {
  const r = await OrbitNative.syncRead({ slot, path }).catch(() => ({ exists: true, pending: true }) as { exists: boolean; pending?: boolean; text?: string; error?: string; others?: string[]; at?: number })
  if (r.pending || r.error) return 'wait'
  if (!r.exists) return null
  if (!r.text) return brokenFile(slot, path, '')
  try {
    const mine = JSON.parse(r.text) as T
    if (!r.others?.length) return mine
    // two iPads wrote it while they couldn't see each other: iCloud kept both, and both count
    const all = r.others.map((t) => JSON.parse(t) as T)
    const whole = all.reduce((a, b) => joinVersions(path, a, b), mine)
    if (r.at) joined.set(whole as object, r.at)
    return whole
  } catch {
    return brokenFile(slot, path, r.text)
  }
}

/** A file that is here and up to date, but isn't whole (an iPad ended while writing it, an app that cleaned up). The same
 *  again after ten minutes: it's put aside under "broken" and written anew from what the iPads have. */
const BROKEN_FOR = 10 * 60_000
const broken = new Map<string, { text: string; since: number }>()
async function brokenFile(slot: string, path: string, text: string): Promise<'wait' | null> {
  const k = `${slot}/${path}`
  const was = broken.get(k)
  if (!was || was.text !== text) {
    broken.set(k, { text, since: Date.now() })
    return 'wait'
  }
  if (Date.now() - was.since < BROKEN_FOR) return 'wait'
  if (text && !(await OrbitNative.syncWrite({ slot, path: `broken/${path.replace(/\//g, '-')}-${Date.now()}`, text }).catch(() => ({ ok: false }))).ok) return 'wait'
  broken.delete(k)
  // what the other iPads had only there goes in again when they next write; here everything is written
  await askAll('write')
  return null
}

/** merge the folder's records into here; returns what the folder should hold afterwards */
async function mergeRecords(table: string, remote: Record<string, Rec>, remoteDeleted: Record<string, string>, localRows: Rec[], localDeleted: Record<string, string>, put: (r: Rec[]) => Promise<unknown>, del: (ids: string[]) => Promise<unknown>, madeHere: Record<string, string> = {}) {
  const local = new Map(localRows.map((r) => [keyOf(r), r]))
  const deleted: Record<string, string> = { ...remoteDeleted }
  for (const [id, at] of Object.entries(localDeleted)) if (!deleted[id] || deleted[id] < at) deleted[id] = at
  // made or changed here and not in the folders yet: kept, whatever the folder says
  for (const id of Object.keys(madeHere)) if (local.has(id)) delete deleted[id]
  const toPut: Rec[] = []
  const toDel: string[] = []
  for (const r of Object.values(remote)) {
    // (by its own key: an older Orbit wrote the day plans under "undefined")
    const id = keyOf(r)
    const mine = local.get(id)
    if (deleted[id] !== undefined && deleted[id] >= stamp(r)) continue
    if (table === 'documents' && mine) {
      // the newest, with the pages only the other one has
      const newer = stamp(r) > stamp(mine)
      const best = newer ? r : mine
      const both = joinDocs(best as unknown as OrbitDocument, (newer ? mine : r) as unknown as OrbitDocument) as unknown as Rec
      if (newer || both !== best) toPut.push(both)
      continue
    }
    if (!mine || stamp(r) > stamp(mine)) toPut.push(r)
  }
  for (const [id, at] of Object.entries(deleted)) {
    const mine = local.get(id)
    if (mine && at >= stamp(mine)) toDel.push(id)
  }
  if (toPut.length) await put(toPut)
  if (toDel.length) await del(toDel)
  // what the folder holds now: everything here that isn't deleted, and the deletions
  const out: Record<string, Rec> = {}
  const gone = new Set(toDel)
  for (const r of [...localRows.filter((r) => !gone.has(keyOf(r))), ...toPut]) {
    const id = keyOf(r)
    if (!(deleted[id] !== undefined && deleted[id] >= stamp(r))) out[id] = r
  }
  // forget deletions older than 60 days (every device has seen them by then)
  const old = new Date(Date.now() - 60 * 864e5).toISOString()
  for (const id of Object.keys(deleted)) if (deleted[id] < old) delete deleted[id]
  return { out, deleted, changed: toPut.length + toDel.length, toPut, toDel }
}

/** read this iPad's rows, merge, write: one step, so a change made meanwhile is never overwritten by the folder's */
function mergeTable<T>(table: string, work: () => Promise<T>): Promise<T> {
  return db.transaction('rw', db.table(table), (tx) => {
    mergeTx.add(tx)
    return work()
  })
}

/** the library: read every sync folder, merge, and (write) put the merged library back */
export function syncLibrary(write: boolean): Promise<void> {
  return inTurn('library', () => libraryPass(write))
}

/** the library's passes one after another, and each notebook's: two at once (a notebook closing while the library is
 *  still being read) wrote each other's work away. A notebook never waits for the library's files. */
const turns = new Map<string, Promise<unknown>>()
function inTurn<T>(what: string, work: () => Promise<T>): Promise<T> {
  const p = (turns.get(what) ?? Promise.resolve()).then(work)
  const quiet = p.catch(() => {})
  turns.set(what, quiet)
  void quiet.then(() => turns.get(what) === quiet && turns.delete(what))
  return p
}

async function libraryPass(write: boolean) {
  trail(`sync folders: library ${write ? 'write' : 'read'}`)
  const slots = slotsOn.length ? slotsOn : await syncSlotsOn()
  if (!slots.length) return
  const lt = await tombs.now()
  const mine = await news.now()
  const keep = (await wantAll())?.how === 'keep'
  let all = true
  let filesTold = true
  for (const slot of slots) {
    const remote = await readJson<LibraryFile>(slot, 'library.json')
    if (remote === 'wait') {
      all = false
      continue
    }
    const next: LibraryFile = { v: 1, at: nowIso(), tables: {}, deleted: {} }
    for (const t of LIB_TABLES) {
      const table = db.table(t)
      const { out, deleted } = await mergeTable(t, async () =>
        mergeRecords(t, remote?.tables?.[t] ?? {}, remote?.deleted?.[t] ?? {}, (await table.toArray()) as Rec[], lt[t] ?? {}, (r) => table.bulkPut(r), (ids) => table.bulkDelete(ids), keep ? await everything(table) : { ...(mine[t] ?? {}) }),
      )
      next.tables[t] = out
      next.deleted[t] = deleted
    }
    // the PDFs and pictures: missing ones come from the folder; new ones go there (once each)
    if (!(await syncFiles(slot, write).catch((e) => (console.warn('[orbit] sync folder: files', e), false)))) filesTold = false
    if (write || !remote) {
      if (!(await writeJson(slot, 'library.json', next, remote))) all = false
    } else all = false
  }
  if (write) unfinished[all ? 'delete' : 'add']('library')
  // only once every folder has it: forget what was deleted and made here
  if (write && all) {
    await tombs.forget([...LIB_TABLES], lt)
    if (filesTold) {
      await tombs.forget(['files'], lt)
      await news.forget(['files'], mine)
    }
    await news.forget([...LIB_TABLES], mine)
  }
}

/** a notebook's (or whiteboard's) items: before it opens (read) and when it closes (write) */
export function syncNotebook(id: string, write: boolean): Promise<number> {
  return inTurn(id, () => notebookPass(id, write))
}

async function notebookPass(id: string, write: boolean): Promise<number> {
  trail(`sync folders: notebook ${write ? 'write' : 'read'}`)
  const slots = slotsOn.length ? slotsOn : await syncSlotsOn()
  if (!slots.length) return 0
  let changes = 0
  const lt = await tombs.now()
  const key = `items:${id}`
  const mine = await news.now()
  const keep = (await wantAll())?.how === 'keep'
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
    const { out, deleted, changed, toPut, toDel } = await mergeTable('canvasObjects', async () =>
      mergeRecords(
        key,
        remote?.items ?? {},
        remote?.deleted ?? {},
        await ownedHere(),
        lt[key] ?? {},
        (r) => db.canvasObjects.bulkPut(r as unknown as CanvasObject[]),
        (ids) => db.canvasObjects.bulkDelete(ids),
        keep ? Object.fromEntries((await ownedHere()).map((r) => [r.id, since])) : { ...(mine[key] ?? {}) },
      ),
    )
    changes += changed
    // the notebook opened before a slow folder answered: it shows them now, like another device's ink
    if (changed) window.dispatchEvent(new CustomEvent('orbit:remote-canvas', { detail: { changed: toPut, deleted: toDel } }))
    if (write) {
      if (!(await writeJson(slot, path, { v: 1, at: nowIso(), items: out, deleted } satisfies ItemsFile, remote))) all = false
    }
  }
  if (write) unfinished[all ? 'delete' : 'add'](id)
  if (write && all) {
    await tombs.forget([key], lt)
    await news.forget([key], mine)
  }
  return changes
}

/** files another device deleted for good that nothing here uses either (looked up once) */
const unused = new Set<string>()

async function everything(table: Table): Promise<Record<string, string>> {
  return Object.fromEntries(((await table.toCollection().primaryKeys()) as unknown[]).map((k) => [String(k), nowIso()]))
}

type Listed = { name: string; type: string; size: number; createdAt: string }
/** one file out of the folder (once, however many ask for it) */
const coming = new Map<string, Promise<boolean>>()
function fromFolder(slot: string, id: string, m: Listed): Promise<boolean> {
  let p = coming.get(id)
  if (!p) {
    p = (async () => {
      if (await db.files.get(id)) return true
      const r = await OrbitNative.syncCopy({ slot, path: `files/${id}`, fileId: id, pdf: m.type === 'application/pdf', toFolder: false }).catch(() => ({ ok: false, path: undefined }))
      if (!r.ok || !r.path) return false
      const blob = await fetch(Capacitor.convertFileSrc(r.path)).then((x) => (x.ok ? x.blob() : null)).catch(() => null)
      if (!blob) return false
      await db.files.put({ id, name: m.name, type: m.type, size: m.size, createdAt: m.createdAt, blob: new Blob([blob], { type: m.type }) })
      fileCame(id)
      return true
    })().finally(() => coming.delete(id))
    coming.set(id, p)
  }
  return p
}
// a notebook opened before its PDF is here: that one comes now, beside the others
bringFrom(async (id) => {
  if (!slotsOn.length) return false
  let maybe = false
  for (const slot of slotsOn) {
    const index = await readJson<Record<string, Listed>>(slot, 'files.json')
    if (index === 'wait' || filling) maybe = true
    if (index === 'wait' || !index?.[id]) continue
    if (await fromFolder(slot, id, index[id])) return true
    maybe = true // (iCloud is still getting it)
  }
  return maybe ? null : false
})

/** true: the folder's lists of files (and of deleted ones) are as this device knows them */
async function syncFiles(slot: string, write: boolean): Promise<boolean> {
  trail(`sync folders: files ${write ? 'write' : 'read'}`)
  const there = new Set((await OrbitNative.syncList({ slot, dir: 'files' })).names)
  const read = await readJson<Record<string, { name: string; type: string; size: number; createdAt: string }>>(slot, 'files.json')
  if (read === 'wait') return false // iCloud hasn't brought the folder's list yet: never written over
  const index = read ?? {}
  const goneRead = await goneFiles(slot)
  if (goneRead === 'wait') return false
  const gone = { ...goneRead, ...((await localTombs()).files ?? {}) }
  // the folder's files this device doesn't have: copied file to file by the iPad into its own storage, then read
  // from there as a file (never as text, which ran the app out of memory on big PDFs)
  for (const id of Object.keys(index)) {
    if (!there.has(id) || gone[id] || (await db.files.get(id))) continue
    // (the one you're waiting for first; only while it is really being copied, as one the folder doesn't list yet
    // would hold this up, and this is part of what that one waits for)
    while (coming.size) await Promise.allSettled([...coming.values()])
    await fromFolder(slot, id, index[id])
  }
  if (!write) return false
  // this device's files the folder doesn't have (each written once)
  let changed = false
  const madeAgain = (await localNew()).files ?? {}
  let goneChanged = Object.keys(gone).length !== Object.keys(goneRead).length
  const here = new Set((await db.files.toCollection().primaryKeys()) as string[])
  const ask = Object.keys(gone).filter((id) => here.has(id) && !unused.has(id))
  const needed = await filesNeeded(ask)
  for (const id of ask) if (!needed.has(id)) unused.add(id)
  for (const id of Object.keys(gone)) {
    // still used in here (a copy of the notebook): it stays, and the others may have it again
    if (here.has(id) && ((madeAgain[id] ?? '') > gone[id] || needed.has(id))) {
      delete gone[id]
      goneChanged = true
    } else if (index[id]) {
      delete index[id]
      changed = true
    }
  }
  if (goneChanged && !(await writeJson(slot, 'files-deleted.json', gone, goneRead))) return false
  let missed = false
  for (const id of here) {
    if (gone[id] || (index[id] && there.has(id))) continue
    const f = await db.files.get(id)
    if (!f || !f.size) continue
    const listed = { name: f.name, type: f.type, size: f.size, createdAt: f.createdAt }
    if (there.has(id)) {
      index[id] = listed
      changed = true
      continue
    }
    // the iPad's own copy (made once, in small pieces), then copied file to file into the folder
    const pdf = f.type === 'application/pdf'
    if (pdf) await ensureCopied(id).catch(() => {})
    else await copyPictureToNative(id).catch(() => '')
    // listed only once it is there (no room for it: another iPad waited for it for ever)
    if ((await OrbitNative.syncCopy({ slot, path: `files/${id}`, fileId: id, pdf, toFolder: true }).catch(() => ({ ok: false }))).ok) {
      if (!index[id]) {
        index[id] = listed
        changed = true
      }
    } else missed = true
  }
  if (changed && !(await writeJson(slot, 'files.json', index, read))) return false
  return !missed
}

// ---- in step with the other iPads

/** the notebook open now, and whether its last ink has settled */
let openNow = ''
export const setOpenNotebook = (id: string) => void (openNow = id)
export const notebookClosed = (id: string) => void (openNow === id && (openNow = ''))

let soonTimer: ReturnType<typeof setTimeout> | undefined
let firstWaiting = 0
let lastInk = 0
/** something was noted: the library goes in a few seconds (after the last of several changes, at most a minute later) */
function soon(table: string) {
  if (table.startsWith('items:')) return void (lastInk = Date.now())
  if (!started || !slotsOn.length) return
  // (writing changes the open notebook's date all the time: that goes with its ink)
  if (table === 'documents' && openNow) return
  firstWaiting ||= Date.now()
  clearTimeout(soonTimer)
  soonTimer = setTimeout(() => void push().catch(late), Date.now() - firstWaiting > 60_000 ? 500 : openNow ? 20_000 : 6000)
}

const some = (t: Tomb, tables: readonly string[]) => tables.some((k) => Object.keys(t[k] ?? {}).length > 0)
/** is anything noted for the library that the folder doesn't have? */
const libraryWaits = async () => {
  const all = [...LIB_TABLES, 'files']
  return some(await localNew(), all) || some(await localTombs(), all) || unfinished.has('library')
}

/** what changed here, into the folder */
async function push(): Promise<void> {
  clearTimeout(soonTimer)
  firstWaiting = 0
  if (!slotsOn.length || filling || !(await libraryWaits().catch(() => false))) return
  await syncLibrary(true).catch((e) => console.warn('[orbit] sync folder: library', e))
  await seen()
  tell()
}

/** the state Settings shows, without looking through the whole folder again */
function tell() {
  if (filling || !slotsOn.length) return
  const s = useFolders.getState()
  if (unfinished.size) useFolders.setState({ phase: 'waiting', out: Math.max(s.out, unfinished.size) })
  else if (s.phase === 'done') useFolders.setState({ at: Date.now() })
  else void checkFolders().catch(late)
}

/** when the folder's files last changed, as this iPad last knew them */
const known = new Map<string, number>()
async function stats(slot: string): Promise<Record<string, number>> {
  const paths = ['library.json', 'files.json', ...(openNow ? [`notebooks/${openNow}.json`] : [])]
  return (await OrbitNative.syncStat({ slot, paths }).catch(() => ({ at: {} as Record<string, number> }))).at
}
/** they are as we know them now (we just read or wrote them) */
async function seen() {
  for (const slot of slotsOn) for (const [p, at] of Object.entries(await stats(slot))) known.set(`${slot}/${p}`, at)
}

let looking = false
/** has another iPad written? Then what it wrote comes here */
export async function pull(): Promise<void> {
  if (looking || filling || !slotsOn.length) return
  looking = true
  try {
    let library = false
    let notebook = false
    for (const slot of slotsOn)
      for (const [p, at] of Object.entries(await stats(slot))) {
        if (!at || known.get(`${slot}/${p}`) === at) continue
        if (p.startsWith('notebooks/')) notebook = true
        else library = true
      }
    const id = openNow
    if (notebook && id) await syncNotebook(id, false)
    if (library) await syncLibrary(await libraryWaits())
    if (library || notebook) await seen()
  } catch (e) {
    console.warn('[orbit] sync folder: looking', e)
  } finally {
    looking = false
  }
}

let lastNotebookPush = 0
/** the open notebook's ink, in a pause of the writing (every two minutes at most: a long notebook's file is big) */
async function pushOpen(now = false) {
  const id = openNow
  if (!id || !slotsOn.length || filling) return
  const key = `items:${id}`
  if (!some(await localNew(), [key]) && !some(await localTombs(), [key])) return
  if (!now && (Date.now() - lastInk < 12_000 || Date.now() - lastNotebookPush < 120_000)) return
  lastNotebookPush = Date.now()
  await syncNotebook(id, true)
  await push()
  await seen()
}

function keepInStep() {
  if (typeof document === 'undefined' || !document.addEventListener) return
  document.addEventListener('visibilitychange', () => {
    if (!slotsOn.length) return
    if (document.visibilityState === 'visible') return void setTimeout(() => void pull(), 400)
    // left: what is still here goes now, in the time iPadOS gives
    void (async () => {
      const t = await OrbitNative.beginBackground().catch(() => null)
      try {
        // (the last ink reaches the database a moment later)
        await new Promise((r) => setTimeout(r, 600))
        await push()
        await pushOpen(true)
      } catch (e) {
        late(e)
      } finally {
        if (t) await OrbitNative.endBackground(t).catch(() => {})
      }
    })()
  })
  setInterval(() => {
    if (document.visibilityState !== 'visible' || !slotsOn.length) return
    void pull().then(() => pushOpen()).catch(late)
  }, 30_000)
}

/** a notebook closed: its items, then the library (and new files), to every sync folder — in the background */
export function syncAfterClose(id: string) {
  if (openNow === id) openNow = ''
  if (!slotsOn.length) return
  setTimeout(() => {
    void syncNotebook(id, true)
      .then(() => syncLibrary(true))
      .then(seen)
      .then(() => (filling ? undefined : checkFolders()))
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
    // (in turn: a pass already under way had read the whole one, and wrote after this)
    await inTurn('library', () => OrbitNative.syncWrite({ slot: 'other', path: 'library.json', text: '{"v":1,"tab' }))
    // (changed now: a pass before this one may have taken it to the folder already)
    await db.documents.update(id, { title: 'Sync test 2', updatedAt: nowIso() })
    await new Promise((r) => setTimeout(r, 600))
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
