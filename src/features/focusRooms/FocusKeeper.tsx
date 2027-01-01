/* While a session runs, whatever page is open (the iPad's FocusKeeper): the screen stays on, the phone says when it
 * ends, a finished one keeps its cookie, and Study with me's video follows the timer. */
import { useLiveQuery } from 'dexie-react-hooks'
import { useEffect, useRef } from 'react'
import { db } from '../../db/db'
import { useSettings } from '../../stores/settings'
import { useFocus } from '../../stores/focus'
import { endsAt } from '../../lib/timer'
import { toDateKey } from '../../lib/util'
import { useStage } from '../study/stage'
import { keepCookies, useRoomPrefs } from './prefs'
import { focusAlarm, keepAwake } from './device'
import { studyFollows } from './follow'
import { scheduleReminders, useReminder } from '../cards/reminder'
import { startWidgets } from '../widgets/android'
import { startAndroidSafety } from '../backup/androidStart'

const NO_LIMIT_MS = 4 * 60 * 60_000

export function FocusKeeper() {
  const timer = useFocus((s) => s.timer)
  const prefs = useSettings().focus
  const today = toDateKey()
  const sessions = useLiveQuery(() => db.focusSessions.where('date').equals(today).toArray(), [today])
  useEffect(() => {
    if (sessions) keepCookies(sessions, today)
  }, [sessions, today])

  // Android: the Home screen widgets
  useEffect(() => startWidgets(), [])
  useEffect(() => startAndroidSafety(), [])

  // the daily study reminder follows the cards and tasks
  const minute = useReminder((s) => s.minute)
  const perDay = useSettings().newCardsPerDay
  const cards = useLiveQuery(() => db.cards.toArray(), [])
  const tasks = useLiveQuery(() => db.tasks.toArray(), [])
  useEffect(() => {
    if (cards && tasks) scheduleReminders(cards, tasks, minute, perDay ?? {})
  }, [cards, tasks, minute, perDay])

  const running = timer.status === 'running'
  const ends = endsAt(timer)
  useEffect(() => {
    keepAwake(running && timer.mode === 'focus' && prefs.keepAwake !== false)
  }, [running, timer.mode, prefs.keepAwake])
  useEffect(() => {
    const noLimit = timer.mode === 'focus' && timer.plannedMs === NO_LIMIT_MS && prefs.focusMin !== 240
    const wanted = running && prefs.notifications && !noLimit && !!ends
    const focus = timer.mode === 'focus'
    focusAlarm({ at: wanted ? ends : 0, title: focus ? 'Nicely done' : 'Break over', body: focus ? 'Your focus session is finished. Time for a break.' : 'Ready to focus again?', sound: prefs.sound })
  }, [running, ends, timer.mode, timer.plannedMs, prefs.notifications, prefs.sound, prefs.focusMin])

  const was = useRef('')
  useEffect(() => {
    const now = timer.mode + '|' + timer.status
    if (now === was.current) return
    was.current = now
    if (!studyFollows() || !useRoomPrefs.getState().pauses) return
    useStage.getState().control?.(timer.status === 'running' && timer.mode === 'focus' ? 'play' : 'pause')
  }, [timer.status, timer.mode])
  return null
}
