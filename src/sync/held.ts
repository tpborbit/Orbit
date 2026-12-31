/**
 * Notebooks kept in the person's own iCloud, Google Drive or OneDrive (features/sync/folderSync.ts) don't go to
 * Orbit's cloud as well: the account then carries the small things only (tasks, planner, cards, focus history).
 *
 * Nothing is lost by it: what isn't sent stays noted in the outbox, and goes as soon as this is switched back.
 * Nothing already in the cloud is taken away.
 */
const KEY = 'orbit-notebooks-own-storage'
const NOTEBOOKS = new Set(['documents', 'canvasObjects', 'files', 'boards', 'folders', 'recordings', 'stickers', 'handwritings', 'trash'])

/** the account has no room in Samut's cloud (Free): its notebooks stay on the device, or in the person's own iCloud */
const NO_ROOM = 'samut-cloud-none'

export function notebooksInCloud(): boolean {
  try {
    return localStorage.getItem(KEY) !== '1' && localStorage.getItem(NO_ROOM) !== '1'
  } catch {
    return true
  }
}

const localStorageGet = (k: string) => {
  try {
    return localStorage.getItem(k)
  } catch {
    return null
  }
}

const told = new Set<() => void>()
export const onHeldChange = (f: () => void) => {
  told.add(f)
  return () => void told.delete(f)
}

export function setNotebooksInCloud(on: boolean) {
  if (on === (localStorageGet(KEY) !== '1')) return
  try {
    if (on) localStorage.removeItem(KEY)
    else localStorage.setItem(KEY, '1')
  } catch {
    return
  }
  for (const f of told) f()
}

/** what the server says about this account's room (a plan bought or ended). No answer changes nothing */
export function setCloudRoom(cap: number) {
  const before = notebooksInCloud()
  try {
    if (cap > 0) localStorage.removeItem(NO_ROOM)
    else localStorage.setItem(NO_ROOM, '1')
  } catch {
    return
  }
  if (before !== notebooksInCloud()) for (const f of told) f()
}

/** is this table's change kept back? */
export const heldBack = (table: string) => NOTEBOOKS.has(table) && !notebooksInCloud()
