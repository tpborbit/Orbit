import { createStore, type StoreApi } from 'zustand/vanilla'
import { db } from '../db/db'
import type { CanvasObject, FontKey, InkTool, ShapeKind, TextVariant } from '../db/types'
import { newId, nowIso, saveOnLeave } from '../lib/util'

/* -------------------------------- Tools ------------------------------- */

export type Tool =
  | 'select'
  | 'hand'
  | 'lasso'
  | InkTool
  | 'eraser'
  | 'text'
  | 'shape'
  | 'connector'
  | 'laser'

export type PenType = 'fountain' | 'ballpoint' | 'brush'
export interface InkOptions {
  color: string
  size: number
  /** three size slots; each can be adjusted (tap the selected slot again) */
  sizes: [number, number, number]
}

export interface PaletteSet {
  id: string
  name: string
  colors: string[]
}

export interface ToolOptions {
  ink: Record<InkTool, InkOptions>
  /** the iPad toolbar's own colour (Settings › Writing & canvas); '' = the default glass */
  toolbarColor?: string
  /** the iPad bars' other colours (Settings › Toolbar): toolbar icons, top bar background, top bar icons; '' = Auto */
  toolbarInk?: string
  headerColor?: string
  headerInk?: string
  /** each bar item's own colours: 'bar:nav' | 'tab:<docId>' | 'tool:<key>' | 'row:tools' … → { bg, ink } ('' / missing = Auto) */
  barItems?: Record<string, { bg?: string; ink?: string }>
  /** notebook tabs: '' Auto (top bar's colour) | 'paper' (the paper theme's colours in turn; tab n and n+6 match) | 'one' */
  tabMode?: '' | 'paper' | 'one'
  /** the ready-made bar style last picked ('' / 'auto', 'paper', 'accent') or 'own' after any change */
  barStyle?: string
  /** user-editable colour palettes (the live toolbar palette = the active set's colours) */
  palettes: { ink: string[]; highlighter: string[] }
  /** saved palette sets the toolbar can switch between */
  paletteSets: { ink: PaletteSet[]; highlighter: PaletteSet[] }
  activeSet: { ink: string; highlighter: string }
  /** custom colours the user has added before (newest first) */
  recentColors: string[]
  /** your own preset colours in the colour panel (empty = Orbit's) */
  presetColors: string[]
  /** the ready-made palettes shown at the top of the colour panel (names; empty = the first three) */
  pinnedPalettes: Record<string, string[]>
  /** highlighter: a roughly straight stroke becomes a perfectly straight line when you lift */
  highlighterStraight: boolean
  /** Stabilization 0…1 (iPad editor's pen settings): steadies the line while writing */
  stabilization?: number
  /** the pen type the single Pen button uses */
  penType: PenType
  /** what the single Select button does: box (marquee) or freehand lasso */
  selectMode: 'box' | 'lasso'
  eraser: { mode: 'stroke' | 'partial'; size: number }
  /** laser pointer: trail fades as you go, or stays while you keep using the Pencil */
  laser: { mode: 'fade' | 'stay' }
  shape: { kind: ShapeKind; stroke: string; fill: string; strokeWidth: number; /** rectangle corners */ radius: number }
  text: { variant: TextVariant; color: string; fontSize: number; font: FontKey }
}

/** the notebook's bars as they come: tabs in the Paper colours in turn, the top bar in the theme's dark colour, the
 *  toolbar in the theme's own, icons dark or light by themselves */
export const PAPER_BARS = { toolbarColor: 'theme', toolbarInk: '', headerColor: 'theme:pDark', headerInk: '', tabMode: 'paper', barItems: {}, barStyle: 'paper' } satisfies Partial<ToolOptions>
/** never chosen here (Clear is kept as 'auto'), in Samut's Paper theme */
function barsOf(p: Partial<ToolOptions>): Partial<ToolOptions> {
  const chosen = p.barStyle || p.toolbarColor || p.toolbarInk || p.headerColor || p.headerInk || p.tabMode || Object.keys(p.barItems ?? {}).length
  const style = typeof document === 'undefined' ? undefined : document.documentElement?.dataset?.uiStyle
  return chosen || (style && style !== 'paper') ? p : { ...p, ...PAPER_BARS }
}

