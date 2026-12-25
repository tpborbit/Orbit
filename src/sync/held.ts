/**
 * Notebooks kept in the person's own iCloud, Google Drive or OneDrive (features/sync/folderSync.ts) don't go to
 * Orbit's cloud as well: the account then carries the small things only (tasks, planner, cards, focus history).
 *
 * Nothing is lost by it: what isn't sent stays noted in the outbox, and goes as soon as this is switched back.
 * Nothing already in the cloud is taken away.
 */
const KEY = 'orbit-notebooks-own-storage'
const NOTEBOOKS = new Set(['documents', 'canvasObjects', 'files', 'boards', 'folders', 'recordings', 'stickers', 'handwritings', 'trash'])

export function notebooksInCloud(): boolean {
  try {
    return localStorage.getItem(KEY) !== '1'
  } catch {
    return true
  }
}

const told = new Set<() => void>()
export const onHeldChange = (f: () => void) => {
  told.add(f)
  return () => void told.delete(f)
}

export function setNotebooksInCloud(on: boolean) {
  if (on === notebooksInCloud()) return
  try {
    if (on) localStorage.removeItem(KEY)
    else localStorage.setItem(KEY, '1')
  } catch {
    return
  }
  for (const f of told) f()
}

/** is this table's change kept back? */
export const heldBack = (table: string) => NOTEBOOKS.has(table) && !notebooksInCloud()
