/* Automatic backups into folders picked in the iPad's Files app (iCloud Drive, Google Drive, OneDrive…).
 * Each notebook goes as its Orbit file: a PDF any app opens, with Orbit's editable data inside. The native side
 * keeps the last 10 copies in Versions/. Backed up when a notebook closes, and once a day for anything changed. */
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

const waiting = new Set<string>()
let idleTimer: ReturnType<typeof setTimeout> | undefined
/** a notebook was closed: back it up later, when nothing is being opened (building its file takes a moment,
 *  and doing it right away slowed down opening the next notebook) */
export function backupAfterClose(id: string) {
  waiting.add(id)
  clearTimeout(idleTimer)
  idleTimer = setTimeout(() => {
    const ids = [...waiting]
    waiting.clear()
    running = running.then(async () => {
      if (!(await backupTargetsOn())) return 0
      let n = 0
      for (const d of ids) n += Number(await backupOne(d, false).catch(() => false))
      return n
    })
  }, 90_000)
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

/** once a day (on opening the app): anything changed */
export function dailyBackup() {
  const last = Number(localStorage.getItem(DAY_KEY) || 0)
  if (Date.now() - last < 20 * 3600_000) return
  setTimeout(() => void backupChanged(false), 15_000)
}
