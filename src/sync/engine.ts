/* Local-first cloud sync.
 *
 * - The device's IndexedDB stays the source of truth; the app never waits for the network.
 * - Every local create/update/delete is noted (Dexie hooks) in `syncOutbox`, one entry per record.
 * - push: upload the current version of each noted record (files: bytes to Storage first).
 * - pull: download records changed on other devices since our last cursor and apply them —
 *   unless this device has a newer unsent change to the same record (it'll be uploaded and win).
 * - Runs after local changes (debounced), on open, when the app comes back to the foreground,
 *   when the network returns, and every 30 s while signed in. Last upload wins on conflicts.
 */
import type { Transaction } from 'dexie'
import { create } from 'zustand'
import { db } from '../db/db'
import { joinDocs } from '../db/pagesMerge'
import { purgeTx, remoteTx, wipeTx } from '../db/wipe'
import { filesNeeded } from '../db/trash'
import { bringFrom, fileCame } from './bring'
import { heldBack, notebooksInCloud, onHeldChange, setCloudRoom, setNotebooksInCloud } from './held'
import type { CanvasObject, OrbitDocument } from '../db/types'
import { backgroundSyncPreferred, finishInBackground, isAndroidApp, isNativeApp, keepSyncingInBackground } from '../native'
import { OfflineError, getBackend, isOffline, type AccessStatus, type CloudSpace, type RemoteRow, type SyncBackend, type SyncUser } from './backend'

/** everything the user owns; `thumbs` is a rebuildable cache, the sync tables are local */
export const SYNCED_TABLES = [
  'workspaces',
  'boards',
  'canvasObjects',
  'documents',
  'files',
  'tasks',
  'projects',
  'goals',
  'events',
  'habits',
  'habitLogs',
  'dayPlans',
  'focusSessions',
  'notes',
  'videoCategories',
  'videos',
  'playlists',
  'settings',
  'folders',
  'recordings',
  'stickers',
  'cards',
  'handwritings',
  'trash',
] as const

export type SyncState = 'off' | 'idle' | 'syncing' | 'offline' | 'error' | 'choose'
export const useSync = create<{
  state: SyncState
  user: SyncUser | null
  pending: number
  lastSync: number | null
  error: string | null
  notice: string | null
  /** the first sign-in check has finished (gate can decide) */
  authChecked: boolean
  /** has the admin let this account in? (null when signed out) */
  access: AccessStatus | null
  /** room for files in the account's cloud (null: not known) */
  space: CloudSpace | null
  /** files that wait on this device because that cloud is full */
  noRoom: number
}>(() => ({
  space: null,
  noRoom: 0,
  access: null,
  notice: null,
  authChecked: false,
  state: 'off',
  user: null,
  pending: 0,
  lastSync: null,
  error: null,
}))

/* ------------------------------ change tracking ------------------------------ */

let stamp = Date.now()
const pendingNotes = new Map<string, { table: string; key: string; op: 'put' | 'delete'; when: string; purged?: boolean }>()
let flushTimer = 0

function note(tx: Transaction | undefined, table: string, key: unknown, op: 'put' | 'delete') {
  if (key === undefined || key === null) return
  if (tx && remoteTx.has(tx)) return // applying a download — not a local change
  // a backup put in place of what was here isn't the person deleting: nothing goes from the account for it
  if (tx && wipeTx.has(tx) && op === 'delete') return
  const k = `${table}:${String(key)}`
  const purged = op === 'delete' && table === 'canvasObjects' && !!tx && purgeTx.has(tx)
  pendingNotes.set(k, { table, key: String(key), op, when: new Date().toISOString(), ...(purged ? { purged } : {}) })
  // write the note once the app's own transaction has finished (it may not include our table)
  window.clearTimeout(flushTimer)
  flushTimer = window.setTimeout(() => void flushNotes(), 0)
}

