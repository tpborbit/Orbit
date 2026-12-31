/* The plans live in the app (Shell/SamutPlan.swift). Here: who has Lifetime as a gift, and a Free import's length. */
import { db } from '../../db/db'
import type { OrbitDocument } from '../../db/types'
import { nowIso } from '../../lib/util'
import { OrbitNative, isIosApp } from '../../native'

/** accounts made by 26 December 2026 (Bangkok) are the testers' */
const TESTERS_UNTIL = Date.parse('2026-12-27T00:00:00+07:00')
export function isTester(u: { since?: string } | null | undefined): boolean {
  const at = u?.since ? Date.parse(u.since) : NaN
  return at < TESTERS_UNTIL
}

/** the first `most` pages of what was imported stay (0: all). The file itself is kept whole, so nothing is lost to a plan later */
export async function keepPages(d: OrbitDocument, most: number): Promise<void> {
  if (!most || d.pages.length <= most) return
  const all = d.pages.length
  d.pages = d.pages.slice(0, most)
  await db.documents.update(d.id, { pages: d.pages, updatedAt: nowIso() })
  if (isIosApp) void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: `The first ${most} of ${all} pages are in. A plan brings in all of them.` }) })
}
