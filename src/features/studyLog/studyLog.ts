/* Study log (Today): "What did you learn today?" — a line or two each evening, kept on the day (dayPlans.learned).
 * Yesterday's lines come back the next day as a quick check that they stuck. */
import { db } from '../../db/db'
import { nowIso, toDateKey } from '../../lib/util'

export async function addLearned(text: string, date = toDateKey()) {
  const line = text.replace(/\s+/g, ' ').trim().slice(0, 300)
  if (!line) return
  // read and written as one step: two lines added quickly are both kept
  await db.transaction('rw', db.dayPlans, async () => {
    const plan = await db.dayPlans.get(date)
    await db.dayPlans.put({ priorityTaskIds: [], notes: '', ...plan, date, learned: [...(plan?.learned ?? []), line], updatedAt: nowIso() })
  })
}

export async function removeLearned(date: string, index: number) {
  const plan = await db.dayPlans.get(date)
  if (!plan?.learned || index < 0 || index >= plan.learned.length) return
  await db.dayPlans.update(date, { learned: plan.learned.filter((_, i) => i !== index), updatedAt: nowIso() })
}

/** the days with something learned, newest first (the last `days` days) */
export async function recentLearned(days = 14): Promise<{ date: string; items: string[] }[]> {
  const from = toDateKey(new Date(Date.now() - days * 86_400_000))
  const plans = await db.dayPlans.where('date').aboveOrEqual(from).toArray()
  return plans.filter((p) => p.learned?.length).map((p) => ({ date: p.date, items: p.learned! })).sort((a, b) => (a.date < b.date ? 1 : -1))
}