/** changes noted so far go into the upload list now (also before Orbit reloads itself: a restored backup) */
export async function flushNotes() {
  if (!pendingNotes.size) return
  const notes = [...pendingNotes.entries()]
  const entries = notes.map(([k, v]) => ({ k, ...v, at: ++stamp }))
  try {
    // (each note stays until it's written: a download applied in between looked in neither place and put the old
    // version back over the change)
    await db.syncOutbox.bulkPut(entries)
    for (const [k, v] of notes) if (pendingNotes.get(k) === v) pendingNotes.delete(k)
  } catch (e) {
    // storage full / busy: the notes are kept (a change never written here would be overwritten by the next download)
    window.clearTimeout(flushTimer)
    flushTimer = window.setTimeout(() => void flushNotes(), 3000)
    console.warn('[orbit] sync: could not note a change', e)
    return
  }
  useSync.setState({ pending: await waitingCount() })
  // upload quickly so other devices see the writing almost live
  schedule(400)
}

let hooked = false
function installHooks() {
  if (hooked) return
  hooked = true
  for (const t of SYNCED_TABLES) {
    const table = db.table(t)
    const keyOf = (obj: Record<string, unknown>) => (t === 'dayPlans' ? obj.date : obj.id)
    table.hook('creating', function (pk, obj, tx) {
      note(tx, t, pk ?? keyOf(obj as Record<string, unknown>), 'put')
    })
    table.hook('updating', function (_mods, pk, _obj, tx) {
      note(tx, t, pk, 'put')
    })
    table.hook('deleting', function (pk, _obj, tx) {
      note(tx, t, pk, 'delete')
    })
  }
  // don't lose notes if the app is closed right after a change
  const flush = () => void flushNotes()
  window.addEventListener('pagehide', flush)
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible') return schedule(300)
    // leaving the app: save, then upload right away (the iPad app gets time from iPadOS to finish)
    void finishInBackground(async () => {
      await flushNotes()
      await syncNow()
    })
  })
  window.addEventListener('online', () => schedule(300))
}

/* ---------------------------------- running ---------------------------------- */

let backend: SyncBackend | null = null
let timer = 0
let interval = 0
let running: Promise<void> | null = null
let again = false

function schedule(ms: number) {
  if (!backend || !useSync.getState().user) return
  window.clearTimeout(timer)
  timer = window.setTimeout(() => void syncNow(), ms)
}

const meta = async <T,>(key: string, fallback: T) => ((await db.syncMeta.get(key))?.value as T | undefined) ?? fallback
const setMeta = (key: string, value: unknown) => db.syncMeta.put({ key, value })

/** after a backup was restored: what the account has and the backup doesn't comes back with the next download */
export const downloadAgain = () => setMeta('cursor', 0)

/** Start (or restart after sign-in/out). Safe to call repeatedly.
 *  `choice` answers the 'choose' state (another account's notebooks are on this device). */
