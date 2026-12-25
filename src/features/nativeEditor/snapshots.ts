import { loadTextFonts } from '../../canvas/text'
import { isAndroidApp, trail } from '../../native'
import type { FontKey } from '../../db/types'
/* Items the native editor doesn't draw itself yet (text, pictures, stickers, cards, widgets,
 * comments) are drawn here with the classic editor's own components — so they look exactly the
 * same — and handed to the native editor as images placed where the item is. */
import { createElement } from 'react'
import { createRoot } from 'react-dom/client'
import { Layer, Stage } from 'react-konva'
import type Konva from 'konva'
import { db } from '../../db/db'
import type { CanvasObject, CanvasObjectType, OrbitDocument } from '../../db/types'
import { CanvasDataContext, InvertContext, ViewScaleContext, type CanvasData } from '../../canvas/context'
import { ObjectNode } from '../../canvas/nodes'
import { paperStyle } from '../../canvas/paper'
import { toDateKey } from '../../lib/util'

/** types the native editor draws itself */
// (Android's editor draws ink, shapes and text itself; pictures, cards and widgets come to it as these pictures)
export const NATIVE_TYPES = new Set(isAndroidApp ? ['stroke', 'shape', 'connector', 'text'] : ['stroke', 'shape', 'connector', 'focus', 'image', 'text'])

export interface Snapshot {
  /** PNG, base64 */
  png: string
  /** where the image goes on its page (page units) */
  x: number
  y: number
  w: number
  h: number
  /** the item's version the image shows */
  updatedAt: string
  /** an animated picture (GIF): the native editor plays it from the file */
  animated?: boolean
}

const noop = () => {}

/** which stored lists each kind of card shows (see canvas/nodes.tsx); ink, text, shapes and pictures need none */
type Lists = 'tasks' | 'projects' | 'goals' | 'notes' | 'documents' | 'habits' | 'sessions'
const NEEDS: Record<CanvasObjectType, Lists[]> = {
  stroke: [],
  text: [],
  shape: [],
  image: [],
  connector: [],
  comment: [],
  task: ['tasks', 'projects'],
  project: ['tasks', 'projects'],
  goal: ['tasks', 'goals'],
  note: ['notes'],
  // (a page put on a board shows that page's own cards too)
  pdfPage: ['tasks', 'projects', 'goals', 'notes', 'documents', 'habits', 'sessions'],
  document: ['documents'],
  calendar: ['tasks'],
  focus: ['tasks', 'sessions'],
  habits: ['habits'],
}
const ALL = NEEDS.pdfPage
export const listsFor = (objects?: Array<{ type: string }>): Set<Lists> => new Set(objects ? objects.flatMap((o) => NEEDS[o.type as CanvasObjectType] ?? ALL) : ALL)

/**
 * What the cards on a page show. `objects`: the items about to be drawn, so only the lists they need are read (a
 * notebook's cover of plain ink read every notebook, task and note first).
 */
export async function canvasData(doc: OrbitDocument, objects?: Array<{ type: string }>): Promise<CanvasData> {
  const need = listsFor(objects)
  const read = <T>(k: Lists, get: () => PromiseLike<T[]>): PromiseLike<T[]> => (need.has(k) ? get() : Promise.resolve([]))
  const [tasks, projects, goals, notes, documents, habits, habitLogs, sessionsToday] = await Promise.all([
    read('tasks', () => db.tasks.toArray()),
    read('projects', () => db.projects.toArray()),
    read('goals', () => db.goals.toArray()),
    read('notes', () => db.notes.toArray()),
    read('documents', () => db.documents.toArray()),
    read('habits', () => db.habits.toArray()),
    read('habits', () => db.habitLogs.toArray()),
    read('sessions', () => db.focusSessions.where('date').equals(toDateKey()).toArray()),
  ])
  return {
    allTasks: tasks,
    tasks: new Map(tasks.map((t) => [t.id, t])),
    projects: new Map(projects.map((p) => [p.id, p])),
    goals: new Map(goals.map((g) => [g.id, g])),
    notes: new Map(notes.map((n) => [n.id, n])),
    documents: new Map(documents.map((d) => [d.id, d])),
    habits,
    habitLogs,
    sessionsToday,
    paper: paperStyle(doc.paper, false),
    interactive: false,
    actions: { toggleTask: noop, openTask: noop, openDocument: noop, openProject: noop, openGoal: noop, openNote: noop, openPlanner: noop, toggleHabit: noop, toggleFocus: noop, toggleChecklistItem: noop },
  } as CanvasData
}

