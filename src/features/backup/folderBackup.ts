/* Automatic backups into folders picked in the iPad's Files app (iCloud Drive, Google Drive, OneDrive…).
 * Each notebook goes as its Orbit file: a PDF any app opens, with Orbit's editable data inside. The native side
 * keeps the last 10 copies in Versions/. Backed up only when a notebook closes, only if it changed, at most once
 * every 30 minutes per notebook, and never while a notebook is open (building the file is heavy). */
import { boardAsNotebook } from '../../db/boardDoc'
import { db } from '../../db/db'
import { OrbitNative, isNativeApp } from '../../native'
import type { OrbitDocument } from '../../db/types'

const DONE_KEY = 'orbit-folder-backup-done' // docId → updatedAt last backed up
const DAY_KEY = 'orbit-folder-backup-day'
let running: Promise<number> = Promise.resolve(0)

const doneMap = (): Record<string, string> => {
  try {
    return JSON.parse(localStorage.getItem(DONE_KEY) || '{}') as Record<string, string>
  } catch {
    return {}
  }
}

function b64(b: Uint8Array): string {
  let s = ''
  for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode(...b.subarray(i, i + 0x8000))
  return btoa(s)
}

export async function backupTargetsOn(): Promise<boolean> {
  if (!isNativeApp) return false
  return (await OrbitNative.backupTargets().catch(() => ({ on: false }))).on
}