export async function startSync(choice?: 'upload' | 'fresh') {
  installHooks()
  // the apps keep a full offline copy: ask the system never to clear Orbit's storage to free space
  if (isNativeApp) void navigator.storage?.persist?.().catch(() => {})
  backend = getBackend()
  if (!backend) return useSync.setState({ state: 'off', user: null, authChecked: true })
  window.clearTimeout(retryTimer)
  // Signed in on this device before: open Orbit straight away and check with the server in the
  // background — no internet must never lock you out of your own notebooks.
  const saved = lastSignedInUser()
  if (saved && !useSync.getState().authChecked) useSync.setState({ user: saved, access: 'approved', authChecked: true, state: navigator.onLine ? 'syncing' : 'offline' })
  let user: SyncUser | null
  try {
    user = await withTimeout(backend.user(), 8000)
  } catch (e) {
    if (!isOffline(e)) throw e
    // can't reach the sign-in server: keep using the account saved on this device
    useSync.setState(saved ? { user: saved, access: 'approved', authChecked: true, state: 'offline' } : { user: null, access: null, authChecked: true, state: 'offline' })
    retryTimer = window.setTimeout(() => void startSync(), 30_000)
    return
  }
  // invite-only: an account syncs and opens Orbit only after the admin approves it
  let access: AccessStatus | null = null
  if (user) {
    try {
      access = backend.access ? await withTimeout(backend.access(), 8000) : 'approved'
    } catch (e) {
      // can't reach the server (e.g. offline): trust the last approved sign-in on this device
      access = saved?.id === user.id ? 'approved' : 'pending'
      if (access !== 'approved') useSync.setState({ error: (e as Error).message })
    }
  }
  if (user && access !== 'approved') {
    window.clearInterval(interval)
    try {
      localStorage.removeItem(LAST_USER)
    } catch {
      /* ignore */
    }
    return void useSync.setState({ user, access, state: 'off', authChecked: true })
  }
  useSync.setState({ user, access, state: user ? 'idle' : 'off', pending: await waitingCount(), authChecked: true })
  // remembered so a signed-in person can still open Orbit offline (sign-in can't be refreshed then)
  try {
    if (user) localStorage.setItem(LAST_USER, JSON.stringify(user))
  } catch {
    /* ignore */
  }
  window.clearInterval(interval)
  if (!user) return
  // first sign-in on this device: upload everything already here.
  // A different account than before: ask first — never mix someone else's notebooks into it.
  const linked = await meta<string | null>('linkedUser', null)
  if (linked !== user.id) {
    // (another account: what was kept out of the last one's cloud says nothing about this one)
    if (linked) setNotebooksInCloud(true)
    if (linked && !choice && (await hasLocalData())) return void useSync.setState({ state: 'choose' })
    if (choice === 'fresh') await clearLocal()
    if ((await meta<string>('missingFor', linked ?? user.id)) !== user.id) await forgetMissing()
    await setMeta('missingFor', user.id)
    // download the account first (so a new device never overwrites it with its defaults),
    // then upload only what this device has that the account doesn't
    await setMeta('cursor', 0)
    try {
      useSync.setState({ state: 'syncing' })
      const seen = await pull(true)
      await enqueueAll(seen)
      await setMeta('linkedUser', user.id)
    } catch (e) {
      return void useSync.setState({ state: navigator.onLine ? 'error' : 'offline', error: (e as Error).message })
    }
  }
  // every 30 s while on screen; on Android also off screen when "Keep syncing in the background" is on
  interval = window.setInterval(() => (document.visibilityState === 'visible' || syncsInBackground()) && void syncNow(), 30_000)
  keepSyncingInBackground(backgroundSyncPreferred())
  // live: another device of this account uploaded something → fetch it right away
  unsubscribeLive?.()
  unsubscribeLive = backend.subscribe?.(() => schedule(120)) ?? null
  await syncNow()
}

/** Android with "Keep syncing in the background" on */
export const syncsInBackground = () => isAndroidApp && backgroundSyncPreferred()

/** everything this account has in Orbit's cloud, and the account, gone for good. This device keeps its notes. */
export async function deleteAccount() {
  if (!backend?.deleteAccount || !useSync.getState().user) throw new Error('Sign in first')
  if (!navigator.onLine) throw new Error('Connect to the internet first')
  window.clearInterval(interval)
  window.clearTimeout(timer)
  await running?.catch(() => {})
  const was = useSync.getState()
  // (nothing goes up meanwhile)
  useSync.setState({ access: null })
  try {
    await backend.deleteAccount()
  } catch (e) {
    useSync.setState({ access: was.access })
    void startSync()
    throw e
  }
  stopSync()
  await setMeta('linkedUser', null)
  await setMeta('cursor', 0)
}

export function stopSync() {
  lookFirst = true
  keepSyncingInBackground(false)
  unsubscribeLive?.()
  unsubscribeLive = null
  window.clearInterval(interval)
  window.clearTimeout(timer)
  spaceAt = 0
  noRoom.clear()
  useSync.setState({ state: 'off', user: null, access: null, space: null, noRoom: 0 })
  try {
    localStorage.removeItem(LAST_USER)
  } catch {
    /* ignore */
  }
}

let retryTimer = 0
let unsubscribeLive: (() => void) | null = null
/** a promise that gives up (as "offline") after ms — a Wi-Fi without internet can hang for a minute */
function withTimeout<T>(p: Promise<T>, ms: number): Promise<T> {
  return new Promise<T>((res, rej) => {
    const t = window.setTimeout(() => rej(new OfflineError('timed out')), ms)
    p.then(
      (v) => (window.clearTimeout(t), res(v)),
      (e) => (window.clearTimeout(t), rej(e)),
    )
  })
}

