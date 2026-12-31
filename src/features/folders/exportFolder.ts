/* "Export all notebooks": a folder's notebooks (and its folders' notebooks) as Samut files, in one zip with the
 * folders inside (nativeShell.ts 'exportFolder', the same names). */
import { db } from '../../db/db'
import type { DocFolder } from '../../db/types'
import { toast } from '../../components/glass/toast'
import { downloadBlob } from '../../lib/util'

export async function exportFolder(root: DocFolder) {
  toast(`Getting “${root.name}” ready…`)
  try {
    const all = await db.folders.toArray()
    const safe = (x: string) => x.replace(/[\\/:*?"<>|]+/g, '-').trim() || 'Untitled'
    const { exportOrbitPdf } = await import('../../import/orbitFile')
    const { canvasData } = await import('../nativeEditor/snapshots')
    const { zipSync } = await import('fflate')
    const files: Record<string, Uint8Array> = {}
    const walk = async (id: string, path: string) => {
      for (const d of await db.documents.filter((d) => d.folderId === id).toArray()) {
        let name = `${path}${safe(d.title)}.orbit.pdf`
        for (let k = 2; files[name]; k++) name = `${path}${safe(d.title)} (${k}).orbit.pdf`
        const f = await exportOrbitPdf(d, await canvasData(d))
        files[name] = new Uint8Array(await f.arrayBuffer())
      }
      for (const sub of all.filter((f) => f.parentId === id)) await walk(sub.id, `${path}${safe(sub.name)}/`)
    }
    await walk(root.id, '')
    if (!Object.keys(files).length) return toast(`“${root.name}” has no notebooks to export`)
    downloadBlob(new Blob([zipSync(files, { level: 0 }) as BlobPart], { type: 'application/zip' }), `${safe(root.name)}.zip`)
  } catch (e) {
    toast(`The folder couldn’t be exported: ${e instanceof Error ? e.message : String(e)}`, 'error')
  }
}
