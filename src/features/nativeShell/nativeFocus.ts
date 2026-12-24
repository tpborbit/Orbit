import { db } from '../../db/db'
import { getSettings, setTaskDone, updateSettings } from '../../db/repo'
import type { FocusMode, FocusPrefs } from '../../db/types'
import { useFocus, type DrinkId } from '../../stores/focus'
import { patchFocusPrefs } from '../../lib/focusRooms'
import { setLayer, type AmbienceKind } from '../cafe/ambience'

export interface NativeFocusCommand {
  action?: string
  mode?: FocusMode | 'break'
  noLimit?: boolean
  note?: string
  drink?: DrinkId
  name?: string
  taskId?: string | null
  projectId?: string | null
  subject?: string
  preset?: FocusPrefs['preset']
  /** the changed settings only */
  patch?: Partial<FocusPrefs>
  k?: AmbienceKind
  vol?: number
  videoId?: string
  /** the videos that follow it (a playlist); missing: the whole library */
  queue?: string[]
  size?: 's' | 'm' | 'l'
  id?: string
}

/** what you're working on: a task (it brings its project and subject), a project, or a few words of your own */
async function link(a: NativeFocusCommand) {
  const f = useFocus.getState()
  if (a.taskId !== undefined) {
    const task = a.taskId ? await db.tasks.get(a.taskId) : undefined
    // "Nothing" clears it all; a task without a project keeps the one you chose
    f.setLink(
      task
        ? { taskId: task.id, projectId: task.projectId ?? f.timer.projectId, subject: task.subject ?? f.timer.subject, note: undefined }
        : { taskId: undefined, projectId: undefined, subject: undefined, note: undefined },
    )
  } else if (a.note !== undefined) f.setLink({ taskId: undefined, note: a.note.trim() || undefined })
  else if (a.projectId !== undefined) f.setLink({ projectId: a.projectId || undefined })
}

/**
 * Every button of the native focus rooms, on the Focus page and in a notebook's focus panel (Shell/FocusRoom.swift):
 * one set of actions for the Timer, the Cookie oven and the Café.
 */
export async function nativeFocusAction(a: NativeFocusCommand) {
  const f = useFocus.getState()
  switch (a.action) {
    case 'start':
      // an order brings its own length: set first, then the session starts with it
      if (a.patch) await nativeFocusAction({ action: 'prefs', patch: a.patch })
      await f.begin({ mode: a.mode ?? f.timer.mode, noLimit: a.noLimit, note: a.note, cafe: a.drink ? { drink: a.drink, name: a.name ?? '' } : undefined })
      break
    case 'pause':
      f.pause()
      break
    case 'resume':
      f.resume()
      break
    case 'finish':
      f.finishNow()
      break
    case 'reset':
      await f.reset()
      break
    case 'mode':
      if (a.mode && a.mode !== 'break') await f.setMode(a.mode)
      break
    case 'link':
      await link(a)
      break
    case 'prefs': {
      const prefs = patchFocusPrefs((await getSettings()).focus, a.patch ?? {})
      await updateSettings({ focus: prefs })
      useFocus.getState().applyPrefs(prefs)
      break
    }
    case 'preset':
      await nativeFocusAction({ action: 'prefs', patch: a.preset === '25/5' ? { focusMin: 25, shortBreakMin: 5 } : a.preset === '50/10' ? { focusMin: 50, shortBreakMin: 10 } : {} })
      break
    case 'task-done': {
      const task = a.id ? await db.tasks.get(a.id) : undefined
      if (task && task.status !== 'done') await setTaskDone(task.id, true)
      break
    }
    case 'ambience':
      if (a.k) setLayer(a.k, a.vol ?? 0)
      break
    case 'video':
      if (a.videoId)
        f.openVideo(
          a.videoId,
          a.queue?.length ? a.queue : (await db.videos.toArray()).map((v) => v.id),
        )
      break
    case 'video-next':
      f.nextVideo()
      break
    case 'video-prev':
      f.prevVideo()
      break
    case 'video-close':
      f.openVideo(null)
      break
    case 'video-collapse':
      f.setVideoCollapsed(!f.videoCollapsed)
      break
    case 'video-size':
      f.setVideoSize(a.size ?? 'm')
      break
  }
}