const LAST_USER = 'orbit-last-user'
/** the account last signed in on this device (for opening Orbit offline).
 *  Falls back to the sign-in Supabase keeps on the device, so older installs open offline too. */
export function lastSignedInUser(): SyncUser | null {
  try {
    const mine = JSON.parse(localStorage.getItem(LAST_USER) ?? 'null') as SyncUser | null
    if (mine) return mine
    for (const k of Object.keys(localStorage)) {
      if (!/^sb-.*-auth-token$/.test(k)) continue
      const v = JSON.parse(localStorage.getItem(k) ?? 'null') as { user?: { id?: string; email?: string } } | null
      if (v?.user?.id) return { id: v.user.id, email: v.user.email ?? null }
    }
    return null
  } catch {
    return null
  }
}

async function hasLocalData() {
  for (const t of ['documents', 'boards', 'tasks', 'notes'] as const) if ((await db.table(t).count()) > 0) return true
  return false
}

/** the device's library from before another account took it over: kept on the device (never uploaded) until the
 *  person adds it to the new account or removes it */
export const BEFORE_SWITCH_KEY = 'beforeSwitch'
export async function keptBeforeSwitch(): Promise<{ at: string; blob: Blob } | null> {
  return ((await db.syncMeta.get(BEFORE_SWITCH_KEY))?.value as { at: string; blob: Blob } | undefined) ?? null
}

/** wipe this device's copy (not the cloud) — used when another account takes over the device. A full copy is kept
 *  first (changes not yet uploaded to the other account would otherwise be gone for good); if it can't be kept,
 *  nothing is removed. */
async function clearLocal() {
  // (the sync folder holds the other account's notebooks: left on, it would bring them back into this one)
  await import('../features/sync/folderSync').then((m) => m.foldersOff()).catch(() => {})
  if (await hasLocalData()) {
    try {
      const { exportBackup } = await import('../lib/backup')
      await db.syncMeta.put({ key: BEFORE_SWITCH_KEY, value: { at: new Date().toISOString(), blob: await exportBackup() } })
    } catch (e) {
      throw new Error(`Samut couldn't keep a copy of this device's notebooks, so nothing was removed (${(e as Error).message}).`)
    }
    // the iPad: every notebook also as its Orbit file in the backup folders (Files › On My iPad › Orbit › Orbit Backups)
    try {
      const fb = await import('../features/backup/folderBackup')
      if (await fb.backupTargetsOn()) await fb.backupChanged(true)
    } catch {
      /* the copy above is kept either way */
    }
  }
  // (one still downloading must not arrive after this)
  await forgetMissing()
  await db.transaction('rw', [...SYNCED_TABLES.map(tableOf), db.syncOutbox, db.thumbs], async (tx) => {
    remoteTx.add(tx as unknown as Transaction)
    wipeTx.add(tx as unknown as Transaction)
    for (const t of SYNCED_TABLES) await tableOf(t).clear()
    await db.syncOutbox.clear()
    await db.thumbs.clear()
  })
}

async function enqueueAll(skip = new Set<string>()) {
  for (const t of SYNCED_TABLES) {
    const keys = ((await db.table(t).toCollection().primaryKeys()) as unknown[]).filter((key) => !skip.has(`${t}:${String(key)}`))
    await db.syncOutbox.bulkPut(keys.map((key) => ({ k: `${t}:${String(key)}`, table: t, key: String(key), op: 'put' as const, at: ++stamp })))
  }
}

export function syncNow(): Promise<void> {
  if (running) {
    again = true
    return running
  }
  running = (async () => {
    try {
      do {
        again = false
        await runOnce()
      } while (again)
    } finally {
      running = null
    }
  })()
  return running
}

/** What waits here may be old (signed in again, notebooks let back into this cloud, offline for long): the cloud is
 *  looked at first and the newer of the two counts. Sent straight away it would replace newer work from elsewhere */
