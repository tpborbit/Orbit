/* What the Android Home screen widgets show: the same snapshot, by the same rules, as the iPad writes for its own
 * (Shell/OrbitWidgets.swift). */
import { addDays } from 'date-fns'
import { db } from '../../db/db'
import type { CalendarEvent, Flashcard, FocusSession, OrbitDocument, Project, Settings, Task } from '../../db/types'
import type { TimerState } from '../../lib/timer'
import { toDateKey } from '../../lib/util'
import { cardsInfo } from '../cards/summary'

export interface WidgetLook {
  paper: boolean
  night: boolean
  accent: string
  accentDark: string
  /** the folder tabs: Today, cards, tasks, exam, the rest */
  tabs: string[]
}

export interface WidgetSnapshot {
  day: string
  look: WidgetLook
  tasks: Array<{ id: string; title: string; due: string; time: string; done: boolean; doneDay: string; exam: string }>
  events: Array<{ id: string; title: string; place: string; color: string; start: number; end: number; allDay: boolean }>
  exams: Array<{ id: string; title: string; due: string; time: string; studied: number; planned: number }>
  decks: Array<{ name: string; due: number }>
  hasCards: boolean
  cardsDone: number
  week: number[]
  docs: Array<{ id: string; title: string; updated: string; page: number; pages: number }>
  focus: { status: string; mode: string; note: string; planned: number; before: number; since: number; minutes: number; noLimit: boolean; notify: boolean; sound: boolean }
  minutes: Record<string, number>
  sessions: Array<{ id: string; title: string; day: string; minutes: number; start: number }>
  subjects: Array<{ name: string; minutes: number }>
  subjectsWeek: string
}

export interface SnapshotInput {
  now: Date
  look: WidgetLook
  tasks: Task[]
  events: CalendarEvent[]
  cards: Flashcard[]
  docs: OrbitDocument[]
  sessions: FocusSession[]
  projects: Project[]
  settings: Pick<Settings, 'focus' | 'newCardsPerDay'>
  timer: TimerState
  noLimit: boolean
}

const monday = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate() - ((d.getDay() + 6) % 7))

export function widgetSnapshot(i: SnapshotInput): WidgetSnapshot {
  const { now } = i
  const today = toDateKey(now)
  const soon = toDateKey(addDays(now, 7))
  const info = cardsInfo(i.cards, i.tasks, now, i.settings.newCardsPerDay)
  const exams = info.exams.slice(0, 4)
  const examIds = new Set(exams.map((e) => e.id))
  const tasks = i.tasks
    .flatMap((t) => {
      if (t.status === 'cancelled') return []
      const done = t.status === 'done'
      const due = t.dueDate ?? ''
      const doneDay = done && t.completedAt && toDateKey(new Date(t.completedAt)) === today ? today : ''
      const forExam = t.description?.startsWith('exam:') ? t.description.slice(5) : ''
      if (done ? !(doneDay || due === today) : !(due && (due <= soon || examIds.has(forExam)))) return []
      return [{ id: t.id, title: t.title, due, time: t.dueTime ?? '', done, doneDay, exam: forExam }]
    })
    .sort((a, b) => `${a.due} ${a.time} ${a.id}`.localeCompare(`${b.due} ${b.time} ${b.id}`))
    .slice(0, 120)

  const decks = info.decks
    .map((d) => ({ name: d.deck, due: Math.max(0, d.due - d.waiting + d.newToday) }))
    .sort((a, b) => b.due - a.due || a.name.localeCompare(b.name))

  const titles = new Map(i.tasks.map((t) => [t.id, t]))
  const projects = new Map(i.projects.map((p) => [p.id, p.name]))
  const minutes: Record<string, number> = {}
  const sessions: WidgetSnapshot['sessions'] = []
  const by = new Map<string, number>()
  const mon = toDateKey(monday(now))
  for (const x of i.sessions) {
    if (x.mode !== 'focus') continue
    const m = x.elapsedMs / 60_000
    minutes[x.date] = (minutes[x.date] ?? 0) + m
    const task = x.taskId ? titles.get(x.taskId) : undefined
    if (x.date === today) sessions.push({ id: x.id, title: task?.title || x.note || x.subject || 'Focus', day: x.date, minutes: m, start: x.startedAt })
    if (x.date >= mon) {
      const name = x.subject || task?.subject || (x.projectId ? projects.get(x.projectId) : '') || ''
      if (name) by.set(name, (by.get(name) ?? 0) + m)
    }
  }

  const prefs = i.settings.focus
  const t = i.timer
  const idle = t.status === 'idle'
  const planned = idle ? prefs.focusMin * 60_000 : t.plannedMs
  // the same running session is always written the same way: since = when it would have begun without pauses
  const since = t.status === 'running' && t.segmentStartedAt ? t.segmentStartedAt - t.accumulatedMs : 0
  const note = idle ? '' : (t.taskId ? titles.get(t.taskId)?.title : '') || t.note || t.subject || ''

  return {
    day: today,
    look: i.look,
    tasks,
    events: [...i.events]
      .sort((a, b) => a.start - b.start)
      .slice(0, 60)
      .map((e) => ({ id: `${e.id}|${e.start}`, title: e.title, place: e.location ?? '', color: e.color, start: e.start, end: e.end, allDay: e.allDay })),
    exams: exams.map((e) => ({ id: e.id, title: e.title, due: e.dueDate, time: e.dueTime, studied: e.studied, planned: e.planned })),
    decks: decks.slice(0, 8),
    hasCards: decks.length > 0,
    cardsDone: info.doneToday,
    week: info.week.map((d) => d.due),
    docs: i.docs
      .filter((d) => !d.isPlanner && !d.locked)
      .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt))
      .slice(0, 4)
      .map((d) => ({ id: d.id, title: d.title, updated: d.updatedAt, page: Math.max(1, d.pages.findIndex((p) => p.id === d.lastPageId) + 1), pages: Math.max(1, d.pages.length) })),
    focus: {
      status: t.status,
      mode: t.mode,
      note,
      planned,
      before: t.status === 'paused' ? Math.round(t.accumulatedMs) : 0,
      since,
      minutes: Math.max(1, prefs.focusMin),
      noLimit: !idle && i.noLimit,
      notify: !!prefs.notifications,
      sound: !!prefs.sound,
    },
    minutes,
    sessions: sessions.sort((a, b) => b.start - a.start).slice(0, 8),
    subjects: [...by].map(([name, m]) => ({ name, minutes: m })).sort((a, b) => b.minutes - a.minutes || a.name.localeCompare(b.name)).slice(0, 3),
    subjectsWeek: mon,
  }
}

/** everything the snapshot is made from that lives in the database */
export async function widgetRows(now: Date) {
  const since = toDateKey(addDays(monday(now), -7))
  const [tasks, cards, docs, sessions, projects] = await Promise.all([
    db.tasks.toArray(),
    db.cards.toArray(),
    db.documents.toArray(),
    db.focusSessions.where('date').aboveOrEqual(toDateKey(addDays(now, -70)) < since ? toDateKey(addDays(now, -70)) : since).toArray(),
    db.projects.toArray(),
  ])
  return { tasks, cards, docs, sessions, projects }
}
