import { wipeTx } from '../db/wipe'
import { strToU8, strFromU8, unzip, zip } from 'fflate'
import { db } from '../db/db'
import { SCHEMA_VERSION, type DocVersion } from '../db/types'
import { toDateKey } from './util'

const TABLES = [
  'workspaces',
  'boards',
  'canvasObjects',
  'documents',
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
  'trash',
  'cards',
  'handwritings',
] as const

/** Full backup: records as JSON + original files (PDFs, images) as raw bytes, in one .zip. */
export async function exportBackup(onProgress?: (msg: string) => void): Promise<Blob> {
  const data: Record<string, unknown[]> = {}
  for (const t of TABLES) data[t] = await db.table(t).toArray()
  const files = await db.files.toArray()
  // notebook versions (history): their saved copy is a file of its own, like the PDFs
  const versions = await db.versions.toArray()
  const entries: Record<string, Uint8Array> = {
    'orbit.json': strToU8(
      JSON.stringify({ app: 'orbit', schemaVersion: SCHEMA_VERSION, exportedAt: new Date().toISOString(), data, files: files.map(({ blob: _b, ...meta }) => meta), versions: versions.map(({ blob: _b, ...meta }) => meta) }),
    ),
  }
  for (const v of versions) entries[`versions/${v.id}`] = new Uint8Array(await v.blob.arrayBuffer())
  for (let i = 0; i < files.length; i++) {
    onProgress?.(`Packing file ${i + 1} of ${files.length}`)
    entries[`files/${files[i].id}`] = new Uint8Array(await files[i].blob.arrayBuffer())
  }
  const out = await new Promise<Uint8Array>((res, rej) => zip(entries, { level: 0 }, (err, d) => (err ? rej(err) : res(d))))
  return new Blob([out as BlobPart], { type: 'application/zip' })
}

/** a backup made while files are still downloading says so in its name: it is found again long after any message */
export const backupFileName = (without: number) => `orbit-backup-${toDateKey()}${without ? `-without-${without}-file${without === 1 ? '' : 's'}` : ''}.zip`

/** Replace all local data with a backup. */
export async function importBackup(file: File) {
  const buf = new Uint8Array(await file.arrayBuffer())
  const entries = await new Promise<Record<string, Uint8Array>>((res, rej) => unzip(buf, (err, d) => (err ? rej(err) : res(d))))
  const manifestRaw = entries['orbit.json']
  if (!manifestRaw) throw new Error('This is not a Samut backup file.')
  const manifest = JSON.parse(strFromU8(manifestRaw)) as {
    app: string
    schemaVersion: number
    data: Record<string, unknown[]>
    files: Array<{ id: string; name: string; type: string; size: number; createdAt: string }>
    versions?: Array<Omit<DocVersion, 'blob'>>
  }
  if (manifest.app !== 'orbit') throw new Error('This is not a Samut backup file.')
  if (manifest.schemaVersion > SCHEMA_VERSION) throw new Error('This backup was made by a newer version of Samut.')
  await db.transaction('rw', [...TABLES.map((t) => db.table(t)), db.files, db.thumbs, db.versions], async (tx) => {
    // (a sync folder must not take this for the person deleting everything)
    wipeTx.add(tx)
    for (const t of TABLES) {
      await db.table(t).clear()
      const rows = manifest.data[t] ?? []
      if (rows.length) await db.table(t).bulkAdd(rows)
    }
    await db.files.clear()
    await db.thumbs.clear()
    for (const f of manifest.files) {
      const bytes = entries[`files/${f.id}`]
      if (bytes) await db.files.add({ ...f, blob: new Blob([bytes as BlobPart], { type: f.type }) })
    }
    // older backups have no versions: the ones here are kept
    if (manifest.versions) {
      await db.versions.clear()
      for (const v of manifest.versions) {
        const bytes = entries[`versions/${v.id}`]
        if (bytes) await db.versions.add({ ...v, blob: new Blob([bytes as BlobPart], { type: v.gz ? 'application/gzip' : 'application/json' }) })
      }
    }
  })
}

/** Add a backup's records that aren't on this device (nothing here is replaced or removed). Returns how many were added.
 *  Used to bring back what was on the device before another account took it over. */
export async function addFromBackup(file: Blob): Promise<number> {
  const buf = new Uint8Array(await file.arrayBuffer())
  const entries = await new Promise<Record<string, Uint8Array>>((res, rej) => unzip(buf, (err, d) => (err ? rej(err) : res(d))))
  const raw = entries['orbit.json']
  if (!raw) throw new Error('This is not a Samut backup file.')
  const manifest = JSON.parse(strFromU8(raw)) as { app: string; data: Record<string, Array<Record<string, unknown>>>; files: Array<{ id: string; name: string; type: string; size: number; createdAt: string }> }
  if (manifest.app !== 'orbit') throw new Error('This is not a Samut backup file.')
  let added = 0
  await db.transaction('rw', [...TABLES.map((t) => db.table(t)), db.files], async () => {
    for (const t of TABLES) {
      const table = db.table(t)
      const key = table.schema.primKey.keyPath as string
      const rows = manifest.data[t] ?? []
      if (!rows.length) continue
      const have = new Set(((await table.toCollection().primaryKeys()) as unknown[]).map(String))
      const missing = rows.filter((r) => !have.has(String(r[key])))
      if (missing.length) await table.bulkAdd(missing)
      added += missing.length
    }
    for (const f of manifest.files) {
      if (await db.files.get(f.id)) continue
      const bytes = entries[`files/${f.id}`]
      if (bytes) await db.files.add({ ...f, blob: new Blob([bytes as BlobPart], { type: f.type }) })
    }
  })
  return added
}

export async function deleteAllData() {
  // (the person's own cloud folder off first: it put everything back at the next start)
  await import('../features/sync/folderSync').then((m) => m.foldersOff()).catch(() => {})
  await db.delete()
  localStorage.removeItem('orbit-focus')
  localStorage.removeItem('orbit-tool-options')
}