let lookFirst = true
let looked = 0

async function runOnce() {
  if (!backend || !useSync.getState().user || useSync.getState().access !== 'approved') return
  if (!navigator.onLine) return void useSync.setState({ state: 'offline' })
  useSync.setState({ state: 'syncing', error: null })
  try {
    await flushNotes()
    if (lookFirst || Date.now() - looked > 10 * 60_000) {
      lookFirst = false
      try {
        await pull(true)
      } catch (e) {
        lookFirst = true
        throw e
      }
    }
    // (waiting for room: looked at again each time)
    await lookAtSpace(noRoom.size > 0)
    await push()
    await pull()
    looked = Date.now()
    await fetchMissingFiles()
    useSync.setState({ state: 'idle', lastSync: Date.now(), pending: await waitingCount(), notice: fileNotes() })
  } catch (e) {
    useSync.setState({ state: navigator.onLine ? 'error' : 'offline', error: (e as Error).message, pending: await waitingCount() })
  }
}

const tableOf = (t: string) => db.table(t)
/** changes on their way (not those kept in the person's own storage) */
const waitingCount = async () => {
  if (notebooksInCloud()) return db.syncOutbox.count()
  // (kept back, it can be a very long list: counted at most every few seconds)
  if (Date.now() - counted.at > 5000) counted = { at: Date.now(), n: await db.syncOutbox.filter((e) => !heldBack(e.table)).count() }
  return counted.n
}
let counted = { at: 0, n: 0 }
onHeldChange(() => {
  lookFirst = true
  schedule(300)
})
/** Supabase free plan: 50 MB per file */
export const MAX_FILE_BYTES = 50 * 1024 * 1024
const tooBig = new Set<string>()
/** files that couldn't be read here, or that the server refused: tried again later. One of them used to stop
 *  everything after it from syncing (outbox key → when to try again) */
const stuck = new Map<string, number>()
const STUCK_FOR = 10 * 60_000
/** of these, the ones the account's cloud has no room for: they wait here, and go once there is room */
const noRoom = new Set<string>()
let spaceAt = 0
/** how much room there is (asked at most every 10 minutes; at once with `now`) */
async function lookAtSpace(now = false) {
  if (!backend?.space || (!now && Date.now() - spaceAt < STUCK_FOR)) return
  const space = await backend.space().catch(() => undefined)
  if (space === undefined) return
  spaceAt = Date.now()
  if (space) setCloudRoom(space.cap)
  if (!space || space.used < space.cap) {
    for (const k of noRoom) stuck.delete(k)
    noRoom.clear()
  }
  useSync.setState({ space, noRoom: noRoom.size })
}
function waitForRoom(k: string) {
  noRoom.add(k)
  stuck.set(k, Date.now() + STUCK_FOR)
  useSync.setState({ noRoom: noRoom.size })
}
/** files whose bytes couldn't be downloaded yet (id → their record), kept on the device and
 * retried on every sync until each one is here — so every device ends up with an offline copy */
const missing = new Map<string, object>()
const MISSING_KEY = 'missingFiles'
let missingLoaded: Promise<void> | undefined
// (everyone waits for the list to be read, not only the first to ask)
function loadMissing() {
  return (missingLoaded ??= meta<Record<string, object>>(MISSING_KEY, {}).then((m) => {
    for (const [k, v] of Object.entries(m)) missing.set(k, v)
  }))
}
const saveMissing = () => setMeta(MISSING_KEY, Object.fromEntries(missing))
/** another account takes over: what was still coming was the last one's, and must not land in this one */
async function forgetMissing() {
  await loadMissing()
  missing.clear()
  await saveMissing()
}

