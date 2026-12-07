import Dexie, { RangeSet } from 'dexie'
import { db } from '../../db/db'
import { OrbitNative, isIosApp } from '../../native'

/**
 * iPad: several Orbit windows side by side are each a whole Orbit, and stay in step: whatever one window
 * stores (a task, a notebook, a setting…) the others show at once. Each window tells the others through the
 * app (native) which tables changed; they re-read those (every live list re-runs).
 */
let relaying = false
/** tables the other windows don't need to hear about at once */
const QUIET = new Set(['canvasObjects', 'files', 'thumbs', 'syncOutbox', 'syncMeta'])
let pending = new Set<string>()
let timer: ReturnType<typeof setTimeout> | undefined

function tableOf(key: string): string | null {
  const m = /^idb:\/\/[^/]+\/([^/]+)\//.exec(key)
  return m ? m[1] : null
}

/** everything in these tables changed (as Dexie says it for a database that was just made) */
function everything(tables: string[]) {
  const parts: Record<string, RangeSet> = {}
  for (const t of db.tables) {
    if (!tables.includes(t.name)) continue
    for (const idx of t.schema.indexes) if (idx.name) parts[`idb://${db.name}/${t.name}/${idx.name}`] = new RangeSet(-Infinity, [[[]]])
    parts[`idb://${db.name}/${t.name}/`] = parts[`idb://${db.name}/${t.name}/:dels`] = new RangeSet(-Infinity, [[[]]])
  }
  return parts
}

export function startWindowSync() {
  if (!isIosApp) return
  // this window changed something: the other windows hear of it (a moment later, all at once)
  Dexie.on('storagemutated', (parts: Record<string, unknown>) => {
    if (relaying) return
    for (const k of Object.keys(parts)) {
      const t = tableOf(k)
      // notebook ink: the open notebooks already share it natively (re-reading every item of the other window's
      // notebook on each stroke made writing in Split View crash)
      if (t && !QUIET.has(t)) pending.add(t)
    }
    if (!pending.size || timer) return
    timer = setTimeout(() => {
      timer = undefined
      const tables = [...pending]
      pending = new Set()
      void OrbitNative.windowsBroadcast({ json: JSON.stringify({ tables }) }).catch(() => {})
    }, 3000)
  })
  // another window changed something: every live list here reads it again
  void OrbitNative.addListener('windowsMessage', (d) => {
    try {
      const { tables } = JSON.parse(d.json) as { tables: string[] }
      if (!tables?.length) return
      relaying = true
      try {
        dispatchEvent(new CustomEvent('x-storagemutated-1', { detail: everything(tables) }))
      } finally {
        relaying = false
      }
    } catch {
      /* ignore */
    }
  })
}
