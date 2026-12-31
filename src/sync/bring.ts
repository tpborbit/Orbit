/* A file that isn't on this device yet (a new iPad is still getting everything): the one you need now comes first,
 * from Samut's cloud or your own folder, while the others go on in the background one at a time. */
import { create } from 'zustand'
import { db } from '../db/db'

/** true: it's here now · false: not to be had from there · null: not known there yet (its list is still coming) */
type Way = (id: string) => Promise<boolean | null>
const ways = new Set<Way>()
export function bringFrom(way: Way) {
  ways.add(way)
  return () => void ways.delete(way)
}

/** the files someone is waiting for */
export const useBringing = create<{ waiting: number }>(() => ({ waiting: 0 }))

export const isHere = async (id: string) => !!(await db.files.get(id))?.blob

const going = new Map<string, Promise<boolean>>()
/** get this file now; false when it can't be had (offline, or after `most` ms) */
export function bringFile(id: string, most = 180_000, pause = 1500): Promise<boolean> {
  let p = going.get(id)
  if (!p) {
    p = (async () => {
      if (await isHere(id)) return true
      useBringing.setState((s) => ({ waiting: s.waiting + 1 }))
      try {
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
      } finally {
        useBringing.setState((s) => ({ waiting: Math.max(0, s.waiting - 1) }))
      }
    })()
    going.set(id, p)
    void p.finally(() => going.delete(id)).catch(() => {})
  }
  return p
}

/** a file has arrived: covers that waited for it are drawn */
export const fileCame = (id: string) => void (typeof window !== 'undefined' && window.dispatchEvent?.(new CustomEvent('orbit:file-here', { detail: id })))
