/* A missed study day sorts itself out: once a day, the exam study tasks left behind go to the days left
 * (studyPlan.ts catchUp), with an Undo. Signed in, it waits until today's sync has finished: a task ticked off on
 * another device must arrive first, or moving the old copy here would bring it back as not done. */
import { toast } from '../../components/glass/toast'
import { toDateKey } from '../../lib/util'
import { useSync } from '../../sync/engine'
import { onWidgetsDone, waitingForWidgets } from '../../stores/widgetsFirst'
import { catchUpExams, movedText, undoCatchUp } from './studyPlan'

const KEY = 'orbit-exam-catchup'

/** is what's on this device today's truth? */
export function upToDate(s: { authChecked: boolean; user: unknown; state: string; lastSync: number | null }, now = new Date()): boolean {
  if (!s.authChecked) return false
  if (!s.user) return true
  return s.state === 'idle' && !!s.lastSync && toDateKey(s.lastSync) === toDateKey(now)
}

/** move them now, and say so (with Undo) */
export async function catchUpNow() {
  const moves = await catchUpExams()
  if (moves.length) toast(movedText(moves), 'success', { action: { label: 'Undo', run: () => void undoCatchUp(moves) } })
  return moves.length
}

export function startExamCatchUp(): () => void {
  let busy = false
  const check = () => {
    const today = toDateKey()
    if (busy || waitingForWidgets() || document.visibilityState !== 'visible' || localStorage.getItem(KEY) === today || !upToDate(useSync.getState())) return
    busy = true
    void catchUpNow()
      // (once a day: after an Undo they stay where they were put)
      .then(() => localStorage.setItem(KEY, today))
      .catch((e) => console.warn('[orbit] exam plan', e))
      .finally(() => (busy = false))
  }
  const un = useSync.subscribe(check)
  // a study task ticked off on a widget first
  const unWidgets = onWidgetsDone(check)
  document.addEventListener('visibilitychange', check)
  // the day can change while Orbit is open
  const timer = window.setInterval(check, 5 * 60_000)
  check()
  return () => {
    un()
    unWidgets()
    document.removeEventListener('visibilitychange', check)
    window.clearInterval(timer)
  }
}