const NAME_KEY = 'orbit-folder-backup-name' // docId → the file name its copy has
const names = (): Record<string, string> => {
  try {
    return JSON.parse(localStorage.getItem(NAME_KEY) || '{}') as Record<string, string>
  } catch {
    return {}
  }
}
const plainName = (s: string) => (s || 'Untitled').replace(/[\\/:*?"<>|]+/g, '-').trim().slice(0, 120).toLowerCase()

/** the copy's file name: the notebook's title, and for a second notebook with the same title (in another folder) a few
 *  letters of its own, so the two never take each other's place in the backup folder. It keeps that name as long as its
 *  title stays: when the first one was deleted, the second took over its file, and the first one's copy was gone */
export async function backupName(doc: OrbitDocument): Promise<string> {
  const name = doc.title || 'Untitled'
  const own = `${name.slice(0, 100)} (${doc.id.slice(0, 6)})`
  const kept = names()
  if (kept[doc.id] === name || kept[doc.id] === own) return kept[doc.id]
  const taken = Object.entries(kept).some(([id, n]) => id !== doc.id && plainName(n) === plainName(name))
  const same = taken ? [] : await db.documents.filter((d) => d.id !== doc.id && plainName(d.title) === plainName(name)).toArray()
  const first = !taken && same.every((d) => doc.createdAt < d.createdAt || (doc.createdAt === d.createdAt && doc.id < d.id))
  kept[doc.id] = first ? name : own
  localStorage.setItem(NAME_KEY, JSON.stringify(kept))
  return kept[doc.id]
}

const NOT_WRITTEN = 'not written'
const MISSED_KEY = 'orbit-folder-backup-missed' // docId → the folders its last copy didn't reach
const missedMap = (): Record<string, string[]> => {
  try {
    return JSON.parse(localStorage.getItem(MISSED_KEY) || '{}') as Record<string, string[]>
  } catch {
    return {}
  }
}
const setMissed = (id: string, slots: string[]) => {
  const m = missedMap()
  if (slots.length) m[id] = slots
  else delete m[id]
  localStorage.setItem(MISSED_KEY, JSON.stringify(m))
}
/** one notebook into the backup folders (skipped when nothing changed since the last time, unless `force`) */
async function backupOne(id: string, force: boolean): Promise<boolean> {
  // (a whiteboard goes as a notebook with one big page)
  const doc = (await db.documents.get(id)) ?? (await boardAsNotebook(id))
  if (!doc) return false
  const done = doneMap()
  // unchanged, but a folder didn't take the last copy (iCloud out of reach while "On this iPad" was fine): only that one
  const only = !force && done[id] === doc.updatedAt ? (missedMap()[id] ?? []) : []
  if (!force && done[id] === doc.updatedAt && !only.length) return false
  // very long notebooks are left to "Back up everything" (the whole file at once is too much memory)
  if (doc.pages.length > 400) {
    if (!long.includes(doc.title)) long.push(doc.title)
    return false
  }
  const { exportOrbitPdf } = await import('../../import/orbitFile')
  const { canvasData } = await import('../nativeEditor/snapshots')
  const f = await exportOrbitPdf(doc, await canvasData(doc))
  const r = await OrbitNative.backupWrite({ name: await backupName(doc), data: b64(new Uint8Array(await f.arrayBuffer())), ...(only.length ? { only } : {}) })
  if (r.written > 0) {
    setMissed(id, r.missed ?? [])
    const m = doneMap()
    m[id] = doc.updatedAt
    localStorage.setItem(DONE_KEY, JSON.stringify(m))
    return true
  }
  if (only.length && !r.missed?.length) {
    // that folder is off by now: nothing left to make up for
    setMissed(id, [])
    return false
  }
  // no folder took it (iCloud not reachable, no space): not backed up yet
  throw new Error(NOT_WRITTEN)
}

const TIME_KEY = 'orbit-folder-backup-at' // docId → when it was last backed up
const EVERY = 30 * 60_000
const lastAt = (): Record<string, number> => {
  try {
    return JSON.parse(localStorage.getItem(TIME_KEY) || '{}') as Record<string, number>
  } catch {
    return {}
  }
}
/** a notebook is open in this window (set by the native editor bridge): backups wait */
let editorOpen = () => false
export function setEditorOpenCheck(fn: () => boolean) {
  editorOpen = fn
}

/** closed notebooks still to back up: kept on the iPad, so closing Orbit before their turn doesn't skip them */
const WAIT_KEY = 'orbit-folder-backup-waiting'
const waiting = new Set<string>()
/** being backed up right now (kept on the list until written) */
const busy = new Set<string>()
const keepWaiting = () => {
  try {
    localStorage.setItem(WAIT_KEY, JSON.stringify([...new Set([...waiting, ...busy])]))
  } catch {
    /* only in memory then */
  }
}
/** at start: the notebooks whose backup Orbit didn't get to last time */
export function resumeBackups() {
  try {
    for (const id of JSON.parse(localStorage.getItem(WAIT_KEY) || '[]') as string[]) backupAfterClose(id)
  } catch {
    /* nothing kept */
  }
}
let idleTimer: ReturnType<typeof setTimeout> | undefined
let againTimer: ReturnType<typeof setTimeout> | undefined
/** a notebook was closed: back it up later, when nothing is being opened (building its file takes a moment,
 *  and doing it right away slowed down opening the next notebook) */
export function backupAfterClose(id: string) {
  // backups once a day / week instead: they happen in dailyBackup
  if (backupPlan() !== 'close') return
  waiting.add(id)
  keepWaiting()
  const again = () => {
    clearTimeout(againTimer)
    againTimer = setTimeout(() => waiting.size && backupAfterClose([...waiting][0]), EVERY)
  }
  clearTimeout(idleTimer)
  const later = () => {
    clearTimeout(idleTimer)
    idleTimer = setTimeout(() => {
      // writing in a notebook: not now
      if (editorOpen()) return later()
      const at = lastAt()
      const now = Date.now()
      // backed up less than 30 minutes ago: that one waits its turn
      const ids = [...waiting].filter((d) => now - (at[d] ?? 0) >= EVERY)
      for (const d of ids) (waiting.delete(d), busy.add(d))
      if (waiting.size) again()
      if (!ids.length) return
      running = running.catch(() => 0).then(async () => {
        if (!(await backupTargetsOn())) {
          ids.forEach((d) => busy.delete(d))
          keepWaiting()
          return 0
        }
        let n = 0
        for (const d of ids) {
          let missed = false
          const wrote = await backupOne(d, false).catch((e) => {
            missed = (e as Error)?.message === NOT_WRITTEN
            return false
          })
          // no folder took it: it keeps its place and is tried again later
          busy.delete(d)
          if (missed) (waiting.add(d), again())
          keepWaiting()
          if (wrote) {
            n++
            const m = lastAt()
            m[d] = Date.now()
            localStorage.setItem(TIME_KEY, JSON.stringify(m))
          }
        }
        return n
      })
    }, 90_000)
  }
  later()
}

/** how many notebooks the last "Back up now" couldn't write */
let missedLast = 0
export const backupMissed = () => missedLast
/** the notebooks it left out because they're too long */
const long: string[] = []
export const backupLong = () => [...long]

/** every notebook changed since its last backup (`all`: every notebook); returns how many were written */
export function backupChanged(all = false, progress?: (done: number, total: number) => void): Promise<number> {
  running = running.catch(() => 0).then(async () => {
    if (!(await backupTargetsOn())) return 0
    const docs: Array<{ id: string; updatedAt: string }> = [...(await db.documents.toArray()), ...(await db.boards.toArray())]
    const done = doneMap()
    const todo = all ? docs : docs.filter((d) => done[d.id] !== d.updatedAt || missedMap()[d.id])
    let n = 0
    missedLast = 0
    long.length = 0
    for (let i = 0; i < todo.length; i++) {
      progress?.(i, todo.length)
      if (await backupOne(todo[i].id, all).catch(() => (missedLast++, false))) {
        n++
        if (missedMap()[todo[i].id]) missedLast++
      }
      await new Promise((r) => setTimeout(r, 50))
    }
    localStorage.setItem(DAY_KEY, String(Date.now()))
    return n
  })
  return running
}

const PLAN_KEY = 'orbit-backup-every'
export type BackupPlan = 'close' | 'day' | 'week'
/** how often backups happen: when a notebook closes (default), once a day or once a week */
export function backupPlan(): BackupPlan {
  const v = localStorage.getItem(PLAN_KEY)
  return v === 'day' || v === 'week' ? v : 'close'
}
export function setBackupPlan(v: string) {
  localStorage.setItem(PLAN_KEY, v === 'day' || v === 'week' ? v : 'close')
  dailyBackup()
}

let planTimer: ReturnType<typeof setTimeout> | undefined
/** daily / weekly plans: when Orbit is open and the time has come (and no notebook is being written in),
 *  every notebook changed since its last backup is backed up */
export function dailyBackup() {
  clearTimeout(planTimer)
  const plan = backupPlan()
  if (plan === 'close') return
  const every = plan === 'day' ? 86_400_000 : 7 * 86_400_000
  const last = Number(localStorage.getItem(DAY_KEY) || 0)
  const wait = Math.max(60_000, last + every - Date.now())
  planTimer = setTimeout(() => {
    if (editorOpen()) return dailyBackup()
    void backupChanged().finally(() => dailyBackup())
  }, Math.min(wait, 2 ** 31 - 1))
}