const toBase64 = (c: HTMLCanvasElement) => c.toDataURL('image/png').split(',')[1] ?? ''

/**
 * Draw every item of one page that the native editor doesn't draw, each as its own image.
 * `scale` is pixels per page unit (sharp enough to zoom in).
 */
async function renderPage(data: CanvasData, page: { width: number; height: number }, objects: CanvasObject[], scale: number, invert = false): Promise<Record<string, Snapshot>> {
  // bundled fonts (TH Sarabun New → Sarabun) ready before the text is drawn
  await loadTextFonts(objects.map((o) => (o.type === 'text' ? (o.data as { font?: FontKey }).font : undefined))).catch(() => {})
  const host = document.createElement('div')
  host.style.cssText = 'position:fixed;left:-100000px;top:0;pointer-events:none;'
  document.body.appendChild(host)
  const root = createRoot(host)
  let stage: Konva.Stage | null = null
  const sorted = [...objects].sort((a, b) => a.z - b.z)
  root.render(
    // inverted documents: text and cards follow the inverted page, pictures keep their colours (like the web)
    createElement(
      InvertContext.Provider,
      { value: invert },
      createElement(
        CanvasDataContext.Provider,
        { value: data },
        createElement(
          ViewScaleContext.Provider,
          { value: scale },
          createElement(
            Stage,
            { width: page.width, height: page.height, ref: (s: Konva.Stage | null) => void (stage = s) },
            createElement(Layer, null, ...sorted.map((o) => createElement(ObjectNode, { key: o.id, o, draggable: false, listening: false, editing: false }))),
          ),
        ),
      ),
    ),
  )
  // let pictures, fonts and nested PDF pages load
  await new Promise((r) => setTimeout(r, 150))
  await document.fonts?.ready
  await new Promise((r) => setTimeout(r, 350))
  const out: Record<string, Snapshot> = {}
  try {
    const st = stage as Konva.Stage | null
    if (!st) return out
    const nodes = st.find('.obj')
    for (const o of sorted) {
      const node = nodes.find((n) => n.id() === o.id)
      if (!node) continue
      nodes.forEach((n) => n.visible(n === node))
      const r = node.getClientRect()
      if (!(r.width > 0 && r.height > 0)) continue
      const pad = 2
      const x = Math.floor(r.x - pad)
      const y = Math.floor(r.y - pad)
      const w = Math.ceil(r.width + pad * 2)
      const h = Math.ceil(r.height + pad * 2)
      st.draw()
      const canvas = st.toCanvas({ x, y, width: w, height: h, pixelRatio: scale })
      out[o.id] = { png: toBase64(canvas), x, y, w, h, updatedAt: o.updatedAt }
      if (o.type === 'image' && (await db.files.get(o.data.fileId))?.type === 'image/gif') out[o.id].animated = true
    }
  } finally {
    root.unmount()
    host.remove()
  }
  return out
}

/**
 * Images for every item the native editor doesn't draw, page by page (pages near `firstPageId`
 * first); `onPage` receives each page's images as soon as they're ready.
 */
export async function renderSnapshots(doc: OrbitDocument, objects: CanvasObject[], onPage: (snaps: Record<string, Snapshot>) => void, opts: { scale?: number; firstPageId?: string; cancelled?: () => boolean } = {}) {
  const scale = opts.scale ?? 3
  const rich = objects.filter((o) => !NATIVE_TYPES.has(o.type))
  if (!rich.length) return
  trail(`drawing ${rich.length} items as pictures`)
  const data = await canvasData(doc, rich)
  const byPage = new Map<string, CanvasObject[]>()
  for (const o of rich) {
    const pid = o.ownerId.slice(doc.id.length + 1)
    if (!byPage.has(pid)) byPage.set(pid, [])
    byPage.get(pid)!.push(o)
  }
  const start = Math.max(0, doc.pages.findIndex((p) => p.id === opts.firstPageId))
  const order = [...doc.pages.slice(start), ...doc.pages.slice(0, start)]
  for (const p of order) {
    if (opts.cancelled?.()) return
    const list = byPage.get(p.id)
    if (!list) continue
    const snaps = await renderPage(data, p, list, scale, !!doc.invert)
    if (Object.keys(snaps).length) onPage(snaps)
  }
}
