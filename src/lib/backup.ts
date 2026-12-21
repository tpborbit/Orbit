import { strToU8, strFromU8, unzip, zip } from 'fflate'
import { db } from '../db/db'
import { SCHEMA_VERSION, type DocVersion } from '../db/types'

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

/** Replace all local data with a backup. */
export async function importBackup(file: File) {
  const buf = new Uint8Array(await file.arrayBuffer())
  const entries = await new Promise<Record<string, Uint8Array>>((res, rej) => unzip(buf, (err, d) => (err ? rej(err) : res(d))))
  const manifestRaw = entries['orbit.json']
  if (!manifestRaw) throw new Error('This is not an Orbit backup file.')
  const manifest = JSON.parse(strFromU8(manifestRaw)) as {
    app: string
    schemaVersion: number
    data: Record<string, unknown[]>
    files: Array<{ id: string; name: string; type: string; size: number; createdAt: string }>
    versions?: Array<Omit<DocVersion, 'blob'>>
  }
  if (manifest.app !== 'orbit') throw new Error('This is not an Orbit backup file.')
  if (manifest.schemaVersion > SCHEMA_VERSION) throw new Error('This backup was made by a newer version of Orbit.')
  await db.transaction('rw', [...TABLES.map((t) => db.table(t)), db.files, db.thumbs, db.versions], async () => {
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

export async function deleteAllData() {
  await db.delete()
  localStorage.removeItem('orbit-focus')
  localStorage.removeItem('orbit-tool-options')
}
