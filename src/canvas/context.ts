import { createContext, useContext } from 'react'
import type { FocusSession, Goal, Habit, HabitLog, Note, OrbitDocument, Project, Task } from '../db/types'
import type { PaperStyle } from './paper'
import type { EditorStore } from './store'

export interface CanvasActions {
  toggleTask: (id: string) => void
  openTask: (id: string) => void
  openDocument: (documentId: string, pageId?: string) => void
  openProject: (id: string) => void
  openGoal: (id: string) => void
  openNote: (id: string) => void
  openPlanner: (date: string) => void
  toggleHabit: (habitId: string, date: string) => void
  toggleFocus: () => void
  toggleChecklistItem: (objectId: string, itemId: string) => void
}

export interface CanvasData {
  tasks: Map<string, Task>
  allTasks: Task[]
  projects: Map<string, Project>
  goals: Map<string, Goal>
  notes: Map<string, Note>
  documents: Map<string, OrbitDocument>
  habits: Habit[]
  habitLogs: HabitLog[]
  sessionsToday: FocusSession[]
  paper: PaperStyle
  /** taps on widget controls (checkboxes, buttons) are active */
  interactive: boolean
  actions: CanvasActions
}

export const CanvasDataContext = createContext<CanvasData | null>(null)
export const useCanvasData = () => {
  const c = useContext(CanvasDataContext)
  if (!c) throw new Error('CanvasDataContext missing')
  return c
}

/** Current zoom, for resolution-dependent rendering (PDF pages). Updated at low frequency. */
export const ViewScaleContext = createContext(1)
export const useViewScale = () => useContext(ViewScaleContext)

export const EditorStoreContext = createContext<EditorStore | null>(null)

/** Set while a navigation tap is forwarded to a widget control from a non-select tool. */
export const tapGate = { forced: false }