export const DEFAULT_TOOL_OPTIONS: ToolOptions = {
  ink: {
    fountain: { color: '#1d1d1f', size: 3, sizes: [2, 3, 5] },
    pen: { color: '#1d1d1f', size: 3, sizes: [2, 3, 5] },
    ballpoint: { color: '#0a3d91', size: 2.2, sizes: [1.5, 2.2, 3.2] },
    brush: { color: '#1d1d1f', size: 7, sizes: [4, 7, 12] },
    pencil: { color: '#3a3a3c', size: 2.2, sizes: [1.5, 2.2, 3.5] },
    highlighter: { color: '#ffcc00', size: 16, sizes: [10, 16, 24] },
  },
  palettes: {
    ink: ['#1d1d1f', '#ff3b30', '#0a84ff', '#34c759', '#bf5af2', '#ff9500'],
    highlighter: ['#ffcc00', '#34c759', '#5ac8fa', '#ff6482', '#bf5af2', '#ff9500'],
  },
  paletteSets: {
    ink: [{ id: 'default', name: 'My palette', colors: ['#1d1d1f', '#ff3b30', '#0a84ff', '#34c759', '#bf5af2', '#ff9500'] }],
    highlighter: [{ id: 'default', name: 'My palette', colors: ['#ffcc00', '#34c759', '#5ac8fa', '#ff6482', '#bf5af2', '#ff9500'] }],
  },
  activeSet: { ink: 'default', highlighter: 'default' },
  recentColors: [],
  presetColors: [],
  pinnedPalettes: {},
  highlighterStraight: true,
  penType: 'fountain',
  selectMode: 'box',
  eraser: { mode: 'stroke', size: 14 },
  laser: { mode: 'fade' },
  shape: { kind: 'rect', stroke: '#1d1d1f', fill: '', strokeWidth: 2, radius: 6 },
  text: { variant: 'text', color: '#1d1d1f', fontSize: 20, font: 'sans' },
}

export type SaveStatus = 'saved' | 'saving' | 'unsaved' | 'error'

/** One undoable step: the state of each touched object before and after. */
interface HistoryEntry {
  before: Map<string, CanvasObject | null>
  after: Map<string, CanvasObject | null>
  /** an action outside the canvas (e.g. removing a page) that undo / redo can also reverse */
  custom?: CustomStep
}
export interface CustomStep {
  undo: () => void | Promise<void>
  redo: () => void | Promise<void>
}

export interface EditorState {
  objects: Record<string, CanvasObject>
  loaded: boolean
  selection: string[]
  tool: Tool
  toolOptions: ToolOptions
  editingTextId: string | null
  undoStack: HistoryEntry[]
  redoStack: HistoryEntry[]
  saveStatus: SaveStatus
  saveError: string | null
  /** Connector tool: first endpoint chosen */
  connectFrom: string | null
  /** the area last circled with the lasso / box (world coords, flat x,y polygon) — for Screenshot */
  captureArea: number[] | null
}

export interface EditorActions {
  load: (ownerIds: string[]) => Promise<void>
  /** another device changed these objects (already saved in the database): show them now */
  applyRemote: (changed: CanvasObject[], deletedIds: string[]) => void
  /** add an outside action (like removing a page) to undo / redo */
  pushCustom: (step: CustomStep) => void
  /** reverse that action now (e.g. from a notification) and take it off the undo list */
  undoCustom: (step: CustomStep) => void
  setTool: (t: Tool) => void
  setToolOptions: (fn: (o: ToolOptions) => ToolOptions) => void
  select: (ids: string[]) => void
  setCaptureArea: (poly: number[] | null) => void
  /** Apply final states for a set of objects as one undoable step (null = delete). */
  commit: (after: Array<CanvasObject | { id: string; delete: true }>) => void
  /** Live (non-history) updates during a gesture. Call beginGesture first. */
  beginGesture: () => void
  live: (after: Array<CanvasObject | { id: string; delete: true }>) => void
  endGesture: () => void
  cancelGesture: () => void
  undo: () => void
  redo: () => void
  flush: () => Promise<void>
  setEditingText: (id: string | null) => void
  setConnectFrom: (id: string | null) => void
  nextZ: (ownerId: string) => number
}

export type EditorStore = StoreApi<EditorState & EditorActions>

const HISTORY_LIMIT = 200
const SAVE_DELAY = 450