/** one file from the cloud into this device (once, however many ask for it) */
const getting = new Map<string, Promise<boolean>>()
function getFile(key: string, data: object): Promise<boolean> {
  let p = getting.get(key)
  if (!p) {
    p = (async () => {
      if ((await db.files.get(key))?.blob) return true
      const blob = await backend!.downloadFile(key)
      // a newer local change to this file is waiting to upload, or it was deleted meanwhile: that counts
      if (missing.has(key) && !(await db.syncOutbox.get(`files:${key}`))) {
        await db.transaction('rw', db.files, async (tx) => {
          remoteTx.add(tx as unknown as Transaction)
          await db.files.put({ ...data, blob } as never)
        })
        fileCame(key)
      }
      return true
    })().finally(() => getting.delete(key))
    getting.set(key, p)
  }
  return p
}
// a notebook opened before its PDF is here: that one comes now, beside the others
bringFrom(async (key) => {
  if (!backend || !useSync.getState().user || !navigator.onLine) return false
  await loadMissing()
  const data = missing.get(key)
  // (its record may still be on its way)
  if (!data) return running || lookFirst ? null : false
  try {
    await getFile(key, data)
    missing.delete(key)
    await saveMissing()
    return true
  } catch {
    return null
  }
})

/** download the files that aren't here yet, one at a time: together they filled the iPad's memory, and Samut's pages
 *  started again in the middle of it. What you write meanwhile still goes up in between. */
async function fetchMissingFiles() {
  await loadMissing()
  if (!missing.size) return
  const account = useSync.getState().user?.id
  const start = Date.now()
  let since = 0
  for (const [key, data] of [...missing]) {
    // (signed out or another account meanwhile)
    if (useSync.getState().user?.id !== account) break
    // the one you're waiting for first. (Only while it is really downloading: waiting for one whose record hasn't
    // come yet held up this list, and with it the download of that record)
    while (getting.size) await Promise.allSettled([...getting.values()])
    if (!missing.has(key)) continue
    if (Date.now() - start > 20_000 && (await waitingCount())) {
      again = true
      break
    }
    try {
      await getFile(key, data)
      missing.delete(key)
    } catch {
      if (!navigator.onLine) break // try again when back online
      // to the back of the line: the ones that keep failing came first every time, and the rest never got a turn
      if (missing.delete(key)) missing.set(key, data)
    }
    if (Date.now() - since > 3000) {
      since = Date.now()
      await saveMissing()
      useSync.setState({ notice: fileNotes() })
    }
  }
  await saveMissing()
}
const fileNotes = () => {
  const out: string[] = []
  if (tooBig.size) out.push(`${tooBig.size} file${tooBig.size === 1 ? ' is' : 's are'} over 50 MB and stay${tooBig.size === 1 ? 's' : ''} on this device only`)
  const failed = [...stuck.keys()].filter((k) => !noRoom.has(k)).length
  if (noRoom.size) out.push(`Samut’s cloud is full: ${noRoom.size} file${noRoom.size === 1 ? '' : 's'} wait${noRoom.size === 1 ? 's' : ''} on this device`)
  if (failed) out.push(`${failed} file${failed === 1 ? '' : 's'} couldn’t be uploaded yet (tried again every 10 minutes)`)
  if (missing.size) out.push(`${missing.size} file${missing.size === 1 ? '' : 's'} still downloading for offline use`)
  return out.length ? out.join(' · ') : null
}

async function push() {
  let pushed = false
  try {
    await pushBatches(() => (pushed = true))
  } finally {
    // tell this account's other devices to fetch now (live notes)
    if (pushed) backend?.ping?.()
  }
}

