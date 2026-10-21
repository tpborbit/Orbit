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

/** "Invert colours" view of a document: ink is shown with its lightness flipped (hue kept). */
export const InvertContext = createContext(false)
export const useInvert = () => useContext(InvertContext)

const invCache = new Map<string, string>()
/** Lightness-inverted colour (same rule as inverted PDF pages); non-hex colours pass through. */
export function invertColor(c: string): string {
  const hit = invCache.get(c)
  if (hit) return hit
  const m = /^#([0-9a-f])([0-9a-f])([0-9a-f])$/i.exec(c)
  const hex = m ? m.slice(1).map((x) => x + x) : (/^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(c) ?? []).slice(1)
  if (hex.length !== 3) return c
  const [r, g, b] = hex.map((h) => parseInt(h, 16))
  const k = 255 - Math.max(r, g, b) - Math.min(r, g, b)
  const out = '#' + [r + k, g + k, b + k].map((v) => v.toString(16).padStart(2, '0')).join('')
  invCache.set(c, out)
  return out
}