export function createEditorStore(onSaved?: () => void): EditorStore {
  /** the pages/boards this editor shows (remote changes for others are ignored) */
  let loadedOwners = new Set<string>()
  // Pending persistence work, keyed by object id.
  const dirty = new Set<string>()
  let saveTimer: ReturnType<typeof setTimeout> | undefined
  let unhookLeave: (() => void) | null = null
  let saving: Promise<void> | null = null
  let gestureBefore: Map<string, CanvasObject | null> | null = null

  const store = createStore<EditorState & EditorActions>()((set, get) => {
    const scheduleSave = () => {
      set({ saveStatus: 'unsaved' })
      if (saveTimer) clearTimeout(saveTimer)
      saveTimer = setTimeout(() => void flush(), SAVE_DELAY)
      // leaving Orbit before the timer: saved at once (a backgrounded app's timers don't run)
      unhookLeave ??= saveOnLeave(() => {
        unhookLeave = null
        void flush()
      })
    }

    const flush = async (): Promise<void> => {
      if (saveTimer) clearTimeout(saveTimer)
      saveTimer = undefined
      unhookLeave?.()
      unhookLeave = null
      if (saving) await saving
      if (!dirty.size) return
      const ids = [...dirty]
      dirty.clear()
      const objs = get().objects
      const puts = ids.map((id) => objs[id]).filter(Boolean) as CanvasObject[]
      const dels = ids.filter((id) => !objs[id])
      set({ saveStatus: 'saving' })
      saving = (async () => {
        try {
          await db.transaction('rw', db.canvasObjects, async () => {
            if (puts.length) await db.canvasObjects.bulkPut(puts)
            if (dels.length) await db.canvasObjects.bulkDelete(dels)
          })
          set({ saveStatus: dirty.size ? 'unsaved' : 'saved', saveError: null })
          onSaved?.()
        } catch (e) {
          // Keep the work queued so nothing is silently discarded; retry shortly.
          ids.forEach((id) => dirty.add(id))
          set({ saveStatus: 'error', saveError: e instanceof Error ? e.message : String(e) })
          saveTimer = setTimeout(() => void flush(), 4000)
          unhookLeave ??= saveOnLeave(() => {
            unhookLeave = null
            void flush()
          })
        } finally {
          saving = null
        }
      })()
      await saving
      if (dirty.size && !saveTimer) await flush()
    }

    const apply = (after: Array<CanvasObject | { id: string; delete: true }>) => {
      const objects = { ...get().objects }
      const before = new Map<string, CanvasObject | null>()
      const afterMap = new Map<string, CanvasObject | null>()
      const now = nowIso()
      for (const a of after) {
        before.set(a.id, objects[a.id] ?? null)
        if ('delete' in a) {
          delete objects[a.id]
          afterMap.set(a.id, null)
        } else {
          const o = { ...a, updatedAt: now } as CanvasObject
          objects[a.id] = o
          afterMap.set(a.id, o)
        }
        dirty.add(a.id)
      }
      const selection = get().selection.filter((id) => objects[id])
      set({ objects, selection })
      scheduleSave()
      return { before, after: afterMap }
    }

    const restore = (m: Map<string, CanvasObject | null>) => {
      const objects = { ...get().objects }
      for (const [id, o] of m) {
        if (o) objects[id] = o
        else delete objects[id]
        dirty.add(id)
      }
      set({ objects, selection: get().selection.filter((id) => objects[id]), editingTextId: null })
      scheduleSave()
    }

    const pushHistory = (e: HistoryEntry) => {
      // Drop no-op entries
      let changed = false
      for (const [id, b] of e.before) if (b !== e.after.get(id)) changed = true
      if (!changed) return
      const undoStack = [...get().undoStack, e].slice(-HISTORY_LIMIT)
      set({ undoStack, redoStack: [] })
    }

    const toolOptions = loadToolOptions()
    return {
      objects: {},
      loaded: false,
      selection: [],
      // open with the tool you used last (not always the fountain pen)
      tool: loadLastTool() ?? toolOptions.penType,
      toolOptions,
      editingTextId: null,
      undoStack: [],
      redoStack: [],
      saveStatus: 'saved',
      saveError: null,
      connectFrom: null,
      captureArea: null,

      load: async (ownerIds) => {
        loadedOwners = new Set(ownerIds)
        // Never drop pending edits when the set of surfaces changes (e.g. a page was added).
        await flush()
        const list = ownerIds.length ? await db.canvasObjects.where('ownerId').anyOf(ownerIds).toArray() : []
        const objects: Record<string, CanvasObject> = {}
        for (const o of list) objects[o.id] = o
        // pages added / removed in the same document keep the undo history (so a removed page can come back)
        const keep = get().loaded
        set({ objects, loaded: true, selection: [], ...(keep ? {} : { undoStack: [], redoStack: [] }) })
      },

      applyRemote: (changed, deletedIds) => {
        const cur = get().objects
        let objects: Record<string, CanvasObject> | null = null
        for (const o of changed) {
          // only this editor's pages, and never over an edit of ours that hasn't been saved yet
          if (!loadedOwners.has(o.ownerId) || dirty.has(o.id)) continue
          if (cur[o.id] && cur[o.id].updatedAt === o.updatedAt) continue
          objects ??= { ...cur }
          objects[o.id] = o
        }
        for (const id of deletedIds) {
          if (!cur[id] || dirty.has(id)) continue
          objects ??= { ...cur }
          delete objects[id]
        }
        if (!objects) return
        const live = objects
        set({ objects: live, selection: get().selection.filter((id) => live[id]) })
      },

      pushCustom: (step) => {
        const e: HistoryEntry = { before: new Map(), after: new Map(), custom: step }
        set({ undoStack: [...get().undoStack, e].slice(-HISTORY_LIMIT), redoStack: [] })
      },
      undoCustom: (step) => {
        const e = get().undoStack.find((x) => x.custom === step)
        if (!e) return
        void step.undo()
        set({ undoStack: get().undoStack.filter((x) => x !== e), redoStack: [...get().redoStack, e] })
      },

      setTool: (tool) => {
        saveLastTool(tool)
        set({ tool, connectFrom: null, editingTextId: null, captureArea: null, selection: tool === 'select' ? get().selection : [] })
        if ((tool === 'fountain' || tool === 'ballpoint' || tool === 'brush') && get().toolOptions.penType !== tool) get().setToolOptions((o) => ({ ...o, penType: tool }))
      },
      setToolOptions: (fn) => {
        const toolOptions = fn(get().toolOptions)
        set({ toolOptions })
        try {
          localStorage.setItem('orbit-tool-options', JSON.stringify(toolOptions))
        } catch {
          /* ignore */
        }
      },
      select: (ids) => set({ selection: ids, captureArea: null }),
      setCaptureArea: (captureArea) => set({ captureArea }),

      commit: (after) => {
        if (!after.length) return
        if (get().captureArea) set({ captureArea: null }) // things moved: the circled area no longer matches
        const e = apply(after)
        pushHistory(e)
      },

      beginGesture: () => {
        gestureBefore = new Map()
      },
      live: (after) => {
        const objects = { ...get().objects }
        for (const a of after) {
          if (gestureBefore && !gestureBefore.has(a.id)) gestureBefore.set(a.id, objects[a.id] ?? null)
          if ('delete' in a) delete objects[a.id]
          else objects[a.id] = { ...a, updatedAt: nowIso() } as CanvasObject
          dirty.add(a.id)
        }
        set({ objects })
      },
      endGesture: () => {
        if (!gestureBefore) return
        const before = gestureBefore
        gestureBefore = null
        const objs = get().objects
        const after = new Map<string, CanvasObject | null>()
        for (const id of before.keys()) after.set(id, objs[id] ?? null)
        pushHistory({ before, after })
        set({ selection: get().selection.filter((id) => objs[id]) })
        scheduleSave()
      },
      cancelGesture: () => {
        if (!gestureBefore) return
        restore(gestureBefore)
        gestureBefore = null
      },

      undo: () => {
        const u = get().undoStack
        const e = u[u.length - 1]
        if (!e) return
        if (e.custom) void e.custom.undo()
        else restore(e.before)
        set({ undoStack: u.slice(0, -1), redoStack: [...get().redoStack, e] })
      },
      redo: () => {
        const r = get().redoStack
        const e = r[r.length - 1]
        if (!e) return
        if (e.custom) void e.custom.redo()
        else restore(e.after)
        set({ redoStack: r.slice(0, -1), undoStack: [...get().undoStack, e] })
      },

      flush,
      setEditingText: (id) => set({ editingTextId: id }),
      setConnectFrom: (id) => set({ connectFrom: id }),
      nextZ: (ownerId) => {
        let z = 0
        for (const o of Object.values(get().objects)) if (o.ownerId === ownerId && o.z > z) z = o.z
        return z + 1
      },
    }
  })
  return store
}