async function pushBatches(markPushed: () => void) {
  for (;;) {
    // (notebooks let back into this cloud meanwhile: it is looked at before they go up)
    if (lookFirst) return void (again = true)
    const batch = await db.syncOutbox
      .orderBy('at')
      .filter((e) => !heldBack(e.table) && (stuck.get(e.k) ?? 0) < Date.now())
      .limit(200)
      .toArray()
    if (!batch.length) return
    const rows: RemoteRow[] = []
    for (const e of batch) {
      const later = (why: unknown) => {
        console.warn('[orbit] sync: a file waits', e.key, why)
        stuck.set(e.k, Date.now() + STUCK_FOR)
      }
      let rec: Record<string, unknown> | undefined
      try {
        rec = e.op === 'put' ? ((await tableOf(e.table).get(e.key)) as Record<string, unknown> | undefined) : undefined
      } catch (err) {
        if (e.table !== 'files') throw err
        later(err)
        continue
      }
      if (!rec) {
        rows.push({ tbl: e.table, key: e.key, data: e.purged ? { purged: true } : null, deleted: true })
        continue
      }
      if (e.table === 'files') {
        const { blob, ...metaOnly } = rec as { blob: Blob }
        if (blob && blob.size > MAX_FILE_BYTES) {
          // too big for cloud storage: stays on this device only, everything else keeps syncing
          tooBig.add(e.key)
          continue
        }
        if (blob) {
          const room = useSync.getState().space
          if (room && room.used + blob.size > room.cap) {
            waitForRoom(e.k)
            continue
          }
          try {
            await backend!.uploadFile(e.key, blob)
            if (room) useSync.setState({ space: { ...room, used: room.used + blob.size } })
          } catch (err) {
            // refused by the server: filled from another device meanwhile?
            if (/row-level security|unauthorized|403/i.test(String((err as Error)?.message))) {
              await lookAtSpace(true)
              const left = useSync.getState().space
              if (left && left.used >= left.cap) {
                waitForRoom(e.k)
                continue
              }
            }
            // the connection, not this file: the whole sync tries again
            if (!navigator.onLine || isOffline(err) || /failed to fetch|network|load failed|timed? ?out|connection/i.test(String((err as Error)?.message))) throw err
            later(err)
            continue
          }
          stuck.delete(e.k)
          noRoom.delete(e.k)
        }
        rows.push({ tbl: e.table, key: e.key, data: metaOnly, deleted: false })
      } else rows.push({ tbl: e.table, key: e.key, data: rec, deleted: false })
    }
    if (rows.length) {
      await backend!.push(rows)
      markPushed()
      // PDFs and pictures deleted for good leave the cloud too (if it can't be done now, nothing else waits for it)
      const gone = rows.filter((r) => r.tbl === 'files' && r.deleted).map((r) => r.key)
      if (gone.length) {
        await backend!.removeFiles?.(gone).catch((e) => console.warn('[orbit] sync: file not removed', e))
        await lookAtSpace(true)
      }
    }
    // clear what was sent — unless it changed again while uploading
    await db.transaction('rw', db.syncOutbox, async () => {
      for (const e of batch) {
        if (stuck.has(e.k)) continue // (still to be sent)
        const cur = await db.syncOutbox.get(e.k)
        if (cur && cur.at === e.at) await db.syncOutbox.delete(e.k)
      }
    })
    useSync.setState({ pending: await waitingCount() })
  }
}

export interface RemoteCanvas {
  changed: CanvasObject[]
  deleted: string[]
}
let remoteCanvas: RemoteCanvas = { changed: [], deleted: [] }

