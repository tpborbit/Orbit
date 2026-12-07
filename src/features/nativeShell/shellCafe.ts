import { db } from '../../db/db'
import { getSettings, setTaskDone } from '../../db/repo'
import { useFocus, MODE_LABEL, type CupSize, type DrinkId } from '../../stores/focus'
import { elapsed, remaining } from '../../lib/timer'
import { activeLayers, onAmbienceChange, setLayer, stopAll, type AmbienceKind } from '../cafe/ambience'
import { cafeCupPng, cafeRoomPngs } from '../nativeEditor/cafeArt'
import { toDateKey } from '../../lib/util'

/**
 * The native Café on the iPad's Focus page (the same native Café as in a notebook's focus panel,
 * Editor/EditorCafe.swift): what it needs to know (`focusInfo`) and what its buttons do.
 */
export async function focusInfo() {
  const f = useFocus.getState()
  const t = f.timer
  const prefs = (await getSettings()).focus
  const task = t.taskId ? await db.tasks.get(t.taskId) : undefined
  const today = await db.focusSessions.where('date').equals(toDateKey()).toArray()
  const mins = Math.round(today.filter((x) => x.mode === 'focus').reduce((a, x) => a + x.elapsedMs, 0) / 60000)
  const tasks = await db.tasks.filter((x) => x.status === 'todo' || x.status === 'in_progress').toArray()
  const videos = await db.videos.toArray()
  let cafeName = ''
  try {
    cafeName = localStorage.getItem('orbit-cafe-name') ?? ''
  } catch {
    /* private mode */
  }
  return {
    label: MODE_LABEL[t.mode],
    mode: t.mode,
    status: t.status,
    remainingMs: remaining(t, Date.now()),
    plannedMs: t.plannedMs,
    at: Date.now(),
    subtitle: task ? task.title : `${mins} min focused today`,
    focusCount: t.focusCount,
    taskId: t.taskId ?? null,
    projectId: t.projectId ?? null,
    prefs,
    tasks: tasks.map((x) => ({ id: x.id, title: x.title, projectId: x.projectId ?? null, subject: x.subject ?? null })),
    today: toDateKey(),
    videos: videos.map((v) => ({ id: v.id, title: v.title, channel: v.channel ?? '' })),
    cafe: f.cafe,
    cafeAcked: f.cafeAcked,
    cafeLast: f.cafe ? ((s) => (s ? { status: s.status, elapsedMs: s.elapsedMs } : null))(await db.focusSessions.get(f.cafe.sessionId)) : null,
    cafeTask: f.cafe?.taskId ? ((x) => (x ? { title: x.title, status: x.status } : null))(await db.tasks.get(f.cafe.taskId)) : null,
    elapsedMs: elapsed(t, Date.now()),
    ambience: activeLayers(),
    cafeName,
    sessionId: t.sessionId ?? null,
  }
}

type Reply = (d: Record<string, unknown>) => void

/** a button in the native Café: { action: start | finish | did-it | next | break | leave | ambience | room | cup | pause | resume | reset | video } */
export async function cafeAction(c: Record<string, unknown>, reply: Reply) {
  const a = c as { action: string; drink?: DrinkId; size?: CupSize; name?: string; intent?: string; taskId?: string; k?: AmbienceKind; vol?: number; w?: number; h?: number; fill?: number; cupSize?: number; key?: string; videoId?: string }
  const f = useFocus.getState()
  switch (a.action) {
    case 'start':
      if (!a.drink || !a.size) break
      try {
        localStorage.setItem('orbit-cafe-name', (a.name ?? '').trim())
      } catch {
        /* private mode */
      }
      f.startCafe({ drink: a.drink, size: a.size, name: (a.name ?? '').trim(), intent: (a.intent ?? '').trim(), taskId: a.taskId || undefined })
      break
    case 'finish':
      f.finishNow()
      break
    case 'did-it':
      if (f.cafe?.taskId) {
        const tk = await db.tasks.get(f.cafe.taskId)
        if (tk && tk.status !== 'done') await setTaskDone(tk.id, true)
      }
      break
    case 'next':
      if (f.cafe) f.ackCafe(f.cafe.sessionId)
      if (f.timer.mode !== 'focus') await f.setMode('focus')
      break
    case 'break':
      if (f.cafe) f.ackCafe(f.cafe.sessionId)
      if (useFocus.getState().timer.status === 'idle') useFocus.getState().start()
      break
    case 'leave':
      if (f.cafe) f.ackCafe(f.cafe.sessionId)
      stopAll()
      break
    case 'ambience':
      if (a.k) setLayer(a.k, a.vol ?? 0)
      break
    case 'pause':
      f.pause()
      break
    case 'resume':
      f.resume()
      break
    case 'reset':
      await f.reset()
      break
    case 'video':
      if (a.videoId) f.openVideo(a.videoId, (await db.videos.toArray()).map((v) => v.id))
      break
    case 'room':
      try {
        const r = await cafeRoomPngs(a.w ?? 1000, a.h ?? 620, activeLayers().includes('rain'))
        reply({ kind: 'cafeRoom', room: r.room, people: r.people, w: a.w, h: a.h })
      } catch (e) {
        reply({ kind: 'toast', text: `The café couldn’t be drawn: ${(e as Error).message}` })
      }
      return
    case 'cup':
      try {
        if (a.drink) reply({ kind: 'cafeCup', key: a.key, png: await cafeCupPng(a.drink, a.fill ?? 1, a.name || undefined, a.cupSize ?? 150) })
      } catch {
        /* asked again on the next tick */
      }
      return
  }
  reply({ kind: 'focusInfo', focus: await focusInfo() })
}

/** the Café's sounds changed (or the timer did): it's told */
export function watchCafe(reply: Reply) {
  const push = () => void focusInfo().then((focus) => reply({ kind: 'focusInfo', focus }))
  const un1 = onAmbienceChange(push)
  const un2 = useFocus.subscribe((s, p) => {
    if (s.timer.status !== p.timer.status || s.timer.mode !== p.timer.mode || s.cafe !== p.cafe || s.cafeAcked !== p.cafeAcked || s.timer.sessionId !== p.timer.sessionId) push()
  })
  return () => {
    un1()
    un2()
  }
}