const LAST_TOOL = 'orbit-last-tool'
/** tools worth reopening with (one-off tools like the laser or connector aren't remembered) */
const REMEMBERED: Tool[] = ['pen', 'fountain', 'ballpoint', 'brush', 'pencil', 'highlighter', 'eraser', 'select', 'lasso', 'hand', 'text', 'shape']
function loadLastTool(): Tool | null {
  try {
    const t = localStorage.getItem(LAST_TOOL) as Tool | null
    return t && REMEMBERED.includes(t) ? t : null
  } catch {
    return null
  }
}
function saveLastTool(t: Tool) {
  if (!REMEMBERED.includes(t)) return
  try {
    localStorage.setItem(LAST_TOOL, t)
  } catch {
    /* ignore */
  }
}

export function loadToolOptions(): ToolOptions {
  try {
    const raw = localStorage.getItem('orbit-tool-options')
    if (raw) {
      const p = barsOf(JSON.parse(raw) as Partial<ToolOptions>)
      const ink = { ...DEFAULT_TOOL_OPTIONS.ink }
      for (const k of Object.keys(ink) as Array<keyof typeof ink>) {
        const saved = p.ink?.[k] as Partial<InkOptions> | undefined
        if (saved) ink[k] = { ...ink[k], ...saved, sizes: (saved.sizes?.length === 3 ? saved.sizes : ink[k].sizes) as [number, number, number] }
      }
      const palettes = { ...DEFAULT_TOOL_OPTIONS.palettes, ...p.palettes }
      // older saves had one palette per tool: it becomes the first saved set
      const sets = (k: 'ink' | 'highlighter') => {
        const saved = p.paletteSets?.[k]
        return saved?.length ? saved : [{ id: 'default', name: 'My palette', colors: palettes[k] }]
      }
      const paletteSets = { ink: sets('ink'), highlighter: sets('highlighter') }
      const active = (k: 'ink' | 'highlighter') => {
        const id = p.activeSet?.[k]
        return id && paletteSets[k].some((x) => x.id === id) ? id : paletteSets[k][0].id
      }
      return {
        ink,
        palettes,
        paletteSets,
        activeSet: { ink: active('ink'), highlighter: active('highlighter') },
        recentColors: Array.isArray(p.recentColors) ? p.recentColors : [],
        presetColors: Array.isArray(p.presetColors) ? p.presetColors : [],
        // each pen keeps its own top three (pen ≠ highlighter); older saves were one list, for the pens
        pinnedPalettes: Array.isArray(p.pinnedPalettes) ? { ink: p.pinnedPalettes } : p.pinnedPalettes && typeof p.pinnedPalettes === 'object' ? p.pinnedPalettes : {},
        highlighterStraight: p.highlighterStraight ?? true,
        toolbarColor: typeof p.toolbarColor === 'string' ? p.toolbarColor : '',
        toolbarInk: typeof p.toolbarInk === 'string' ? p.toolbarInk : '',
        headerColor: typeof p.headerColor === 'string' ? p.headerColor : '',
        headerInk: typeof p.headerInk === 'string' ? p.headerInk : '',
        barItems: p.barItems && typeof p.barItems === 'object' ? p.barItems : {},
        tabMode: p.tabMode === 'paper' || p.tabMode === 'one' ? p.tabMode : '',
        barStyle: typeof p.barStyle === 'string' ? p.barStyle : '',
        stabilization: typeof p.stabilization === 'number' ? p.stabilization : 0,
        penType: p.penType ?? DEFAULT_TOOL_OPTIONS.penType,
        selectMode: p.selectMode ?? DEFAULT_TOOL_OPTIONS.selectMode,
        eraser: { ...DEFAULT_TOOL_OPTIONS.eraser, ...p.eraser },
        laser: { ...DEFAULT_TOOL_OPTIONS.laser, ...p.laser },
        shape: { ...DEFAULT_TOOL_OPTIONS.shape, ...p.shape },
        text: { ...DEFAULT_TOOL_OPTIONS.text, ...p.text },
      }
    }
  } catch {
    /* ignore */
  }
  return { ...DEFAULT_TOOL_OPTIONS, ...barsOf({}) }
}

/** Create a new object record with defaults. */
export function makeObject<T extends CanvasObject['type']>(
  type: T,
  ownerId: string,
  z: number,
  geom: { x: number; y: number; width: number; height: number; rotation?: number },
  data: Extract<CanvasObject, { type: T }>['data'],
): Extract<CanvasObject, { type: T }> {
  const now = nowIso()
  return {
    id: newId(),
    ownerId,
    type,
    rotation: 0,
    z,
    locked: false,
    ...geom,
    data,
    createdAt: now,
    updatedAt: now,
  } as unknown as Extract<CanvasObject, { type: T }>
}
