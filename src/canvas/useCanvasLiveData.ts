import { useMemo } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { addDays } from 'date-fns'
import { db } from '../db/db'
import { toDateKey } from '../lib/util'

/** Live records that canvas widgets display. Everything here is real stored data. */
export function useCanvasLiveData() {
  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const goals = useLiveQuery(() => db.goals.toArray(), []) ?? []
  const notes = useLiveQuery(() => db.notes.toArray(), []) ?? []
  const documents = useLiveQuery(() => db.documents.toArray(), []) ?? []
  const habits = useLiveQuery(() => db.habits.toArray(), []) ?? []
  const today = toDateKey()
  const weekAgo = toDateKey(addDays(new Date(), -6))
  const habitLogs = useLiveQuery(() => db.habitLogs.where('date').between(weekAgo, today, true, true).toArray(), [weekAgo, today]) ?? []
  const sessionsToday = useLiveQuery(() => db.focusSessions.where('date').equals(today).toArray(), [today]) ?? []
  return useMemo(
    () => ({
      allTasks: tasks,
      tasks: new Map(tasks.map((t) => [t.id, t])),
      projects: new Map(projects.map((p) => [p.id, p])),
      goals: new Map(goals.map((g) => [g.id, g])),
      notes: new Map(notes.map((n) => [n.id, n])),
      documents: new Map(documents.map((d) => [d.id, d])),
      habits,
      habitLogs,
      sessionsToday,
    }),
    [tasks, projects, goals, notes, documents, habits, habitLogs, sessionsToday],
  )
}
