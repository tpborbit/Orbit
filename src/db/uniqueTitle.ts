import { isImporting } from '../features/nativeEditor/importState'
import { db } from './db'

/** A title not used by another notebook in the same folder: adding "Lecture" twice gives "Lecture" and
 * "Lecture (2)", so a same-name file comes in as its own copy instead of looking like the old one. */
export async function uniqueDocTitle(title: string, folderId?: string): Promise<string> {
  const base = title.trim() || 'Untitled'
  const taken = new Set<string>()
  await db.documents.each((d) => {
    // (the blank one waiting for this very file has its name already)
    if (!isImporting(d.id) && (d.folderId || undefined) === (folderId || undefined)) taken.add(d.title.trim().toLowerCase())
  })
  if (!taken.has(base.toLowerCase())) return base
  const stem = base.replace(/\s\((\d+)\)$/, '')
  for (let n = 2; ; n++) {
    const t = `${stem} (${n})`
    if (!taken.has(t.toLowerCase())) return t
  }
}
