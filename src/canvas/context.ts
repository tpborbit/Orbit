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

/** The part of the world on screen once the view has settled (pan/zoom stopped ~160 ms):
 * world rect = (-x/scale, -y/scale, width/scale, height/scale). Used to draw just the visible
 * part of a PDF page sharply at any zoom. */
export interface SettledView {
  x: number
  y: number
  scale: number
  width: number
  height: number
}
export const SettledViewContext = createContext<SettledView | null>(null)
export const useSettledView = () => useContext(SettledViewContext)

export const EditorStoreContext = createContext<EditorStore | null>(null)

/** Set while a navigation tap is forwarded to a widget control from a non-select tool. */
export const tapGate = { forced: false }

/** "Invert colours" view of a document: every ink colour becomes its opposite (like iPad Classic Invert). */
export const InvertContext = createContext(false)
export const useInvert = () => useContext(InvertContext)

const invCache = new Map<string, string>()
/** Inverted colour: the opposite colour (255 − each channel), then pushed so a dark colour turns clearly
 *  light and a light colour clearly dark: black→white, teal→dark red, navy→light yellow.
 *  Accepts #rgb, #rrggbb, #rrggbbaa and rgb()/rgba(); anything else passes through. */
export function invertColor(c: string): string {
  const hit = invCache.get(c)
  if (hit) return hit
  let rgb: number[] | null = null
  let alpha = ''
  const short = /^#([0-9a-f])([0-9a-f])([0-9a-f])$/i.exec(c)
  const long = /^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})?$/i.exec(c)
  const fn = /^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*(?:,\s*([\d.]+)\s*)?\)$/i.exec(c)
  if (short) rgb = short.slice(1, 4).map((h) => parseInt(h + h, 16))
  else if (long) {
    rgb = long.slice(1, 4).map((h) => parseInt(h, 16))
    alpha = long[4] ?? ''
  } else if (fn) {
    rgb = fn.slice(1, 4).map(Number)
    if (fn[4] !== undefined) alpha = Math.round(Math.min(1, Number(fn[4])) * 255).toString(16).padStart(2, '0')
  }
  if (!rgb) return c
  const src = rgb.map((v) => Math.max(0, Math.min(255, v)))
  let inv = src.map((v) => 255 - v)
  // make the change obvious: a dark colour becomes clearly light, a light colour clearly dark
  const lum = (x: number[]) => (0.299 * x[0] + 0.587 * x[1] + 0.114 * x[2]) / 255
  const toward = (x: number[], to: number, t: number) => x.map((v) => v + (to - v) * t)
  const wasDark = lum(src) < 0.5
  const ok = (x: number[]) => (wasDark ? lum(x) >= 0.62 : lum(x) <= 0.38)
  if (!ok(inv)) {
    let lo = 0
    let hi = 1
    for (let i = 0; i < 16; i++) {
      const mid = (lo + hi) / 2
      if (ok(toward(inv, wasDark ? 255 : 0, mid))) hi = mid
      else lo = mid
    }
    inv = toward(inv, wasDark ? 255 : 0, hi)
  }
  const out = '#' + inv.map((v) => Math.round(v).toString(16).padStart(2, '0')).join('') + alpha
  invCache.set(c, out)
  return out
}
