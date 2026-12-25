/**
 * What was pressed on the iPad's Home Screen widgets while Orbit wasn't looking (Widgets/WidgetStore.swift OWAct):
 * ticks and the focus timer's buttons, each with the moment it was pressed, carried out in that order.
 */
import { db } from '../../db/db'
import { setTaskDone } from '../../db/repo'
import { useFocus } from '../../stores/focus'
import { nowIso } from '../../lib/util'

export interface WidgetAction {
  id: string
  at: number
  kind: string
  task?: string
  done?: boolean
  what?: string
  minutes?: number
}

/** carried out in this run (the iPad may hand one over twice) */
const seen = new Set<string>()
/** tasks a widget changed, and when that was stored: a second press on one isn't taken for a change made elsewhere */
const mine = new Map<string, string>()

async function tick(a: WidgetAction) {
  const t = await db.tasks.get(a.task ?? '')
  if (!t || (t.status === 'done') === !!a.done) return
  // changed in Orbit (or on another device) after the press: that stays
  if (Date.parse(t.updatedAt) > a.at && mine.get(t.id) !== t.updatedAt) return
  await setTaskDone(t.id, !!a.done)
  // ticked off when it was pressed, maybe yesterday
  const updatedAt = nowIso()
  await db.tasks.update(t.id, { updatedAt, ...(a.done ? { completedAt: new Date(a.at).toISOString() } : {}) })
  mine.set(t.id, updatedAt)
}

/** the ids that are done with, also those that no longer meant anything */
export async function runWidgetActions(list: WidgetAction[]): Promise<string[]> {
  const ids: string[] = []
  const sorted = [...list].sort((x, y) => x.at - y.at)
  const carryOut = async (some: WidgetAction[], work: (fresh: WidgetAction[]) => Promise<void>) => {
    const fresh = some.filter((a) => !seen.has(a.id))
    for (const a of fresh) seen.add(a.id)
    try {
      if (fresh.length) await work(fresh)
      ids.push(...some.map((a) => a.id))
    } catch (e) {
      // they stay on the iPad and come again the next time Orbit starts
      for (const a of fresh) seen.delete(a.id)
      console.warn('[orbit] widget', e)
    }
  }
  for (const a of sorted.filter((x) => x.kind !== 'focus')) await carryOut([a], () => tick(a))
  await carryOut(
    sorted.filter((x) => x.kind === 'focus'),
    (l) => useFocus.getState().pressed(l.map((a) => ({ what: a.what ?? '', at: a.at, minutes: a.minutes ?? 0 }))),
  )
  return ids
}
