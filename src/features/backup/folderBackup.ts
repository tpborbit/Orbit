/* Automatic backups into folders picked in the iPad's Files app (iCloud Drive, Google Drive, OneDrive…).
 * Each notebook goes as its Orbit file: a PDF any app opens, with Orbit's editable data inside. The native side
 * keeps the last 10 copies in Versions/. Backed up only when a notebook closes, only if it changed, at most once
 * every 30 minutes per notebook, and never while a notebook is open (building the file is heavy). */
import { db } from '../../db/db'
import { OrbitNative, isNativeApp } from '../../native'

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

/** one notebook into the backup folders (skipped when nothing changed since the last time, unless `force`) */
async function backupOne(id: string, force: boolean): Promise<boolean> {
  const doc = await db.documents.get(id)
  if (!doc) return false
  const done = doneMap()
  if (!force && done[id] === doc.updatedAt) return false
  // very long notebooks are left to "Back up everything" (the whole file at once is too much memory)
  if (doc.pages.length > 400) return false
  const { exportOrbitPdf } = await import('../../import/orbitFile')
  const { canvasData } = await import('../nativeEditor/snapshots')
  const f = await exportOrbitPdf(doc, await canvasData(doc))
  const r = await OrbitNative.backupWrite({ name: doc.title || 'Untitled', data: b64(new Uint8Array(await f.arrayBuffer())) })
  if (r.written > 0) {
    const m = doneMap()
    m[id] = doc.updatedAt
    localStorage.setItem(DONE_KEY, JSON.stringify(m))
    return true
  }
  return false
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

const waiting = new Set<string>()
let idleTimer: ReturnType<typeof setTimeout> | undefined
/** a notebook was closed: back it up later, when nothing is being opened (building its file takes a moment,
 *  and doing it right away slowed down opening the next notebook) */
export function backupAfterClose(id: string) {
  // a version for Version history too (cheap: no file is built)
  void import('../versions/versions').then((m) => m.snapshotDoc(id)).catch(() => {})
  // backups once a day / week instead: they happen in dailyBackup
  if (backupPlan() !== 'close') return
  waiting.add(id)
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
      ids.forEach((d) => waiting.delete(d))
      if (waiting.size) setTimeout(() => backupAfterClose([...waiting][0]), EVERY)
      if (!ids.length) return
      running = running.then(async () => {
        if (!(await backupTargetsOn())) return 0
        let n = 0
        for (const d of ids) {
          if (await backupOne(d, false).catch(() => false)) {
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

/** every notebook changed since its last backup (`all`: every notebook); returns how many were written */
export function backupChanged(all = false, progress?: (done: number, total: number) => void): Promise<number> {
  running = running.then(async () => {
    if (!(await backupTargetsOn())) return 0
    const docs = await db.documents.toArray()
    const done = doneMap()
    const todo = all ? docs : docs.filter((d) => done[d.id] !== d.updatedAt)
    let n = 0
    for (let i = 0; i < todo.length; i++) {
      progress?.(i, todo.length)
      if (await backupOne(todo[i].id, all).catch(() => false)) n++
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
