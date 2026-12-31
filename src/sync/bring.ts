/* A file that isn't on this device yet (a new iPad is still getting everything): the one you need now comes first,
 * from Samut's cloud or your own folder, while the others go on in the background one at a time. */
import { db } from '../db/db'

/** true: it's here now · false: not to be had from there · null: not known there yet (its list is still coming) */
type Way = (id: string) => Promise<boolean | null>
const ways = new Set<Way>()
export function bringFrom(way: Way) {
  ways.add(way)
  return () => void ways.delete(way)
}

export const isHere = async (id: string) => !!(await db.files.get(id))?.blob

const going = new Map<string, Promise<boolean>>()
/** get this file now; false when it can't be had (offline, or after `most` ms) */
export function bringFile(id: string, most = 180_000, pause = 1500): Promise<boolean> {
  let p = going.get(id)
  if (!p) {
    p = (async () => {
      if (await isHere(id)) return true
      const until = Date.now() + most
      for (;;) {
        let maybe = false
        for (const way of ways) {
          const r = await way(id).catch(() => null)
          if (r) return true
          if (r === null) maybe = true
        }
        if (await isHere(id)) return true
        if (!maybe || Date.now() > until) return false
        await new Promise((r) => setTimeout(r, pause))
      }
    })()
    going.set(id, p)
    void p.finally(() => going.delete(id)).catch(() => {})
  }
  return p
}

/** files of the account that are still on their way to this device (the cloud engine's list) */
export async function stillComing(): Promise<Set<string>> {
  const list = (await db.syncMeta.get('missingFiles'))?.value as Record<string, object> | undefined
  const out = new Set<string>()
  for (const id of Object.keys(list ?? {})) if (!(await isHere(id))) out.add(id)
  return out
}

/** a file has arrived: covers that waited for it are drawn */
export const fileCame = (id: string) => void (typeof window !== 'undefined' && window.dispatchEvent?.(new CustomEvent('orbit:file-here', { detail: id })))