/** apply changes from other devices; returns the records the server sent */
async function pull(first = false): Promise<Set<string>> {
  const seen = new Set<string>()
  let cursor = await meta<number>('cursor', 0)
  for (;;) {
    const rows = await backend!.pull(cursor, 300)
    if (!rows.length) return seen
    rows.forEach((r) => seen.add(`${r.tbl}:${r.key}`))
    // the files themselves come afterwards, one at a time: every notebook is in the list at once, and what you open first comes first
    await loadMissing()
    for (const r of rows) {
      if (r.tbl !== 'files') continue
      if (r.deleted) missing.delete(r.key)
      else if (!(await db.files.get(r.key))) missing.set(r.key, r.data as object)
    }
    await saveMissing()
    // deleted for good elsewhere, but something here still uses it (a copy of the notebook): it stays, and goes back up
    const goneFiles = rows.filter((r) => r.tbl === 'files' && r.deleted).map((r) => r.key)
    const tables = [...new Set(rows.map((r) => r.tbl).filter((t) => (SYNCED_TABLES as readonly string[]).includes(t)))]
    const alive = new Set([...(await db.documents.toCollection().primaryKeys()), ...(await db.boards.toCollection().primaryKeys())] as string[])
    for (const r of rows) if (r.deleted && (r.tbl === 'documents' || r.tbl === 'boards') && !(await db.syncOutbox.get(`${r.tbl}:${r.key}`))) alive.delete(r.key)
    // (what goes away in this very step doesn't count: the bin item, or the picture on a page of its notebook)
    const leaving = new Set<string>()
    if (goneFiles.length)
      for (const r of rows) {
        if (!r.deleted || (await db.syncOutbox.get(`${r.tbl}:${r.key}`))) continue
        if (r.tbl === 'canvasObjects' && (r.data as { purged?: boolean } | null)?.purged) {
          const o = await db.canvasObjects.get(r.key)
          if (o && alive.has(o.ownerId.split(':')[0])) continue
        }
        leaving.add(`${r.tbl}:${r.key}`)
      }
    const stillUsed = await filesNeeded(goneFiles, leaving)
    await db.transaction('rw', [...tables.map(tableOf), db.syncOutbox], async (tx) => {
      remoteTx.add(tx as unknown as Transaction)
      for (const r of rows) {
        if (!tables.includes(r.tbl)) continue
        // a newer local change to this record is waiting to upload (or about to be noted): keep it
        const k = `${r.tbl}:${r.key}`
        if (pendingNotes.has(k)) continue
        const table = tableOf(r.tbl)
        const waiting = await db.syncOutbox.get(k)
        if (waiting) {
          // It may have waited for long (notebooks kept out of this cloud, or used without an account): then the
          // newer of the two counts, not simply the one here
          const old = first || heldBack(r.tbl) || waiting.when === undefined || Date.now() - Date.parse(waiting.when) > 10 * 60_000
          const theirs = r.deleted ? '' : String((r.data as { updatedAt?: string } | null)?.updatedAt ?? '')
          const mine = waiting.op === 'put' ? String(((await table.get(r.key)) as { updatedAt?: string } | undefined)?.updatedAt ?? '') : (waiting.when ?? '')
          if (!old || !theirs || theirs <= mine) continue
          await db.syncOutbox.delete(k)
        }
        if (r.deleted && r.tbl === 'files' && stillUsed.has(r.key)) {
          if (await table.get(r.key)) await db.syncOutbox.put({ k, table: r.tbl, key: r.key, op: 'put', at: ++stamp, when: new Date().toISOString() })
          continue
        }
        if (r.deleted && r.tbl === 'canvasObjects' && (r.data as { purged?: boolean } | null)?.purged) {
          // its notebook was removed from the bin over there; here it is still a notebook: the handwriting stays
          const mine = (await table.get(r.key)) as CanvasObject | undefined
          if (mine && alive.has(mine.ownerId.split(':')[0])) {
            await db.syncOutbox.put({ k, table: r.tbl, key: r.key, op: 'put', at: ++stamp, when: new Date().toISOString() })
            continue
          }
        }
        if (r.tbl === 'canvasObjects') {
          if (r.deleted) remoteCanvas.deleted.push(r.key)
          else remoteCanvas.changed.push(r.data as CanvasObject)
        }
        if (r.deleted) await table.delete(r.key)
        else if (r.tbl === 'files') {
          const cur = await table.get(r.key)
          if (cur) await table.put({ ...(r.data as object), blob: (cur as { blob: Blob }).blob })
        } else if (r.tbl === 'documents') {
          // pages added here that the other device didn't know about are kept, and it's told
          const doc = r.data as OrbitDocument
          const both = joinDocs(doc, (await table.get(r.key)) as OrbitDocument | undefined)
          await table.put(both)
          if (both !== doc) await db.syncOutbox.put({ k: `documents:${r.key}`, table: 'documents', key: r.key, op: 'put', at: ++stamp, when: new Date().toISOString() })
        } else await table.put(r.data)
      }
    })
    cursor = Math.max(cursor, ...rows.map((r) => r.rev ?? 0))
    await setMeta('cursor', cursor)
    // open notes show the other device's ink straight away
    if (remoteCanvas.changed.length || remoteCanvas.deleted.length) {
      window.dispatchEvent(new CustomEvent<RemoteCanvas>('orbit:remote-canvas', { detail: remoteCanvas }))
      remoteCanvas = { changed: [], deleted: [] }
    }
    if (rows.length < 300) return seen
  }
}
