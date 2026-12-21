/* The iPad's native editor keeps each save on disk until the web app has stored it (EditorJournal.swift). */
import { db } from '../../db/db'
import type { CanvasObject } from '../../db/types'
import { OrbitNative } from '../../native'

type Entry = { seq: number; at: number; save: { put: CanvasObject[]; del: string[] } }

/** what of a kept save still needs storing: never steps back (an item already newer here keeps its version; a
 *  deletion older than the item's last change is skipped) */
export async function stillNeeded(j: Entry): Promise<{ put: CanvasObject[]; del: string[] }> {
  const put: CanvasObject[] = []
  for (const o of j.save.put ?? []) {
    const cur = await db.canvasObjects.get(o.id)
    if (!cur || !cur.updatedAt || !o.updatedAt || o.updatedAt >= cur.updatedAt) put.push(o)
  }
  const del: string[] = []
  for (const id of j.save.del ?? []) {
    const cur = await db.canvasObjects.get(id)
    if (cur && !(cur.updatedAt && Date.parse(cur.updatedAt) > j.at)) del.push(id)
  }
  return { put, del }
}

/** At start (iPad): the native editor's saves the web app never stored (it was ended first) are stored now. */
export async function replayEditorJournal(): Promise<number> {
  const { json } = await OrbitNative.editorJournal()
  const list = JSON.parse(json || '[]') as Entry[]
  if (!list.length) return 0
  const { applyNativeSave } = await import('./nativeEditor')
  let n = 0
  for (const j of list) {
    const { put, del } = await stillNeeded(j)
    if (put.length || del.length) {
      await applyNativeSave(JSON.stringify({ put, del }))
      n += put.length + del.length
    }
    await OrbitNative.editorJournalAck({ seq: j.seq })
  }
  console.log(`[orbit] stored ${n} items of writing the editor had kept`)
  return n
}
