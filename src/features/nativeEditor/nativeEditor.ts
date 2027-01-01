/* The iPad app's native document editor (beta).
 * Writing, scrolling and zooming run natively at the display's full rate (120 Hz on ProMotion),
 * with Orbit's own pens ported to Swift (native/orbit-ink — tested against src/canvas/ink.ts).
 * This file hands a document to it and stores what comes back, exactly like the classic editor
 * would (same objects in db.canvasObjects), so sync, Android and the web see the changes. */
import { walkCommand, walkEditorOpened } from '../walk/bridge'
import { boardDoc, boardSize } from '../../db/boardDoc'
import { setTranscribeLang, transcribe, transcribeLang } from '../recording/transcribe'
import { db } from '../../db/db'
import type { Board, CanvasObject, InkTool, OrbitDocument, DocLayer } from '../../db/types'
import { OrbitNative, WEB_ORIGIN, isAndroidApp, isIosApp, trail } from '../../native'
import { copyPictureToNative, ensureCopied } from '../../pdf/nativePdf'
import { pageFields, pageFileId, pageLinks, pdfChapters, type PdfChapter } from '../../pdf/pdf'
import { loadToolOptions } from '../../canvas/store'
import { useOpenDocs } from '../docs/openDocs'
import { addManyToDocument, useIncoming } from '../share/incoming'
import { pushAll } from '../../lib/arr'
import { videoTimes } from '../study/YouTubePlayer'
import { uniqueDocTitle } from '../../db/uniqueTitle'
import { NATIVE_TYPES, canvasData, renderSnapshots } from './snapshots'
import { canvasToBytes, exportDocumentPdf, renderPageImage } from '../../pdf/export'
import { tapeLabel, type TapeMode } from '../../pdf/tapes'
import { paperSize } from '../../pdf/pageSizes'
import { useToolbarSide } from '../../canvas/toolbarPosition'
import { copyPages, pageClipboard, preparePaste } from '../../pdf/pageClipboard'
import { addToMyStickers, builtinFile } from '../stickers/StickerPanel'
import { PACKS, stickerPng } from '../stickers/packs'
import type { NativeRequest } from './NativePicker'
import { usePlayback, useRecorder, deleteRecording } from '../recording/recorder'
import { getSettings, updateSettings, setTaskDone, createTask, createProject } from '../../db/repo'
import { useFocus, MODE_LABEL } from '../../stores/focus'
import { nativeFocusAction, type NativeFocusCommand } from '../nativeShell/nativeFocus'
import { elapsed, remaining } from '../../lib/timer'
import { activeLayers, onAmbienceChange } from '../cafe/ambience'
import { knownPet, petFrames } from './petArt'
import { toolIconPngs } from './iconPng'
import { useNativeEditorOpen } from './openState'
import { bringFile, isHere } from '../../sync/bring'
import { importingNow } from './importState'
import { storeImage } from '../../lib/files'
import { makeObject } from '../../canvas/store'
import { toDateKey } from '../../lib/util'
import { pageText, searchPdf } from '../../pdf/search'
import type { RemoteCanvas } from '../../sync/engine'
import { newId, nowIso } from '../../lib/util'
import type { DocPage } from '../../db/types'
import { measureTextHeight } from '../../canvas/text'

/** test hook (development builds): pretend to be the iPad's native editor */
export interface NativeEditorMock {
  open: (
    config: NativeEditorConfig,
    save: (json: string) => void,
    close: (r: { reason: string; pageId?: string; tools?: Record<string, unknown> }) => void,
    request: (json: string) => void,
  ) => void
  snapshots?: (json: string) => void
  /** test hook: send a command as the native editor would (record, play…) */
  command?: (json: string) => void
  /** the native editor comes back after a picker, with the new items */
  resume?: (json: string) => void
}
export { nativeEditorAvailable, nativeEditorEnabled, setNativeEditorEnabled, nativeEditorCanOpen } from './flags'
import { mock } from './flags'

export interface NativeEditorConfig {
  /** the notebook's layers above the first (Layers panel) */
  layers?: DocLayer[]
  docId: string
  title: string
  /** the notebook's file is still coming in */
  importing?: import('./importState').ImportState
  paper: string
  startPageId?: string
  pages: Array<{ id: string; width: number; height: number; kind: 'pdf' | 'template'; template?: string; fileId?: string; index?: number; from?: { fileId: string; index: number }; flagged?: boolean; owner?: string }>
  invert?: boolean
  /** Settings: how fingers behave, and the toolbar's tools in order */
  inputMode?: string
  /** Settings → Pressure sensitivity / Snap to grid */
  pressure?: boolean
  snapToGrid?: boolean
  /** throw away the copy kept ready: everything is read anew */
  fresh?: boolean
  toolbar?: string[]
  theme?: { accent: string; dark: boolean; palette?: Record<string, string> }
  /** pages on the page clipboard (copy pages → paste into any document) */
  pageClip?: number
  /** where the toolbar sits on this device (shared with the web editor) */
  toolbarSide?: string
  pets?: string[]
  customIcons?: Record<string, string>
  openDocs?: Array<{ id: string; title: string; color?: string }>
  objects: CanvasObject[]
  tools: Record<string, unknown>
  /** a whiteboard: one big canvas whose items belong to the board */
  board?: boolean
}

/**
 * Whiteboards in the native editor: one big canvas (its single page has id '' and its items belong to the board).
 * The canvas is as big as what's on it plus room to grow, and grows while you work near its edge.
 */
const boards = new Map<string, Board>()
/** items left or above the canvas (the web board has no edge): everything moves right/down once, together */
export async function boardIntoView(boardId: string): Promise<CanvasObject[]> {
  const objs = (await db.canvasObjects.where('ownerId').equals(boardId).toArray()) as CanvasObject[]
  const minX = Math.min(...objs.map((o) => o.x), Infinity), minY = Math.min(...objs.map((o) => o.y), Infinity)
  const dx = minX < 120 ? Math.ceil(120 - minX) : 0, dy = minY < 120 ? Math.ceil(120 - minY) : 0
  if (!dx && !dy) return objs
  const now = nowIso()
  const moved = objs.map((o) => ({ ...o, x: o.x + dx, y: o.y + dy, updatedAt: now }))
  await db.canvasObjects.bulkPut(moved)
  return moved
}

function configPages(doc: OrbitDocument): NativeEditorConfig['pages'] {
  const b = boards.get(doc.id)
  if (b) return [{ id: '', width: doc.pages[0].width, height: doc.pages[0].height, kind: 'template', template: doc.pages[0].source.kind === 'template' ? doc.pages[0].source.template : 'blank', owner: b.id }]
  return doc.pages.map((p) =>
    p.source.kind === 'pdf'
      ? { id: p.id, width: p.width, height: p.height, kind: 'pdf' as const, fileId: p.source.fileId ?? doc.fileId, index: p.source.index, ...(p.source.from ? { from: p.source.from } : {}) }
      : { id: p.id, width: p.width, height: p.height, kind: 'template' as const, template: p.source.template, flagged: !!p.flagged },
  ).map((x, i) => ({ ...x, flagged: !!doc.pages[i].flagged }))
}

async function openLibrary() {
  const [docs, folders] = await Promise.all([db.documents.toArray(), db.folders.toArray()])
  return {
    folders: folders.map((f) => ({ id: f.id, name: f.name, color: f.color ?? '', parentId: f.parentId ?? '' })),
    docs: docs.map((d) => ({ id: d.id, title: d.title, folderId: d.folderId ?? '', updatedAt: d.updatedAt })),
  }
}

/** Android: the Text panel's "My handwriting" (the iPad's editor gets the same list with the shell's state) */
export async function handwritingList() {
  const { summary } = await import('../handwriting/store')
  return (await db.handwritings.orderBy('updatedAt').reverse().toArray()).map((h) => {
    const s = summary(h)
    return { id: s.id, name: s.name, learned: s.learned, isDefault: s.isDefault }
  })
}

async function buildConfig(doc: OrbitDocument, startPageId?: string): Promise<NativeEditorConfig> {
  const pages = configPages(doc)
  const settings = await getSettings()
  // the device needs its own copy of each PDF (once per file)
  const files = [...new Set(pages.map((p) => p.fileId).filter(Boolean) as string[])]
  if (!mock()) await Promise.all(files.map((f) => ensureCopied(f, true)))
  const board = boards.has(doc.id)
  const objects = (await (board ? db.canvasObjects.where('ownerId').equals(doc.id) : db.canvasObjects.where('ownerId').startsWith(`${doc.id}:`)).toArray()) as CanvasObject[]
  const o = loadToolOptions()
  let tool = 'fountain'
  try {
    tool = localStorage.getItem('orbit-last-tool') || o.penType
  } catch {
    /* ignore */
  }
  const colors = (k: 'ink' | 'highlighter') => o.paletteSets[k].find((s) => s.id === o.activeSet[k])?.colors ?? o.palettes[k]
  // the theme's colours, for bars coloured "theme:<name>" in Settings › Toolbar (they follow theme changes)
  const tk = (await import('../nativeShell/nativeShell')).themeTokens()
  const palette = { accent: tk.accent, accentText: tk.accentText, bg: tk.bg, panel: tk.panel, text: tk.text, pDark: tk.paperSet.dark, pMid: tk.paperSet.mid, pLight: tk.paperSet.light, pSand: tk.paperSet.sand }
  return {
    docId: doc.id,
    title: doc.title,
    // its file is still coming in: said over the blank page
    importing: importingNow(doc.id),
    paper: doc.paper,
    layers: doc.layers ?? [],
    invert: !!doc.invert,
    // the Open tab: documents you have open, in your order
    pageClip: pageClipboard()?.pages.length ?? 0,
    toolbarSide: useToolbarSide.getState().side,
    // desk pets (Cute mode) walk over the native editor too
    pets: (settings.pets ?? []).filter(knownPet),
    customIcons: await cachedIcons(settings.customIcons),
    // (with each notebook's folder colour, for the dot on its tab)
    openDocs: await Promise.all(
      useOpenDocs.getState().ids.map(async (id) => {
        const d = await db.documents.get(id)
        const f = d?.folderId ? await db.folders.get(d.folderId) : undefined
        return { id, title: d?.title ?? '', color: f?.color ?? '' }
      }),
    ).then((l) => l.filter((d) => d.title)),
    // Android: the Open tab's folders and notebooks (the iPad's editor gets them from its own library pages)
    ...(isAndroidApp ? // (a list that can't be read never keeps the notebook from opening)
      { library: await openLibrary().catch(() => ({ folders: [], docs: [] })), handwritings: await handwritingList().catch(() => []) } : {}),
    inputMode: settings.inputMode,
    pressure: settings.pressure,
    snapToGrid: settings.snapToGrid,
    toolbar: settings.toolbar,
    startPageId: board ? '' : (startPageId ?? doc.lastPageId),
    pages,
    objects,
    board,
    tools: {
      tool,
      penType: o.penType,
      ink: o.ink,
      inkPalette: colors('ink'),
      highlighterPalette: colors('highlighter'),
      eraser: o.eraser,
      highlighterStraight: o.highlighterStraight,
      text: o.text,
      shape: o.shape,
      // everything else the classic toolbar keeps: palette sets, custom colours, laser…
      options: { ...nativeOptions(), ...o },
    },
    theme: {
      accent: getComputedStyle(document.documentElement).getPropertyValue('--accent').trim() || '#ff5fa2',
      dark: document.documentElement.classList.contains('dark') || matchMedia('(prefers-color-scheme: dark)').matches,
      palette,
    },
  }
}

/** store what the native editor changed (it sends small batches while you write); returns the stored items */
export async function applyNativeSave(json: string): Promise<CanvasObject[]> {
  const { put, del } = JSON.parse(json) as { put: CanvasObject[]; del: string[] }
  // a resized text box gets the height its text needs, like in the classic editor
  for (const o of put) if (o.type === 'text') o.height = measureTextHeight(o.data, o.width)
  const owners = put.map((o) => o.ownerId)
  await db.transaction('rw', db.canvasObjects, async () => {
    if (put.length) await db.canvasObjects.bulkPut(put)
    if (del.length) {
      // (erasing changes the notebook too: without this, one only erased in was never backed up again)
      for (const o of await db.canvasObjects.bulkGet(del)) if (o) owners.push(o.ownerId)
      await db.canvasObjects.bulkDelete(del)
    }
  })
  // writing in a notebook counts as changing it (Notebooks lists the latest change first) — at most every 10 s
  const now = Date.now()
  for (const id of new Set(owners.map((o) => o.split(':')[0]))) {
    if (now - (touched.get(id) ?? 0) < 10_000) continue
    touched.set(id, now)
    void db.documents.update(id, { updatedAt: nowIso() })
    if (boards.has(id)) void db.boards.update(id, { updatedAt: nowIso() })
  }
  return put
}
const touched = new Map<string, number>()


/** choices only the iPad's toolbar has: how many tools show, the example palettes you hid, where the small toolbar sits */
const NATIVE_OPTIONS = 'orbit-native-tool-options'
const NATIVE_KEYS = ['toolbarVisibleTools', 'hiddenExamples', 'miniPos']
function nativeOptions(): Record<string, unknown> {
  try {
    return JSON.parse(localStorage.getItem(NATIVE_OPTIONS) || '{}') as Record<string, unknown>
  } catch {
    return {}
  }
}

/** remember the pens and colours chosen in the native editor for both editors */
function saveTools(tools: Record<string, unknown> | undefined) {
  if (!tools) return
  try {
    const o = loadToolOptions()
    const ink = { ...o.ink }
    const got = (tools.ink ?? {}) as Record<string, { color?: string; size?: number }>
    for (const k of Object.keys(ink) as InkTool[]) if (got[k]) ink[k] = { ...ink[k], ...got[k] }
    const eraser = { ...o.eraser, ...((tools.eraser ?? {}) as object) }
    const penType = (tools.penType as typeof o.penType) || o.penType
    // the native toolbar edits the same options (palettes, sets, custom colours, sizes…)
    const full = (tools.options ?? {}) as Partial<typeof o>
    Object.assign(o, {
      ...(full.palettes ? { palettes: full.palettes } : {}),
      ...(full.paletteSets ? { paletteSets: full.paletteSets } : {}),
      ...(full.activeSet ? { activeSet: full.activeSet } : {}),
      ...(full.recentColors ? { recentColors: full.recentColors } : {}),
      ...(full.presetColors ? { presetColors: full.presetColors } : {}),
      ...(full.pinnedPalettes ? { pinnedPalettes: full.pinnedPalettes } : {}),
      ...(full.laser ? { laser: full.laser } : {}),
      ...(full.highlighterStraight !== undefined ? { highlighterStraight: full.highlighterStraight } : {}),
      // Stabilization (pen settings in the native editor)
      ...(full.stabilization !== undefined ? { stabilization: full.stabilization } : {}),
    })
    for (const k of Object.keys(ink) as InkTool[]) {
      const sizes = (got[k] as { sizes?: number[] } | undefined)?.sizes
      if (sizes?.length === 3) ink[k] = { ...ink[k], sizes: sizes as [number, number, number] }
    }
    const text = { ...o.text, ...((tools.text ?? {}) as object) }
    const shape = { ...o.shape, ...((tools.shape ?? {}) as object) }
    localStorage.setItem('orbit-tool-options', JSON.stringify({ ...o, ink, eraser, penType, text, shape }))
    const own = Object.fromEntries(NATIVE_KEYS.filter((k) => k in full).map((k) => [k, (full as Record<string, unknown>)[k]]))
    localStorage.setItem(NATIVE_OPTIONS, JSON.stringify({ ...nativeOptions(), ...own }))
    const t = tools.tool as string | undefined
    if (t) localStorage.setItem('orbit-last-tool', t === 'lasso' ? 'lasso' : t)
  } catch {
    /* ignore */
  }
}

/** the same, with the toolbar's items and the Pencil / finger mode */
async function keepTools(tools: Record<string, unknown> | undefined) {
  if (!tools) return
  saveTools(tools)
  const t = tools as { toolbar?: string[]; inputMode?: string }
  const now = await getSettings()
  const change = {
    ...(t.toolbar && JSON.stringify(t.toolbar) !== JSON.stringify(now.toolbar) ? { toolbar: t.toolbar as never } : {}),
    ...(t.inputMode && t.inputMode !== now.inputMode ? { inputMode: t.inputMode as never } : {}),
  }
  if (Object.keys(change).length) await updateSettings(change)
}

/** pages removed since Orbit started, by their undo step (kept past closing: the notebook kept ready on the iPad still
 *  has its Undo, which used to find nothing here) */
const removedPages = new Map<string, { removed: Array<{ pg: DocPage; i: number }>; objs: CanvasObject[] }>()

let opening = false
/** notebooks open in the native editor in this window (backups wait for none) */
let openCount = 0
void import('../backup/folderBackup').then((m) => m.setEditorOpenCheck(() => openCount > 0))
let searchRun = 0

/** custom toolbar icons drawn once (not again for every notebook opened) */
let iconCache: { key: string; pngs: Promise<Record<string, string>> } | undefined
function cachedIcons(icons: Parameters<typeof toolIconPngs>[0]) {
  const key = JSON.stringify(icons ?? {})
  if (iconCache?.key !== key) iconCache = { key, pngs: toolIconPngs(icons) }
  return iconCache.pngs
}

/**
 * Notebooks kept ready in the native editor (the one you just left, one loaded ahead): when each was last
 * up to date there. Opening one sends only what changed since. Older than 30 minutes: everything again.
 */
const warmAt = new Map<string, number>()
/** notebooks whose kept-ready copy on the iPad must be thrown away when they open next */
const stale = new Set<string>()
/** a version was put back: the notebook is read anew (pages and items), not from the copy kept ready */
export function forgetWarm(docId: string) {
  warmAt.delete(docId)
  stale.add(docId)
}
const WARM_FRESH = 30 * 60_000
// ink from another device can be older than "since" (written offline, sent later): a notebook kept ready would
// never be told of it, so it gets everything again
if (typeof window !== 'undefined')
  window.addEventListener('orbit:remote-canvas', (ev) => {
    const { changed, deleted } = (ev as CustomEvent<RemoteCanvas>).detail
    for (const o of changed) warmAt.delete(o.ownerId.split(':')[0])
    if (deleted.length && !changed.length) warmAt.clear()
  })
/** notebooks opened, newest first (what to load ahead) */
const recentDocs: string[] = []

async function warmIds(): Promise<string[]> {
  if (mock()) return []
  return (await OrbitNative.editorWarm().catch(() => ({ ids: [] as string[] }))).ids ?? []
}

/** what changed since it was kept ready (and the ids still there, so removed items go too) */
async function deltaConfig(doc: OrbitDocument, startPageId: string | undefined, since: number) {
  const config = await buildConfig(doc, startPageId)
  // a little earlier than the stamp: a save that landed as it closed still comes along
  const after = new Date(since - 60_000).toISOString()
  const all = config.objects as CanvasObject[]
  return { ...config, objects: all.filter((o) => (o.updatedAt ?? '') > after), allIds: all.map((o) => o.id) }
}

/** load the next notebook you're likely to open, a moment after this one is up */
function prewarmNext(currentId: string, stillOpen: () => boolean) {
  if (mock()) return
  setTimeout(() => {
    void (async () => {
      if (!stillOpen()) return
      const warm = await warmIds()
      const next = [...recentDocs, ...useOpenDocs.getState().ids].find((id) => id !== currentId && !warm.includes(id))
      if (!next || !stillOpen()) return
      const d = await db.documents.get(next)
      if (!d || !stillOpen()) return
      // (only one that is all here: getting ready ahead of time is no reason to download another notebook's files)
      for (const p of configPages(d)) if (p.fileId && !(await isHere(p.fileId))) return
      const stamp = Date.now()
      const config = await buildConfig(d)
      if (!stillOpen()) return
      await OrbitNative.editorPrewarm({ config: JSON.stringify(config) })
      warmAt.set(next, stamp)
    })().catch(() => {})
  }, 2500)
}

/**
 * Open a document in the native editor. Resolves when it closes: "back" (to the library) or
 * "classic" (open the same page in the classic editor, for text, shapes, pictures…).
 */
export async function openNativeEditor(
  doc: OrbitDocument,
  startPageId?: string,
  /** show a web picker (photos, stickers, cards…) and resolve with the new items (stored here) */
  onRequest?: (req: NativeRequest) => Promise<CanvasObject[]>,
): Promise<{ reason: 'back' | 'classic' | 'open' | 'versions' | 'go'; pageId?: string; docId?: string; to?: string }> {
  // another one is still opening (a quick double tap, two windows): wait for it rather than the web editor
  for (let i = 0; opening && i < 240; i++) await new Promise((r) => setTimeout(r, 50))
  if (opening) return { reason: isIosApp ? 'back' : 'classic' }
  // a locked notebook: Face ID or the lock password first
  if (doc.locked && isIosApp) {
    const r = await OrbitNative.notebookUnlock({ id: doc.id, title: doc.title }).catch(() => ({ ok: false }))
    if (!r.ok) return { reason: 'back' }
  } else if (doc.locked && !(await (await import('../notebooks/lock')).unlockNotebook(doc.id, doc.title))) return { reason: 'back' }
  opening = true
  openCount++
  try {
    recentDocs.splice(0, recentDocs.length, doc.id, ...recentDocs.filter((id) => id !== doc.id).slice(0, 5))
    trail(`opening ${doc.pages.length}-page notebook`)
    // sync folders: this notebook's items from them first (at most 3 s, then it opens anyway)
    // (just made here: the folder can't have anything of it, and waiting for that kept a new notebook from opening)
    const isNew = Date.now() - Date.parse(doc.createdAt) < 120_000
    if (isNew) void import('../sync/folderSync').then((m) => m.setOpenNotebook(doc.id)).catch(() => {})
    const fromFolder = isNew ? 0 : await Promise.race([import('../sync/folderSync').then((m) => (m.setOpenNotebook(doc.id), m.syncNotebook(doc.id, false))).catch(() => 0), new Promise<number>((r) => setTimeout(() => r(0), 3000))])
    // changed from another device: the notebook kept ready here gets everything again
    if (fromFolder) warmAt.delete(doc.id)
    // kept ready in this window: only what changed since goes across
    const since = warmAt.get(doc.id)
    const warm = since && Date.now() - since < WARM_FRESH ? (await warmIds()).includes(doc.id) : false
    let config: NativeEditorConfig = warm ? await deltaConfig(doc, startPageId, since!) : await buildConfig(doc, startPageId)
    if (stale.delete(doc.id)) config = { ...config, fresh: true }
    // saves can arrive until the moment it closes; store them in order
    let chain = Promise.resolve()
    // items the native editor changed but doesn't draw itself (moved, resized, recoloured text, cards…) are redrawn
    let redraw = new Map<string, CanvasObject>()
    let redrawTimer: ReturnType<typeof setTimeout> | undefined
    // a save that fails (storage full, the database busy) is tried again — never dropped — and you're told
    let warned = false
    const store = async (json: string): Promise<CanvasObject[]> => {
      for (let attempt = 0; ; attempt++) {
        try {
          const stored = await applyNativeSave(json)
          if (warned) {
            warned = false
            send({ toast: 'Your writing is saved' })
          }
          return stored
        } catch (e) {
          console.error('[orbit] native editor save failed', e)
          if (!warned) {
            warned = true
            send({ toast: /quota/i.test(String((e as Error)?.name ?? e)) ? 'This device is out of space — Samut keeps trying to save your writing' : 'Samut couldn’t save your writing yet — trying again' })
          }
          await new Promise((r) => setTimeout(r, Math.min(30_000, 1000 * 2 ** Math.min(attempt, 5))))
        }
      }
    }
    const save = (json: string, seq?: number) => {
      chain = chain
        .then(() => store(json))
        .then((stored) => {
          // stored: the iPad no longer needs to keep this save on disk
          if (seq !== undefined) void OrbitNative.editorJournalAck({ seq }).catch(() => {})
          // our own saves aren't sent back as "remote" changes
          for (const o of stored) known.set(o.id, o.updatedAt)
          for (const id of (JSON.parse(json) as { del: string[] }).del) known.delete(id)
          // a whiteboard grows as you work near its edge
          if (boards.has(doc.id) && stored.length) {
            const p = doc.pages[0]
            const need = boardSize(stored)
            if (need.w > p.width || need.h > p.height) {
              p.width = Math.max(p.width, need.w)
              p.height = Math.max(p.height, need.h)
              send({ pages: configPages(doc) })
            }
          }
          const rich = stored.filter((o) => !NATIVE_TYPES.has(o.type))
          if (!rich.length) return
          rich.forEach((o) => redraw.set(o.id, o))
          clearTimeout(redrawTimer)
          redrawTimer = setTimeout(() => {
            const list = [...redraw.values()]
            redraw = new Map()
            void renderSnapshots(doc, list, (snaps) => send({ snaps }), { cancelled: () => closed }).catch(() => {})
          }, 150)
        })
        .catch((e) => console.error('[orbit] native editor save failed', e))
    }
    let closed = false
    let liveHand: import('../handwriting/live').LiveHand | undefined
    // pages added from outside (a file imported into this notebook): the open editor picks them up
    const onPages = (ev: Event) => {
      const d = (ev as CustomEvent<{ docId: string; focus?: string; title?: string; all?: boolean }>).detail
      if (closed || d?.docId !== doc.id) return
      if (d.title) send({ title: d.title })
      void (async () => {
        const cur = await db.documents.get(doc.id)
        if (!cur) return
        for (const f of new Set(configPages(cur).map((p) => p.fileId).filter(Boolean) as string[])) if (!mock()) await ensureCopied(f, true).catch(() => {})
        // with what's on them (a picture's page, an Orbit file's writing): they came up empty until much later
        const had = new Set(doc.pages.map((p) => p.id))
        const owners = cur.pages.filter((p) => !had.has(p.id)).map((p) => `${doc.id}:${p.id}`)
        const items = ((await db.canvasObjects.where('ownerId').anyOf(owners).toArray()) as CanvasObject[]).filter((o) => !known.has(o.id))
        for (const o of items) known.set(o.id, o.updatedAt)
        // (it was blank when it opened: now it has a file, a kind…)
        if (d.all) Object.assign(doc, cur)
        send({ pages: configPages(cur), allNew: !!d.all, focus: d.focus, objects: items.filter((o) => NATIVE_TYPES.has(o.type)) })
        const rich = items.filter((o) => !NATIVE_TYPES.has(o.type))
        if (rich.length) {
          send({ remote: { put: rich, del: [] } })
          void renderSnapshots(cur, rich, (snaps) => send({ snaps }), { cancelled: () => closed }).catch(() => {})
        }
        if (d.all) send({ importing: { done: true } })
      })()
    }
    window.addEventListener('orbit:doc-pages', onPages)
    // its file is still coming in: how far it is
    const onImporting = (ev: Event) => {
      if (closed || (ev as CustomEvent<{ docId: string }>).detail?.docId !== doc.id) return
      send({ importing: importingNow(doc.id) ?? { done: true } })
    }
    window.addEventListener('orbit:doc-importing', onImporting)
    const send = (payload: Record<string, unknown>) => {
      if (closed) return
      const json = JSON.stringify(payload)
      const m = mock()
      if (m) m.snapshots?.(json)
      else void OrbitNative.editorSnapshots({ json }).catch(() => {})
    }
    /** remove pages with their items — undoable from the native editor (its Undo, or the toast's Undo) */
    const removePages = async (ids: string[], token = newId()) => {
      const d0 = await db.documents.get(doc.id)
      if (!d0) return
      const owners = ids.map((id) => `${doc.id}:${id}`)
      if (!removedPages.has(token)) {
        const removed = d0.pages.map((pg, i) => ({ pg, i })).filter((x) => ids.includes(x.pg.id))
        const objs = (await db.canvasObjects.where('ownerId').anyOf(owners).toArray()) as CanvasObject[]
        removedPages.set(token, { removed, objs })
      }
      await db.transaction('rw', db.documents, db.canvasObjects, db.thumbs, async () => {
        await db.canvasObjects.where('ownerId').anyOf(owners).delete()
        await db.thumbs.bulkDelete(owners)
        const cur = await db.documents.get(doc.id)
        if (cur) await db.documents.update(doc.id, { pages: cur.pages.filter((x) => !ids.includes(x.id)), updatedAt: nowIso() })
      })
      const cur = await db.documents.get(doc.id)
      if (!cur) return
      const first = removedPages.get(token)!.removed[0]?.i ?? 0
      send({ pages: configPages(cur), focus: cur.pages[Math.min(first, cur.pages.length - 1)]?.id, removed: { token, count: ids.length } })
    }
    const sendSnapshots = () => {
      // tappable links of PDF planners: the iPad finds them itself with PDFKit when a page is tapped (opening
      // the whole PDF here a second time used a lot of memory); only the development stand-in gets them here
      if (mock() && !('allIds' in config)) void (async () => {
        const links: Record<string, Array<{ x: number; y: number; w: number; h: number; url?: string; pageId?: string }>> = {}
        for (const p of doc.pages) {
          if (closed) return
          const fileId = p.source.kind === 'pdf' ? pageFileId(doc, p) : undefined
          if (p.source.kind !== 'pdf' || !fileId) continue
          const found = await pageLinks(fileId, p.source.index).catch(() => [])
          const list = found.flatMap((l) => {
            const target = l.pageIndex !== undefined ? doc.pages.find((pg) => pg.source.kind === 'pdf' && pg.source.index === l.pageIndex && pageFileId(doc, pg) === fileId) : undefined
            if (!l.url && !target) return []
            return [{ x: l.x, y: l.y, w: l.width, h: l.height, ...(l.url ? { url: l.url } : {}), ...(target ? { pageId: target.id } : {}) }]
          })
          if (list.length) links[p.id] = list
        }
        if (Object.keys(links).length) send({ links })
      })().catch((e) => console.warn('[orbit] PDF links for the native editor failed', e))
      void renderSnapshots(doc, config.objects, (snaps) => send({ snaps }), { firstPageId: config.startPageId, cancelled: () => closed }).catch((e) =>
        console.warn('[orbit] item images for the native editor failed', e),
      )
    }
    // the native editor stepped aside for a picker: show it, store what was picked, hand it back
    const request = (json: string) => {
      void (async () => {
        let objs: CanvasObject[] = []
        try {
          const req = JSON.parse(json) as NativeRequest
          objs = (await onRequest?.(req)) ?? []
          if (objs.length) await db.canvasObjects.bulkPut(objs)
        } catch (e) {
          console.error('[orbit] native editor picker failed', e)
        }
        const out = JSON.stringify({ objects: objs })
        const m = mock()
        if (m) m.resume?.(out)
        else await OrbitNative.editorResume({ json: out }).catch(() => {})
        if (objs.length) void renderSnapshots(doc, objs, (snaps) => send({ snaps }), { cancelled: () => closed }).catch(() => {})
      })()
    }
    // voice recording while writing, and playback with the ink appearing in time (runs here; the
    // native editor shows the controls and fades ink written later than the playback position)
    const sendRecordings = async () => {
      const list = await db.recordings.where('ownerKey').equals(doc.id).toArray()
      send({ recordings: list.sort((a, b) => b.startedAt - a.startedAt).map((r) => ({ id: r.id, title: r.title, startedAt: r.startedAt, durationMs: r.durationMs, transcript: r.transcriptState ?? '' })) })
    }
    let playTimer: ReturnType<typeof setInterval> | undefined
    const sendPlayback = () => {
      const p = usePlayback.getState()
      send({ playback: p.rec ? { id: p.rec.id, title: p.rec.title, startedAt: p.rec.startedAt, durationMs: p.rec.durationMs, at: p.at, playing: p.playing, rate: p.rate } : null })
    }
    // page commands one after another, each after the writing before it is stored: two at once (＋ tapped twice) both
    // started from the same list of pages, and the first new page was lost
    let pageWork = Promise.resolve()
    const command = (json: string) => {
      const pages = /^(pages?-|scan-pages$)/.test((JSON.parse(json) as { cmd: string }).cmd)
      if (!pages) return void runCommand(json).catch((e) => console.error('[orbit] native editor command failed', e))
      pageWork = pageWork
        .then(() => chain)
        .then(() => runCommand(json))
        .catch((e) => {
          console.error('[orbit] native editor command failed', e)
          send({ toast: 'Samut couldn’t change the pages. Please try again.' })
        })
    }
    const runCommand = (json: string): Promise<void> => {
      return (async () => {
        const c = JSON.parse(json) as { cmd: string; id?: string; ms?: number; q?: string }
        const rec = useRecorder.getState()
        const play = usePlayback.getState()
        switch (c.cmd) {
          case 'walk':
            await walkCommand(c as unknown as { event?: string; tour?: string; back?: string }, doc.id, send)
            break
          case 'remember-page':
            {
              const pid = (c as unknown as { pageId?: string }).pageId
              if (!boards.has(doc.id) && pid) await db.documents.update(doc.id, { lastPageId: pid })
            }
            break
          case 'remember-tools':
            // your pens, colours and palettes as they are now: kept even when the iPad ends the app with the notebook open
            await keepTools((c as unknown as { tools?: Record<string, unknown> }).tools)
            break
          case 'page-words': {
            // a PDF page's own words and where they are (Android: long-press to choose them)
            const pid = (c as unknown as { pageId?: string }).pageId
            const cur = (await db.documents.get(doc.id)) ?? doc
            const p = cur.pages.find((x) => x.id === pid)
            const fid = p?.source.kind === 'pdf' ? pageFileId(cur, p) : undefined
            const pt = p && fid && p.source.kind === 'pdf' ? await pageText(fid, p.source.index).catch(() => null) : null
            send({ pageWords: { pageId: pid, runs: (pt?.runs ?? []).map((r) => ({ t: r.str, x: r.x, y: r.y, w: r.width, h: r.height })) } })
            break
          }
          case 'page-links': {
            // one PDF page's links (planner tabs, contents pages), asked for as the page comes into view (Android)
            const pid = (c as unknown as { pageId?: string }).pageId
            const cur = (await db.documents.get(doc.id)) ?? doc
            const p = cur.pages.find((x) => x.id === pid)
            const fid = p?.source.kind === 'pdf' ? pageFileId(cur, p) : undefined
            if (!p || !fid || p.source.kind !== 'pdf') break
            const found = await pageLinks(fid, p.source.index).catch(() => [])
            const list = found.flatMap((l) => {
              const target = l.pageIndex !== undefined ? cur.pages.find((pg) => pg.source.kind === 'pdf' && pg.source.index === l.pageIndex && pageFileId(cur, pg) === fid) : undefined
              if (!l.url && !target) return []
              return [{ x: l.x, y: l.y, w: l.width, h: l.height, ...(l.url ? { url: l.url } : {}), ...(target ? { pageId: target.id } : {}) }]
            })
            send({ links: { [p.id]: list } })
            const fields = await pageFields(fid, p.source.index).catch(() => [])
            if (fields.length) send({ fields: { [p.id]: fields } })
            break
          }
          case 'pdf-names': {
            // several PDFs in one notebook: their names, for the Contents list
            const files = await db.files.bulkGet((c as unknown as { ids?: string[] }).ids ?? [])
            send({ pdfNames: Object.fromEntries(files.flatMap((f) => (f ? [[f.id, f.name.replace(/\.pdf$/i, '')]] : []))) })
            break
          }
          case 'pdf-outline': {
            // Android: each PDF's own chapter list, for the Contents tab (the iPad reads it with PDFKit)
            const out: Record<string, PdfChapter[]> = {}
            for (const id of (c as unknown as { ids?: string[] }).ids ?? []) {
              const list = await pdfChapters(id).catch(() => undefined)
              if (list) out[id] = list
            }
            send({ pdfOutline: out })
            break
          }
          case 'review-page': {
            // "Review this page later": spaced reviews of this page as tasks (1, 3, 7, 14, 30 days)
            const pid = (c as unknown as { pageId?: string }).pageId
            if (!pid || boards.has(doc.id)) break
            const r = await import('../studyPlan/studyPlan').then((m) => m.scheduleReview(doc.id, pid))
            if (r) send({ toast: r.added ? 'Review tomorrow, then after 3, 7, 14 and 30 days' : 'This page is already waiting for a review' })
            break
          }
          case 'cards-from-highlights': {
            // every highlight on the notebook's PDF pages → fill-in-the-blank cards (cards/fromHighlights.ts)
            if (boards.has(doc.id)) break
            const r = await import('../cards/fromHighlights').then((m) => m.cardsFromHighlights(doc.id)).catch(() => null)
            send({
              toast: !r || !r.found
                ? 'No highlighted PDF text found · highlight text first (select it › Highlight, or the highlighter)'
                : r.added
                  ? `${r.added} flashcard${r.added === 1 ? '' : 's'} added to “${r.deck}” · study them on Today`
                  : `These highlights are already cards in “${r.deck}”`,
            })
            break
          }
          case 'card-add': {
            // a flashcard from text selected on a page (EditorTextSelection.swift): in the deck named after this notebook
            const a = c as unknown as { front?: string; back?: string; pageId?: string }
            if (!a.front?.trim() || !a.back?.trim()) break
            const deck = doc.title || 'My cards'
            const n = await import('../cards/cards').then((m) => m.addCards(deck, [{ front: a.front!.trim(), back: a.back!.trim(), pageId: boards.has(doc.id) ? undefined : a.pageId }], doc.id))
            send({ toast: n ? `Flashcard added to “${deck}” · study it on Today` : 'That card is already in the deck (answer updated)' })
            break
          }
          case 'card-picture': {
            // flashcards from a circled picture (EditorFlashcard.swift): one card, or one per covered label
            const a = c as unknown as { data?: string; cards?: import('../cards/cards').PictureCard[]; boxes?: unknown; pageId?: string }
            if (!a.data || !a.cards?.length) break
            const deck = doc.title || 'My cards'
            try {
              const bytes = Uint8Array.from(atob(a.data), (ch) => ch.charCodeAt(0))
              const img = await storeImage(new File([bytes], 'Flashcard.jpg', { type: 'image/jpeg' }))
              const n = await import('../cards/cards').then((m) => m.addPictureCards(deck, img.id, a.cards!, a.boxes, doc.id, boards.has(doc.id) ? undefined : a.pageId))
              send({ toast: `${n} flashcard${n === 1 ? '' : 's'} added to “${deck}” · study ${n === 1 ? 'it' : 'them'} on Today` })
            } catch (e) {
              send({ toast: `Couldn’t make the flashcard: ${e instanceof Error ? e.message : String(e)}` })
            }
            break
          }
          case 'handwriting-reset': {
            // Android's Text panel: "Use the normal spacing instead"
            const id = (c as unknown as { id?: string }).id
            const h = id ? await db.handwritings.get(id) : undefined
            if (h) {
              const { letterGap: _l, wordGap: _w, markGap: _m, ...rest } = h
              await db.handwritings.put({ ...rest, updatedAt: nowIso() })
              liveHand?.forget()
            }
            break
          }
          case 'handwriteLive': {
            // typing in My handwriting (EditorLiveInk.swift): the ink of the words so far, nothing stored
            const a = c as unknown as import('../handwriting/live').LiveRequest
            liveHand ??= new (await import('../handwriting/live')).LiveHand(doc.id)
            send({ handwritingLive: await liveHand.answer(a) })
            break
          }
          case 'handwrite': {
            // My handwriting (docs/handwriting.md): typed text → ink in the person's handwriting, on this page
            // (and new pages after it when it's long)
            const a = c as unknown as import('../handwriting/place').HandwriteRequest & { requestId?: string; reqId?: string; preview?: boolean; lineHeight?: number }
            if (!a.requestId && a.reqId) a.requestId = a.reqId
            if (!a.text?.trim() || !a.pageId) break
            if (a.preview) {
              // the iPad's convert sheet: the same strokes, from the text's top-left, nothing stored
              const [{ handwritingFor }, { handwrite }] = await Promise.all([import('../handwriting/store'), import('../handwriting/engine')])
              const hand = await handwritingFor(a.handwritingId)
              if (!hand) {
                send({ handwritten: { requestId: a.requestId ?? '', ok: false, reason: 'none', error: 'Make your handwriting first: Settings › My handwriting' } })
                break
              }
              const size = Math.max(4, a.size)
              const r = handwrite(a.text, hand, { size, color: a.color, width: a.width ?? 500, lineHeight: a.lineHeight ?? size * 1.35, messiness: a.messiness ?? 0.35, spacing: a.spacing, seed: a.seed ?? 1, tool: a.tool, firstBaseline: size * 0.9 })
              send({ handwritten: { requestId: a.requestId ?? '', ok: true, preview: true, strokes: r.strokes, texts: r.texts ?? [], missing: r.missing } })
              break
            }
            liveHand?.forget() // (its letters may have been changed since)
            // in line with the saves: what was typed is stored before it, what's changed after it comes after
            // (a late save of the text box put it back beside its ink); closing waits for it too
            const job = chain.then(async () => (await import('../handwriting/place')).placeHandwriting(doc, a))
            chain = job.then(
              () => undefined,
              () => undefined,
            )
            const r = await job.catch((e) => {
              console.error('[orbit] handwriting failed', e)
              return null
            })
            if (!r) {
              // nothing was stored and nothing went: the iPad puts back what was there
              send({ handwritten: { requestId: a.requestId ?? '', ok: false, reason: 'failed' } })
              break
            }
            if (r.noHandwriting) {
              send({ toast: 'Make your handwriting first: Settings › My handwriting', handwritten: { requestId: a.requestId ?? '', ok: false, reason: 'none' } })
              break
            }
            // (what the ink replaces went in the same moment: closing right after typing never leaves both)
            if (r.byPage.size) for (const id of a.replaceIds ?? []) known.delete(id)
            const here = r.byPage.get(a.pageId) ?? []
            for (const list of r.byPage.values()) for (const o of list) known.set(o.id, o.updatedAt)
            if (r.newPages.length) {
              const next = (await db.documents.get(doc.id)) ?? doc
              const others = [...r.byPage.entries()].filter(([pid]) => pid !== a.pageId).flatMap(([, l]) => l)
              send({ pages: configPages(next), focus: a.pageId, objects: others })
            }
            // (`handwriting`: whose answer this is, so the iPad makes it one undo step with what it replaces)
            if (here.length) send({ added: here, handwriting: a.requestId ?? '' })
            const n = [...r.byPage.values()].reduce((s, l) => s + l.length, 0)
            send({
              handwritten: { requestId: a.requestId ?? '', ok: true, strokes: n, pages: 1 + r.newPages.length, missing: r.missing, groupId: r.groupId },
              ...(r.missing.length ? { toast: `Not written yet, so in the normal font: ${r.missing.slice(0, 12).join(' ')}` } : r.newPages.length ? { toast: `Continued on ${r.newPages.length} new page${r.newPages.length === 1 ? '' : 's'}` } : {}),
            })
            break
          }
          case 'store-image': {
            // a photo or file picked in the native editor: stored here like the classic editor's
            const a = c as unknown as { data: string; name: string; type: string; ownerId: string; x: number; y: number; pageWidth: number; width?: number; originalFileId?: string }
            const bytes = Uint8Array.from(atob(a.data), (ch) => ch.charCodeAt(0))
            const img = await storeImage(new File([bytes], a.name || 'Photo.jpg', { type: a.type || 'image/jpeg' }))
            // a screenshot keeps its size on the page; photos fit 60 % of the page width
            const k = a.width ? a.width / img.width : Math.min(1, (a.pageWidth * 0.6) / img.width)
            const w = img.width * k
            const h = img.height * k
            const o = makeObject('image', a.ownerId, Date.now() / 1e12, { x: a.x - w / 2, y: a.y - h / 2, width: w, height: h }, { fileId: img.id, naturalWidth: img.width, naturalHeight: img.height, ...(a.originalFileId ? { originalFileId: a.originalFileId } : {}) })
            await db.canvasObjects.put(o)
            known.set(o.id, o.updatedAt)
            send({ added: [o] })
            void renderSnapshots(doc, [o], (snaps) => send({ snaps }), { cancelled: () => closed }).catch(() => {})
            break
          }
          case 'task-toggle':
          case 'habit-toggle': {
            // a card's checkbox tapped in the native editor: same as the classic editor, then its picture is redrawn
            const a = c as unknown as { refId?: string; row?: number }
            if (c.cmd === 'task-toggle' && a.refId) {
              const t = await db.tasks.get(a.refId)
              if (t) await setTaskDone(t.id, t.status !== 'done')
            } else if (c.cmd === 'habit-toggle' && a.row !== undefined) {
              const habits = (await db.habits.toArray()).filter((h) => !h.archived).slice(0, 10)
              const h = habits[a.row]
              if (h) {
                const id = `${h.id}:${toDateKey()}`
                if (await db.habitLogs.get(id)) await db.habitLogs.delete(id)
                else await db.habitLogs.put({ id, habitId: h.id, date: toDateKey(), createdAt: nowIso() })
              }
            }
            const kind = c.cmd === 'task-toggle' ? 'task' : 'habits'
            const objs = ((await db.canvasObjects.where('ownerId').startsWith(`${doc.id}:`).toArray()) as CanvasObject[]).filter(
              (o) => o.type === kind && (kind !== 'task' || (o.data as { refId?: string }).refId === a.refId),
            )
            if (objs.length) void renderSnapshots(doc, objs, (snaps) => send({ snaps }), { cancelled: () => closed }).catch(() => {})
            break
          }
          case 'list-refs': {
            // the native card picker's list (same as the classic editor's)
            const k = (c as unknown as { kind: string }).kind
            let items: Array<{ id: string; title: string; subtitle?: string }> = []
            if (k === 'task')
              items = (await db.tasks.toArray())
                .filter((t) => t.status !== 'cancelled')
                .sort((a, b) => (a.status === 'done' ? 1 : 0) - (b.status === 'done' ? 1 : 0) || b.updatedAt.localeCompare(a.updatedAt))
                .map((t) => ({ id: t.id, title: t.title, subtitle: [t.status === 'done' ? 'Done' : null, t.dueDate ? `Due ${t.dueDate}` : null].filter(Boolean).join(' · ') }))
            if (k === 'project') items = (await db.projects.toArray()).map((p) => ({ id: p.id, title: `${p.icon} ${p.name}`, subtitle: p.status }))
            if (k === 'goal') items = (await db.goals.toArray()).filter((g) => !g.archived).map((g) => ({ id: g.id, title: g.title }))
            if (k === 'note') items = (await db.notes.toArray()).map((n) => ({ id: n.id, title: n.title || 'Untitled note', subtitle: n.body.slice(0, 60) }))
            send({ refs: { kind: k, items } })
            break
          }
          case 'create-ref': {
            const a = c as unknown as { kind: string; title: string }
            let id: string | undefined
            if (a.kind === 'task') id = (await createTask({ title: a.title || 'New task' })).id
            if (a.kind === 'project') id = (await createProject({ name: a.title || 'New project' })).id
            if (a.kind === 'note') {
              const now = nowIso()
              id = newId()
              await db.notes.add({ id, title: a.title || 'Untitled note', body: '', tags: [], taskIds: [], boardIds: [], documentIds: [], favorite: false, createdAt: now, updatedAt: now })
            }
            if (id) send({ refCreated: { kind: a.kind, id } })
            break
          }
          case 'focus': {
            // the native focus rooms' buttons (the same ones as on the Focus page)
            const a = c as unknown as NativeFocusCommand & { day?: string; yt?: string; at?: number }
            if ((a.action as string) === 'video-at') {
              // where the video is by now (Android's player): it goes on there after the notebook closes
              if (a.yt) videoTimes.set(a.yt, Math.floor(a.at ?? 0))
              // (it is playing, so the person pressed play: it may carry on in the next notebook)
              if (!useFocus.getState().videoAuto) useFocus.setState({ videoAuto: true })
              break
            }
            if (a.action === 'log-day') logDay = a.day || logDay
            else await nativeFocusAction(a)
            void sendFocus()
            break
          }
          case 'focus-toggle': {
            const f = useFocus.getState()
            if (f.timer.status === 'running') f.pause()
            else if (f.timer.status === 'paused') f.resume()
            else f.start()
            break
          }
          case 'record-start':
            play.close()
            await rec.start(doc.id, doc.title)
            send({ recording: { status: useRecorder.getState().status, startedAt: useRecorder.getState().startedAt } })
            break
          case 'record-stop': {
            const r = await rec.stop()
            send({ recording: { status: 'idle' } })
            await sendRecordings()
            // what was said, as text (in the background)
            if (r) transcribe(r, () => void sendRecordings())
            break
          }
          case 'transcript': {
            const r = c.id ? await db.recordings.get(c.id) : undefined
            if (r) send({ transcript: { id: r.id, title: r.title, state: r.transcriptState ?? '', lines: r.transcript ?? [], lang: transcribeLang() } })
            break
          }
          case 'transcribe-again': {
            const r = c.id ? await db.recordings.get(c.id) : undefined
            if (r) transcribe(r, () => void (async () => {
              await sendRecordings()
              const x = await db.recordings.get(r.id)
              if (x) send({ transcript: { id: x.id, title: x.title, state: x.transcriptState ?? '', lines: x.transcript ?? [], lang: transcribeLang() } })
            })())
            break
          }
          case 'layers':
            // the Layers panel: names, order, hidden / locked
            await db.documents.update(doc.id, { layers: (c as unknown as { layers: DocLayer[] }).layers ?? [], updatedAt: nowIso() })
            break
          case 'transcribe-lang':
            setTranscribeLang((c as { lang?: string }).lang ?? '')
            break
          case 'recordings':
            await sendRecordings()
            break
          case 'recording-delete': {
            // to the Recycle Bin (restore it there within 30 days)
            const r = c.id ? await db.recordings.get(c.id) : undefined
            if (r) {
              if (play.rec?.id === r.id) {
                play.close()
                send({ playback: null })
              }
              await deleteRecording(r)
              send({ toast: `“${r.title || 'Recording'}” moved to the Recycle Bin` })
            }
            await sendRecordings()
            break
          }
          case 'play': {
            const r = c.id ? await db.recordings.get(c.id) : undefined
            if (!r) break
            if (play.rec?.id !== r.id) await play.open(r, c.ms ?? 0)
            else if (typeof c.ms === 'number') play.seek(c.ms)
            if (!usePlayback.getState().playing) usePlayback.getState().toggle()
            clearInterval(playTimer)
            playTimer = setInterval(sendPlayback, 200)
            break
          }
          case 'pause':
            if (play.playing) play.toggle()
            setTimeout(sendPlayback, 50)
            break
          case 'seek':
            play.seek(c.ms ?? 0)
            // "tap ink to jump": the audio plays from a moment before it was written
            if ((c as { play?: boolean }).play && !usePlayback.getState().playing) usePlayback.getState().toggle()
            sendPlayback()
            break
          case 'rate':
            play.setRate((c as unknown as { rate: number }).rate || 1)
            sendPlayback()
            break
          case 'search': {
            const q = (c as { q?: string }).q ?? ''
            const cur = (await db.documents.get(doc.id)) ?? doc
            const pdfPages = cur.pages.flatMap((p) => (p.source.kind === 'pdf' ? [{ id: p.id, fileId: pageFileId(cur, p)!, index: p.source.index }] : [])).filter((p) => p.fileId)
            const hits: Array<{ pageId: string; snippet: string; rects: unknown[] }> = []
            if (q.trim()) {
              for (const f of [...new Set(pdfPages.map((p) => p.fileId))]) {
                const found = await searchPdf(f, [...new Set(pdfPages.filter((p) => p.fileId === f).map((p) => p.index))], q)
                for (const p of pdfPages.filter((x) => x.fileId === f)) {
                  const h = found.find((x) => x.pageIndex === p.index)
                  if (h) hits.push({ pageId: p.id, snippet: h.snippet, rects: h.rects })
                }
              }
              const order = new Map(cur.pages.map((p, i) => [p.id, i]))
              hits.sort((a, b) => order.get(a.pageId)! - order.get(b.pageId)!)
            }
            send({ search: { q, hits } })
            break
          }
          case 'search-all': {
            // every notebook: titles, typed text and PDF text (handwriting and pictures are searched on the iPad)
            const q = ((c as { q?: string }).q ?? '').trim()
            const run = ++searchRun
            const ql = q.toLowerCase()
            type AllHit = { docId: string; title: string; pageId?: string; page?: number; kind: string; snippet: string }
            const hits: AllHit[] = []
            const snip = (t: string) => {
              const k = t.toLowerCase().indexOf(ql)
              const a0 = Math.max(0, k - 40)
              return (a0 > 0 ? '…' : '') + t.slice(a0, k + ql.length + 60).replace(/\s+/g, ' ').trim()
            }
            if (q) {
              const docs = (await db.documents.toArray()).sort((x, y) => (y.updatedAt > x.updatedAt ? 1 : -1))
              for (const d of docs) {
                if (run !== searchRun) return
                // locked notebooks stay out of search
                if (d.locked) continue
                const order = new Map(d.pages.map((p, i) => [p.id, i]))
                if (d.title.toLowerCase().includes(ql)) hits.push({ docId: d.id, title: d.title, kind: 'title', snippet: d.title })
                const objs = (await db.canvasObjects.where('ownerId').startsWith(`${d.id}:`).toArray()) as CanvasObject[]
                for (const o of objs) {
                  if (o.type !== 'text') continue
                  const t = (o.data as { text?: string }).text ?? ''
                  if (!t.toLowerCase().includes(ql)) continue
                  const pid = o.ownerId.slice(d.id.length + 1)
                  hits.push({ docId: d.id, title: d.title, pageId: pid, page: (order.get(pid) ?? 0) + 1, kind: 'text', snippet: snip(t) })
                }
                const pdfPages = d.pages.flatMap((p) => (p.source.kind === 'pdf' ? [{ id: p.id, fileId: pageFileId(d, p)!, index: p.source.index }] : [])).filter((p) => p.fileId)
                for (const f of [...new Set(pdfPages.map((p) => p.fileId))]) {
                  if (run !== searchRun) return
                  const found = await searchPdf(f, [...new Set(pdfPages.filter((p) => p.fileId === f).map((p) => p.index))], q).catch(() => [])
                  for (const p of pdfPages.filter((x) => x.fileId === f)) {
                    const h = found.find((x) => x.pageIndex === p.index)
                    if (h) hits.push({ docId: d.id, title: d.title, pageId: p.id, page: (order.get(p.id) ?? 0) + 1, kind: 'pdf', snippet: h.snippet })
                  }
                }
                // what was said in its recordings
                for (const r of await db.recordings.where('ownerKey').equals(d.id).toArray()) {
                  for (const line of r.transcript ?? []) {
                    if (line.text.toLowerCase().includes(ql)) hits.push({ docId: d.id, title: d.title, kind: 'audio', snippet: `🎙 ${Math.floor(line.t / 60000)}:${String(Math.floor(line.t / 1000) % 60).padStart(2, '0')} ${snip(line.text)}` })
                  }
                }
                // results so far, while the rest are searched
                send({ searchAll: { q, hits, done: false } })
                if (hits.length >= 300) break
              }
            }
            if (run === searchRun) send({ searchAll: { q, hits, done: true } })
            break
          }
          case 'pages-delete':
          case 'pages-flag': {
            const ids = (c as unknown as { pageIds: string[] }).pageIds ?? []
            const cur = await db.documents.get(doc.id)
            if (!cur || !ids.length) break
            let pages = [...cur.pages]
            if (c.cmd === 'pages-delete') {
              if (ids.length >= pages.length) break
              await removePages(ids)
              break
            } else {
              const all = pages.filter((p) => ids.includes(p.id)).every((p) => p.flagged)
              pages = pages.map((p) => (ids.includes(p.id) ? { ...p, flagged: all ? undefined : true } : p))
            }
            await db.documents.update(doc.id, { pages, updatedAt: nowIso() })
            send({ pages: configPages({ ...cur, pages }) })
            break
          }
          case 'input-mode': {
            // Pencil & touch, chosen in the native toolbar settings: the same setting as Settings → Pencil & touch
            const mode = (c as unknown as { mode: string }).mode
            if ((['pencil-only', 'finger-draw', 'pencil-write-finger-nav'] as const).includes(mode as never)) await updateSettings({ inputMode: mode as never })
            break
          }
          case 'rename': {
            // the notebook's name, changed by tapping the title in the editor's header
            const t = String((c as unknown as { title?: string }).title ?? '').trim()
            if (t && boards.has(doc.id)) await db.boards.update(doc.id, { name: t.slice(0, 200), updatedAt: nowIso() })
            else if (t) await db.documents.update(doc.id, { title: t.slice(0, 200), updatedAt: nowIso() })
            break
          }
          case 'invert':
            // Invert colours, saved on the notebook like the web's document menu
            await db.documents.update(doc.id, { invert: !!(c as unknown as { on: boolean }).on, updatedAt: nowIso() })
            break
          case 'image-file': {
            // the picture's own file (crop, GIF playback)
            const id = (c as unknown as { fileId: string }).fileId
            if (isAndroidApp) {
              // Android's crop: the picture itself (at most 2000 px; its frame is kept in the original's pixels)
              const f = await db.files.get(id)
              if (!f?.blob) {
                send({ toast: 'This picture’s file is missing.' })
                break
              }
              if ((c as unknown as { raw?: boolean }).raw) {
                // as it is: a GIF to play, a photo to cut out (very big ones would fill the memory)
                if (f.blob.size > 9_000_000) {
                  if (f.type !== 'image/gif') send({ toast: 'This picture is too big for that.' })
                  break
                }
                const data = await new Promise<string>((ok, no) => {
                  const r = new FileReader()
                  r.onload = () => ok(String(r.result).split(',')[1] ?? '')
                  r.onerror = () => no(r.error)
                  r.readAsDataURL(f.blob)
                })
                send({ imageFile: { fileId: id, type: f.type, b64: data } })
                break
              }
              const bmp = await createImageBitmap(f.blob)
              const k = Math.min(1, 2000 / Math.max(bmp.width, bmp.height))
              const cv = document.createElement('canvas')
              cv.width = Math.max(1, Math.round(bmp.width * k))
              cv.height = Math.max(1, Math.round(bmp.height * k))
              cv.getContext('2d')!.drawImage(bmp, 0, 0, cv.width, cv.height)
              const url = /png|gif|webp|svg/.test(f.type) ? cv.toDataURL('image/png') : cv.toDataURL('image/jpeg', 0.9)
              send({ imageFile: { fileId: id, type: f.type, b64: url.split(',')[1] ?? '' } })
              break
            }
            // copied in pieces, one picture at a time, straight into the editor's picture files
            trail(`copying picture ${id.slice(0, 8)}`)
            // (not on this device yet: it comes now, and nothing else waits for it)
            if (!(await isHere(id))) {
              void bringFile(id)
                .then((ok) => (ok ? copyPictureToNative(id) : ''))
                .then((type) => type && send({ imageFile: { fileId: id, type, onDisk: true } }))
                .catch(() => {})
              break
            }
            const type = await copyPictureToNative(id).catch(() => '')
            if (type) send({ imageFile: { fileId: id, type, onDisk: true } })
            break
          }
          case 'store-file': {
            // a picture for Replace (or a sticker): stored, its id and size go back
            const a = c as unknown as { reqId: string; data: string; name: string; type: string; sticker?: boolean }
            const bytes = Uint8Array.from(atob(a.data), (ch) => ch.charCodeAt(0))
            const file = new File([bytes], a.name || 'Photo.jpg', { type: a.type || 'image/jpeg' })
            try {
              if (a.sticker) {
                await addToMyStickers([file], 'mine')
                send({ toast: 'Added to My stickers', stickers: await stickerList() })
              } else {
                const img = await storeImage(file)
                send({ stored: { reqId: a.reqId, fileId: img.id, width: img.width, height: img.height } })
              }
            } catch (e) {
              send({ toast: (e as Error).message })
            }
            break
          }
          case 'save-sticker': {
            const f = await db.files.get((c as unknown as { fileId: string }).fileId)
            if (!f) {
              send({ toast: 'This image’s file is missing.' })
              break
            }
            await addToMyStickers([f.blob], 'mine', 'Sticker')
            send({ toast: 'Saved to My stickers' })
            break
          }
          case 'sticker-packs': {
            const packs = []
            for (const p of PACKS) {
              const items = []
              for (const st of p.items) {
                let thumb = ''
                if (st.svg) {
                  try {
                    thumb = bytesToBase64(new Uint8Array(await (await stickerPng(st)).arrayBuffer()))
                  } catch {
                    continue
                  }
                }
                items.push({ id: st.id, name: st.name, emoji: st.emoji, thumb, w: st.w, h: st.h })
              }
              packs.push({ id: p.id, name: p.name, items })
            }
            send({ stickerPacks: packs })
            break
          }
          case 'place-sticker': {
            // a built-in sticker, one of My stickers, or a GIPHY GIF: placed centred at x, y
            const a = c as unknown as { builtin?: string; fileId?: string; giphy?: { url: string; title: string; w: number; h: number }; ownerId: string; x: number; y: number }
            try {
              let fileId: string
              let w: number
              let h: number
              let natural: { w: number; h: number }
              if (a.builtin) {
                const st = PACKS.flatMap((p) => p.items).find((x) => x.id === a.builtin)
                if (!st) break
                fileId = await builtinFile(st)
                w = st.w
                h = st.h
                natural = { w: st.w * 2, h: st.h * 2 }
              } else if (a.giphy) {
                const r = await fetch(a.giphy.url)
                if (!r.ok) throw new Error('Couldn’t download that GIF.')
                const blob = await r.blob()
                const [st] = await addToMyStickers([blob.type === 'image/gif' ? blob : new Blob([blob], { type: 'image/gif' })], 'giphy', a.giphy.title || 'GIF')
                fileId = st.fileId
                natural = { w: a.giphy.w || 240, h: a.giphy.h || 180 }
                const k = Math.min(1, 240 / Math.max(natural.w, natural.h))
                w = natural.w * k
                h = natural.h * k
              } else if (a.fileId) {
                const f = await db.files.get(a.fileId)
                if (!f) break
                const bmp = await createImageBitmap(f.blob)
                natural = { w: bmp.width || 200, h: bmp.height || 200 }
                const k = Math.min(1, 200 / Math.max(natural.w, natural.h))
                fileId = a.fileId
                w = natural.w * k
                h = natural.h * k
              } else break
              const o = makeObject('image', a.ownerId, Date.now() / 1e12, { x: a.x - w / 2, y: a.y - h / 2, width: w, height: h }, { fileId, naturalWidth: natural.w, naturalHeight: natural.h })
              await db.canvasObjects.put(o)
              known.set(o.id, o.updatedAt)
              send({ added: [o] })
              void renderSnapshots(doc, [o], (snaps) => send({ snaps }), { cancelled: () => closed }).catch(() => {})
            } catch (e) {
              send({ toast: (e as Error).message || 'Couldn’t add that sticker.' })
            }
            break
          }
          case 'giphy-key':
            await updateSettings({ giphyKey: (c as unknown as { key?: string }).key || undefined })
            send({ giphy: { key: !!(c as unknown as { key?: string }).key, items: [] } })
            break
          case 'giphy-search': {
            const a = c as unknown as { q: string; kind: 'gifs' | 'stickers' }
            const key = (await getSettings()).giphyKey ?? ''
            if (!key) {
              send({ giphy: { key: false, items: [] } })
              break
            }
            const base = `https://api.giphy.com/v1/${a.kind === 'stickers' ? 'stickers' : 'gifs'}/${a.q.trim() ? 'search' : 'trending'}`
            try {
              const r = await fetch(`${base}?api_key=${encodeURIComponent(key)}&limit=24&rating=g${a.q.trim() ? `&q=${encodeURIComponent(a.q.trim())}` : ''}`)
              if (!r.ok) throw new Error(String(r.status))
              const j = (await r.json()) as { data: Array<{ id: string; title: string; images: Record<string, { url: string; width: string; height: string } | undefined> }> }
              send({
                giphy: {
                  key: true,
                  q: a.q,
                  items: j.data.map((g) => {
                    const big = g.images.downsized ?? g.images.original!
                    const small = g.images.fixed_width ?? big
                    return { id: g.id, title: g.title, preview: small.url, url: big.url, w: Number(big.width) || 240, h: Number(big.height) || 180, pw: Number(small.width) || 200, ph: Number(small.height) || 150 }
                  }),
                },
              })
            } catch {
              send({ giphy: { key: true, q: a.q, items: [], error: true } })
            }
            break
          }
          case 'list-stickers':
            send({ stickers: await stickerList() })
            break
          case 'delete-sticker':
            await db.stickers.delete((c as unknown as { id: string }).id)
            send({ stickers: await stickerList() })
            break
          case 'pet-frames':
            try {
              send({ petFrames: await petFrames((c as unknown as { kind: string }).kind) })
            } catch (e) {
              send({ toast: `The pets couldn’t be drawn: ${(e as Error).message}` })
            }
            break
          case 'focus-state':
            // the editor is on screen: send the timer / player state (an earlier one may have come too soon)
            void sendFocus()
            break
          case 'toolbar-side': {
            const side = (c as unknown as { side: string }).side
            if (side === 'top' || side === 'bottom' || side === 'left' || side === 'right') useToolbarSide.getState().setSide(side)
            break
          }
          case 'pages-restore':
          case 'pages-redelete': {
            const t = removedPages.get((c as unknown as { token: string }).token)
            if (!t) break
            if (c.cmd === 'pages-restore') {
              // stamped now: other devices saw them deleted, and only something newer than that comes back there
              const back = t.objs.map((o) => ({ ...o, updatedAt: nowIso() }))
              await db.transaction('rw', db.documents, db.canvasObjects, async () => {
                const cur = await db.documents.get(doc.id)
                if (!cur) return
                const pages = [...cur.pages]
                for (const { pg, i } of t.removed) if (!pages.some((x) => x.id === pg.id)) pages.splice(Math.min(i, pages.length), 0, pg)
                await db.documents.update(doc.id, { pages, updatedAt: nowIso() })
                if (back.length) await db.canvasObjects.bulkPut(back)
              })
              const cur = await db.documents.get(doc.id)
              if (cur) {
                send({ pages: configPages(cur), focus: t.removed[0]?.pg.id, objects: back.filter((o) => NATIVE_TYPES.has(o.type)) })
                void renderSnapshots(cur, back, (snaps) => send({ snaps }), { cancelled: () => closed }).catch(() => {})
              }
            } else await removePages(t.removed.map((x) => x.pg.id), (c as unknown as { token: string }).token)
            break
          }
          case 'pages-copy': {
            await chain
            const ids = (c as unknown as { pageIds: string[] }).pageIds ?? []
            const cur = await db.documents.get(doc.id)
            if (!cur || !ids.length) break
            const objs = (await db.canvasObjects.where('ownerId').anyOf(ids.map((id) => `${doc.id}:${id}`)).toArray()) as CanvasObject[]
            send({ pageClip: copyPages(cur, ids, objs) })
            break
          }
          case 'pages-paste': {
            await chain
            const cur = await db.documents.get(doc.id)
            if (!cur) break
            const after = cur.pages.findIndex((p) => p.id === (c as unknown as { pageId: string }).pageId)
            const prep = preparePaste(cur, after < 0 ? cur.pages.length - 1 : after)
            if (!prep) break
            await db.documents.update(doc.id, { pages: prep.pages, updatedAt: nowIso() })
            if (prep.objects.length) await db.canvasObjects.bulkPut(prep.objects)
            const next = { ...cur, pages: prep.pages }
            for (const f of new Set(configPages(next).map((p) => p.fileId).filter(Boolean) as string[])) if (!mock()) await ensureCopied(f, true).catch(() => {})
            send({ pages: configPages(next), focus: prep.inserted[0]?.id, objects: prep.objects.filter((o) => NATIVE_TYPES.has(o.type)), pasted: prep.inserted.length })
            if (prep.objects.length) void renderSnapshots(next, prep.objects, (snaps) => send({ snaps }), { cancelled: () => closed }).catch(() => {})
            break
          }
          case 'incoming': {
            // a file opened from another app while the editor is open: the native "Import to Orbit" sheet's answer
            const a = c as unknown as { action: 'here' | 'new' | 'cancel'; where?: 'before' | 'after' | 'end'; pageId?: string }
            const inc = useIncoming.getState()
            if (a.action === 'cancel') {
              inc.clear()
              break
            }
            if (a.action === 'new') {
              // the editor closes; the usual "where should it go" (with Select a Location) takes over
              useIncoming.setState({ preferNew: true })
              break
            }
            const files = inc.files
            if (!files.length) break
            try {
              const before = new Set((await db.documents.get(doc.id))?.pages.map((p) => p.id) ?? [])
              let failed: unknown
              const first = await addManyToDocument(doc.id, files, a.where ?? 'after', a.pageId ?? null).catch((e) => ((failed = e), null))
              // (one of several couldn't be read: the ones before it are in and show; none is asked about again)
              inc.clear()
              const next = await db.documents.get(doc.id)
              if (!next) break
              const fresh = next.pages.filter((p) => !before.has(p.id))
              const objs: CanvasObject[] = []
              for (const p of fresh) pushAll(objs, (await db.canvasObjects.where('ownerId').equals(`${doc.id}:${p.id}`).toArray()) as CanvasObject[])
              for (const f of new Set(configPages(next).map((p) => p.fileId).filter(Boolean) as string[])) if (!mock()) await ensureCopied(f, true).catch(() => {})
              send({ pages: configPages(next), focus: first ?? undefined, objects: objs.filter((o) => NATIVE_TYPES.has(o.type)), toast: failed ? (failed instanceof Error ? failed.message : 'Couldn’t add that file.') : files.length > 1 ? `${files.length} files added` : 'Added to this notebook' })
              const rich = objs.filter((o) => !NATIVE_TYPES.has(o.type))
              if (rich.length) void renderSnapshots(next, rich, (snaps) => send({ snaps }), { cancelled: () => closed }).catch(() => {})
            } catch (e) {
              send({ toast: e instanceof Error ? e.message : 'Couldn’t add that file.' })
            }
            break
          }
          case 'new-window': {
            // this notebook (or another) in a second Orbit window, side by side
            const id = (c as unknown as { docId?: string }).docId || doc.id
            await OrbitNative.openWindow({ docId: id }).catch((e) => send({ toast: e instanceof Error ? e.message : String(e) }))
            break
          }
          case 'order-open-docs': {
            // the Open tab rearranged by hold and drag: the new order (documents not shown keep their place at the end)
            const order = (c as unknown as { ids: string[] }).ids ?? []
            const cur = useOpenDocs.getState().ids
            const next = [...order.filter((id) => cur.includes(id)), ...cur.filter((id) => !order.includes(id))]
            useOpenDocs.setState({ ids: next })
            break
          }
          case 'close-open-doc':
            useOpenDocs.getState().close((c as unknown as { id: string }).id)
            break
          case 'move-open-doc': {
            const a = c as unknown as { from: number; to: number }
            useOpenDocs.getState().move(a.from, a.to)
            break
          }
          case 'scan-pages': {
            // pages from the document camera: one PDF (scans with their text hidden underneath for search),
            // added as pages after this one
            const a = c as unknown as { pageId: string; data: string; count: number }
            const cur = await db.documents.get(doc.id)
            if (!cur) break
            const bytes = Uint8Array.from(atob(a.data), (ch) => ch.charCodeAt(0))
            const { PDFDocument } = await import('pdf-lib')
            const pdf = await PDFDocument.load(bytes, { updateMetadata: false })
            const fid = newId()
            await db.files.add({ id: fid, name: `Scan ${new Date().toLocaleDateString()}.pdf`, type: 'application/pdf', size: bytes.byteLength, blob: new Blob([bytes as BlobPart], { type: 'application/pdf' }), createdAt: nowIso() })
            const made: DocPage[] = pdf.getPages().map((pg, k) => {
              const { width, height } = pg.getSize()
              return { id: newId(), source: { kind: 'pdf', index: k, fileId: fid }, width, height, rotation: 0 }
            })
            const pages = [...cur.pages]
            const i = pages.findIndex((p) => p.id === a.pageId)
            pages.splice(i < 0 ? pages.length : i + 1, 0, ...made)
            await db.documents.update(doc.id, { pages, updatedAt: nowIso() })
            const next = { ...cur, pages }
            if (!mock()) await ensureCopied(fid, true).catch(() => {})
            send({ pages: configPages(next), focus: made[0]?.id ?? a.pageId, objects: [] })
            break
          }
          case 'page-add':
          case 'page-duplicate':
          case 'page-delete':
          case 'page-flag':
          case 'page-rotate':
          case 'page-template':
          case 'page-move': {
            const a = c as { cmd: string; pageId: string; template?: string; to?: number; where?: 'after' | 'before' | 'end'; count?: number; size?: string; landscape?: boolean }
            const cur = await db.documents.get(doc.id)
            if (!cur) break
            const pages = [...cur.pages]
            const i = pages.findIndex((p) => p.id === a.pageId)
            if (i < 0) break
            let added: CanvasObject[] = []
            let focus = a.pageId
            if (a.cmd === 'page-add') {
              // like the Add pages dialog: background (or "same as this"), size, where, how many
              const cur0 = pages[i]
              const same = a.template === 'same'
              let w = cur0.width
              let h = cur0.height
              if (a.size && a.size !== 'same' && !(same && cur0.source.kind === 'pdf')) {
                const ps = paperSize(a.size)
                w = a.landscape ? ps.h : ps.w
                h = a.landscape ? ps.w : ps.h
              }
              const tpl = (same ? (cur0.source.kind === 'template' ? cur0.source.template : 'blank') : (a.template ?? 'blank')) as 'blank'
              const n = Math.max(1, Math.min(20, a.count ?? 1))
              const made: DocPage[] = Array.from({ length: n }, () =>
                same && cur0.source.kind === 'pdf'
                  ? { id: newId(), source: { ...cur0.source }, width: cur0.width, height: cur0.height, rotation: cur0.rotation ?? 0 }
                  : { id: newId(), source: { kind: 'template', template: tpl }, width: w, height: h, rotation: 0 },
              )
              const at = a.where === 'before' ? i : a.where === 'end' ? pages.length : i + 1
              pages.splice(at, 0, ...made)
              focus = made[0].id
            } else if (a.cmd === 'page-duplicate') {
              const np: DocPage = { ...structuredClone(pages[i]), id: newId(), flagged: undefined }
              pages.splice(i + 1, 0, np)
              const objs = (await db.canvasObjects.where('ownerId').equals(`${doc.id}:${a.pageId}`).toArray()) as CanvasObject[]
              const now = nowIso()
              const groups = new Map<string, string>()
              added = objs.map((o) => ({ ...structuredClone(o), id: newId(), ownerId: `${doc.id}:${np.id}`, groupId: o.groupId ? (groups.get(o.groupId) ?? (groups.set(o.groupId, newId()), groups.get(o.groupId))) : undefined, createdAt: now, updatedAt: now }) as CanvasObject)
              // connectors point at the copies
              const ids = new Map(objs.map((o, k) => [o.id, added[k].id]))
              for (const o of added) if (o.type === 'connector') o.data = { ...o.data, fromId: ids.get(o.data.fromId) ?? o.data.fromId, toId: ids.get(o.data.toId) ?? o.data.toId }
              if (added.length) await db.canvasObjects.bulkPut(added)
              focus = np.id
            } else if (a.cmd === 'page-delete') {
              if (pages.length <= 1) break
              await removePages([a.pageId])
              break
            } else if (a.cmd === 'page-template') {
              // a new background for a notebook page (PDF pages keep theirs)
              if (pages[i].source.kind !== 'template' || !a.template) break
              pages[i] = { ...pages[i], source: { kind: 'template', template: a.template as 'blank' } }
            } else if (a.cmd === 'page-rotate') {
              // turn the page a quarter clockwise, with everything on it
              const p0 = pages[i]
              const H = p0.height
              let source = p0.source
              if (p0.source.kind === 'pdf') {
                // a one-page copy of the PDF page, turned (the original file is not changed)
                const fid = p0.source.fileId ?? cur.fileId
                const f = fid ? await db.files.get(fid) : undefined
                if (!f) break
                const { PDFDocument, degrees } = await import('pdf-lib')
                const { ProtectedPdf, loadPdf } = await import('../../pdf/loadPdf')
                const src = await loadPdf(f.blob).catch((e) => {
                  if (e instanceof ProtectedPdf) return null
                  throw e
                })
                if (!src) {
                  // (its copy would be an empty page)
                  send({ toast: 'This PDF is protected against changes, so its pages can’t be turned.' })
                  break
                }
                const out = await PDFDocument.create()
                const [cp] = await out.copyPages(src, [p0.source.index])
                cp.setRotation(degrees((cp.getRotation().angle + 90) % 360))
                out.addPage(cp)
                const bytes = await out.save()
                const nid = newId()
                await db.files.add({ id: nid, name: `${f.name.replace(/\.pdf$/i, '')} (page ${p0.source.index + 1}).pdf`, type: 'application/pdf', size: bytes.byteLength, blob: new Blob([bytes as BlobPart], { type: 'application/pdf' }), createdAt: nowIso() })
                source = { kind: 'pdf', index: 0, fileId: nid, ...(fid ? { from: p0.source.from ?? { fileId: fid, index: p0.source.index } } : {}) }
              }
              pages[i] = { ...p0, source, width: p0.height, height: p0.width, rotation: ((p0.rotation ?? 0) + 90) % 360 }
              const objs = (await db.canvasObjects.where('ownerId').equals(`${doc.id}:${a.pageId}`).toArray()) as CanvasObject[]
              const now = nowIso()
              added = objs.map((o) => ({ ...o, x: H - o.y, y: o.x, rotation: ((o.rotation ?? 0) + 90) % 360, updatedAt: now }) as CanvasObject)
              if (added.length) await db.canvasObjects.bulkPut(added)
            } else if (a.cmd === 'page-flag') {
              pages[i] = { ...pages[i], flagged: pages[i].flagged ? undefined : true }
            } else if (a.cmd === 'page-move' && a.to !== undefined) {
              const [p] = pages.splice(i, 1)
              pages.splice(Math.max(0, Math.min(pages.length, a.to)), 0, p)
            }
            await db.documents.update(doc.id, { pages, updatedAt: nowIso() })
            const next = { ...cur, pages }
            for (const f of new Set(configPages(next).map((p) => p.fileId).filter(Boolean) as string[])) if (!mock()) await ensureCopied(f, true).catch(() => {})
            send({ pages: configPages(next), focus, objects: added })
            if (added.length) void renderSnapshots(next, added, (snaps) => send({ snaps }), { cancelled: () => closed }).catch(() => {})
            break
          }
          case 'handout': {
            // slides made smaller with ruled lines for notes: a new notebook beside this one, opened when it's ready
            const a = c as unknown as { per?: number }
            await chain
            const cur = (await db.documents.get(doc.id)) ?? doc
            if (boards.has(doc.id) || !cur.pages.length) break
            const { handoutOf, sourceBytes } = await import('../../pdf/handout')
            if ((await sourceBytes(cur)) > 90_000_000) {
              send({ toast: 'This PDF is too big for a handout. Export the pages you need first, then try with those.' })
              break
            }
            const per = a.per === 1 || a.per === 2 ? a.per : 3
            send({ toast: 'Making the handout…' })
            try {
              const name = `${cur.title} (handout)`
              const bytes = await handoutOf(cur, await canvasData(cur), per, name)
              const { PDFDocument } = await import('pdf-lib')
              const n = (await PDFDocument.load(bytes, { updateMetadata: false })).getPageCount()
              const fid = newId()
              const at = nowIso()
              await db.files.add({ id: fid, name: `${name}.pdf`, type: 'application/pdf', size: bytes.byteLength, blob: new Blob([bytes as BlobPart], { type: 'application/pdf' }), createdAt: at })
              const made: OrbitDocument = {
                id: newId(),
                title: await uniqueDocTitle(name, cur.folderId),
                kind: 'notebook',
                pages: Array.from({ length: n }, (_, index) => ({ id: newId(), source: { kind: 'pdf', index, fileId: fid }, width: 595.28, height: 841.89, rotation: 0 })),
                favorite: false,
                paper: 'white',
                isPlanner: false,
                folderId: cur.folderId,
                createdAt: at,
                updatedAt: at,
              }
              await db.documents.add(made)
              send({ openDoc: made.id })
            } catch (e) {
              console.error('[orbit] handout', e)
              send({ toast: 'The handout couldn’t be made from this notebook.' })
            }
            break
          }
          case 'export': {
            // Export / share / print from the native sheet: the same files the web's Export dialog makes
            const a = c as unknown as { pageIds: string[]; format: 'pdf' | 'png'; mode: 'vector' | 'flatten'; annotations: boolean; background: boolean; invert?: boolean; tapes?: TapeMode; tapePictures?: Record<string, string> }
            const tapes = a.tapes ?? 'as'
            const tapePictures = a.tapePictures
            await chain
            const cur = (await db.documents.get(doc.id)) ?? doc
            const sub = { ...cur, pages: cur.pages.filter((p) => a.pageIds.includes(p.id)) }
            if (!sub.pages.length) break
            const data = await canvasData(cur)
            const safe = (s: string) => s.replace(/[\\/:*?"<>|]+/g, '-')
            const all = sub.pages.length === cur.pages.length
            const label = all ? '' : sub.pages.length === 1 ? ` (p. ${cur.pages.indexOf(sub.pages[0]) + 1})` : ` (${sub.pages.length} pages)`
            const base = safe(cur.title) + label + (!a.background ? ' (annotations only)' : !a.annotations ? ' (clean)' : '') + (a.invert ? ' (inverted)' : '') + tapeLabel(tapes)
            try {
              let name: string
              let bytes: Uint8Array
              let mime: string
              if ((a.format as string) === 'orbit') {
                // the Orbit file: the whole notebook as "<title>.orbit" (chat apps pass it on untouched; Orbit opens it whole)
                const { exportOrbitFile } = await import('../../import/orbitFile')
                const f = await exportOrbitFile(cur, (p) => send({ exportProgress: p }))
                send({ exported: { name: f.name, mime: 'application/x-orbit', b64: bytesToBase64(new Uint8Array(await f.arrayBuffer())) } })
                break
              } else if (a.format === 'pdf' && a.mode === 'vector' && !a.invert && a.background && sub.pages.some((p) => p.source.kind === 'pdf')) {
                // large PDFs: only the annotations are made here; the app puts them over the original pages
                // one page at a time from the file on disk (the whole PDF in memory ran the app out of memory)
                const pictured = new Set<string>()
                const overlay = await exportDocumentPdf(sub, data, { tapes, tapePictures, pictured, mode: 'vector', annotations: a.annotations, background: true, overlay: true, onProgress: (d, t) => send({ exportProgress: (d / t) * 0.5 }) })
                const merge = sub.pages.map((p) => (p.source.kind === 'pdf' && !pictured.has(p.id) ? { fileId: p.source.fileId ?? cur.fileId ?? '', index: p.source.index } : null))
                send({ exported: { name: `${base}.pdf`, mime: 'application/pdf', b64: bytesToBase64(overlay), merge } })
                break
              } else if (a.format === 'pdf') {
                bytes = await exportDocumentPdf(sub, data, { tapes, tapePictures, mode: a.mode, annotations: a.annotations, background: a.background, invert: a.invert, onProgress: (d, t) => send({ exportProgress: d / t }) })
                name = `${base}${a.mode === 'flatten' ? ' (flattened)' : ''}.pdf`
                mime = 'application/pdf'
              } else {
                const images: Array<{ name: string; bytes: Uint8Array }> = []
                for (let k = 0; k < sub.pages.length; k++) {
                  const cv = await renderPageImage(sub, sub.pages[k], data, 200 / 72, { annotations: a.annotations, background: a.background, invert: a.invert, tapes, tapePictures })
                  images.push({ name: `${safe(cur.title)}${tapeLabel(tapes)} - page ${cur.pages.indexOf(sub.pages[k]) + 1}.png`, bytes: await canvasToBytes(cv, 'image/png') })
                  send({ exportProgress: (k + 1) / sub.pages.length })
                }
                if (images.length === 1) ({ name, bytes } = images[0]), (mime = 'image/png')
                else {
                  // one picture per page, each its own file (not a zip): Photos, LINE and AirDrop take them as pictures
                  send({ exported: { files: images.map((im) => ({ name: im.name, mime: 'image/png', b64: bytesToBase64(im.bytes) })) } })
                  break
                }
              }
              send({ exported: { name, mime, b64: bytesToBase64(bytes) } })
            } catch (e) {
              send({ exported: { error: (e as Error).message } })
            }
            break
          }
          case 'render-page': {
            // Present: one page as a picture, the way the web's Present mode draws it
            const a = c as unknown as { pageId: string; scale: number; annotations: boolean; background: boolean }
            await chain
            const cur = (await db.documents.get(doc.id)) ?? doc
            const p = cur.pages.find((x) => x.id === a.pageId)
            if (!p) break
            const items = (await db.canvasObjects.where('ownerId').equals(`${cur.id}:${p.id}`).toArray()) as CanvasObject[]
            const cv = await renderPageImage(cur, p, await canvasData(cur, items), Math.min(4, Math.max(1, a.scale)), { annotations: a.annotations, background: a.background }, items)
            send({ rendered: { pageId: p.id, png: cv.toDataURL('image/png').split(',')[1] ?? '' } })
            break
          }
          case 'stop-playback':
            play.close()
            clearInterval(playTimer)
            sendPlayback()
            break
        }
      })()
    }
    // changes from your OTHER devices while the native editor is open: only what cloud sync downloads is
    // passed on, never what this iPad wrote itself (and only if newer than what the iPad already has)
    const known = new Map<string, string>(config.objects.map((o) => [o.id, o.updatedAt]))
    const onRemote = (ev: Event) => {
      if (closed) return
      const { changed, deleted } = (ev as CustomEvent<RemoteCanvas>).detail
      const put: CanvasObject[] = []
      const del: string[] = []
      for (const o of changed) {
        if (!o.ownerId.startsWith(`${doc.id}:`) && o.ownerId !== doc.id) continue
        const k = known.get(o.id)
        if (k !== undefined && o.updatedAt <= k) continue
        known.set(o.id, o.updatedAt)
        put.push(o)
      }
      for (const id of deleted) if (known.delete(id)) del.push(id)
      if (!put.length && !del.length) return
      send({ remote: { put, del } })
      const rich = put.filter((o) => !NATIVE_TYPES.has(o.type))
      if (rich.length) void renderSnapshots(doc, rich, (snaps) => send({ snaps }), { cancelled: () => closed }).catch(() => {})
    }
    window.addEventListener('orbit:remote-canvas', onRemote)
    const sub = { unsubscribe: () => window.removeEventListener('orbit:remote-canvas', onRemote) }
    // the focus timer widget is drawn natively: send it the timer's state whenever it changes
    // the Focus page / Café / focus pill in the native editor: the web timer stays in charge, the iPad shows it
    let logDay = toDateKey()
    let focusFailed = false
    const sendFocus = () =>
      sendFocusNow().catch((e) => {
        // say it once, so a broken focus state doesn't go unnoticed
        if (!focusFailed) send({ toast: `Focus timer: ${(e as Error).message}` })
        focusFailed = true
      })
    const sendFocusNow = async () => {
      const f = useFocus.getState()
      const t = f.timer
      const prefs = (await getSettings()).focus
      const task = t.taskId ? await db.tasks.get(t.taskId) : undefined
      const today = await db.focusSessions.where('date').equals(toDateKey()).toArray()
      const mins = Math.round(today.filter((x) => x.mode === 'focus').reduce((a, x) => a + x.elapsedMs, 0) / 60000)
      const tasks = await db.tasks.filter((x) => x.status === 'todo' || x.status === 'in_progress').toArray()
      const projects = await db.projects.toArray()
      const log = (await db.focusSessions.where('date').equals(logDay).toArray()).sort((a, b) => b.startedAt - a.startedAt)
      const videos = await db.videos.toArray()
      // (a task ticked off since still names its sessions)
      const names = new Map((await db.tasks.bulkGet([...new Set([...log, ...today].flatMap((x) => (x.taskId ? [x.taskId] : [])))])).flatMap((x) => (x ? [[x.id, x.title] as const] : [])))
      const row = (x: (typeof log)[number]) => ({ id: x.id, mode: x.mode, startedAt: x.startedAt, endedAt: x.endedAt, elapsedMs: x.elapsedMs, status: x.status, taskId: x.taskId ?? '', title: names.get(x.taskId ?? '') ?? x.note ?? x.subject ?? MODE_LABEL[x.mode], cafe: !!x.cafe })
      send({
        focus: {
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
          projects: projects.map((x) => ({ id: x.id, name: x.name, icon: x.icon ?? '' })),
          logDay,
          today: toDateKey(),
          subject: t.subject ?? '',
          note: t.note ?? '',
          log: log.map(row),
          todayLog: today.sort((a, b) => b.startedAt - a.startedAt).map(row),
          videos: videos.map((v) => ({ id: v.id, title: v.title, channel: v.channel ?? '' })),
          elapsedMs: elapsed(t, Date.now()),
          ambience: activeLayers(),
          sessionId: t.sessionId ?? null,
          // the Study With Me player (drawn natively over the editor)
          study: await (async () => {
            const v = f.videoId && f.videoOpen ? await db.videos.get(f.videoId) : undefined
            const idx = f.videoId ? f.queue.indexOf(f.videoId) : -1
            return v
              ? { id: v.id, yt: v.videoId, title: v.title, collapsed: f.videoCollapsed, size: f.videoSize, at: videoTimes.get(v.videoId) ?? 0, hasPrev: idx > 0, hasNext: idx >= 0 && idx < f.queue.length - 1, origin: WEB_ORIGIN, autoplay: f.videoAuto }
              : null
          })(),
        },
      })
    }
    const unAmbience = onAmbienceChange(() => void sendFocus())
    // the focus timer's "well done" / "back to it" for the pets
    const onCheer = (e: Event) => send({ petCheer: (e as CustomEvent<string>).detail })
    window.addEventListener('orbit:pet-cheer', onCheer)
    let lastTimer = useFocus.getState().timer
    let lastVideo = `${useFocus.getState().videoId}|${useFocus.getState().videoOpen}|${useFocus.getState().videoAuto}|${useFocus.getState().videoCollapsed}|${useFocus.getState().videoSize}`
    // files opened from another app while the editor is open: ask there (the web's dialog is hidden behind it)
    let incomingAsked = 0
    const askIncoming = (files: File[]) => {
      if (!files.length) {
        incomingAsked = 0
        return
      }
      if (files.length === incomingAsked) return
      incomingAsked = files.length
      send({ incoming: { names: files.map((f) => f.name), count: files.length, planner: !!doc.isPlanner } })
    }
    const unIncoming = useIncoming.subscribe((st) => askIncoming(st.files))
    askIncoming(useIncoming.getState().files)
    const unFocus = useFocus.subscribe((st) => {
      const v = `${st.videoId}|${st.videoOpen}|${st.videoAuto}|${st.videoCollapsed}|${st.videoSize}`
      if (st.timer === lastTimer && v === lastVideo) return
      lastTimer = st.timer
      lastVideo = v
      void sendFocus()
    })
    setTimeout(() => void sendFocus(), 300)
    const result = await new Promise<{ reason: string; pageId?: string; tools?: Record<string, unknown> }>((resolve, reject) => {
      const m = mock()
      if (m) {
        m.command = command
        m.open(config, save, resolve, request)
        sendSnapshots()
        return
      }
      const handles: Array<Promise<{ remove: () => Promise<void> }>> = []
      handles.push(OrbitNative.addListener('editorSave', (d) => save(d.json, d.seq)))
      handles.push(OrbitNative.addListener('editorRequest', (d) => request(d.json)))
      handles.push(OrbitNative.addListener('editorCommand', (d) => command(d.json)))
      handles.push(
        OrbitNative.addListener('editorClosed', (d) => {
          handles.forEach((h) => void h.then((x) => x.remove()))
          resolve(d)
        }),
      )
      useNativeEditorOpen.setState({ open: true })
      const opened = () => {
        useNativeEditorOpen.setState({ shown: true })
        // the iPad has everything now: only the items drawn here as pictures are kept (a full notebook's ink took
        // tens of MB here for as long as it was open)
        config = { ...config, objects: config.objects.filter((o) => !NATIVE_TYPES.has(o.type)) }
        sendSnapshots()
        void sendFocus()
        prewarmNext(doc.id, () => !closed)
        void walkEditorOpened(doc.id, send)
      }
      OrbitNative.openEditor({ config: JSON.stringify(config) }).then(opened, async (e) => {
        // it was let go in the meantime (memory): the whole notebook after all
        if (warm && String((e as { message?: string })?.message ?? e).includes('cold')) {
          try {
            config = await buildConfig(doc, startPageId)
            await OrbitNative.openEditor({ config: JSON.stringify(config) })
            return opened()
          } catch (e2) {
            e = e2
          }
        }
        useNativeEditorOpen.setState({ open: false, shown: false })
        handles.forEach((h) => void h.then((x) => x.remove()))
        reject(e)
      })
    })
    closed = true
    window.removeEventListener('orbit:doc-pages', onPages)
    window.removeEventListener('orbit:doc-importing', onImporting)
    // closed: this notebook goes to the backup folders (iCloud Drive, Google Drive…) if any are on
    void import('../backup/folderBackup').then((m) => m.backupAfterClose(doc.id))
    useNativeEditorOpen.setState({ open: false, shown: false })
    sub.unsubscribe()
    unIncoming()
    unFocus()
    unAmbience()
    window.removeEventListener('orbit:pet-cheer', onCheer)
    clearInterval(playTimer)
    usePlayback.getState().close()
    if (useRecorder.getState().status !== 'idle') await useRecorder.getState().stop().catch(() => null)
    // the last saves, then on. With no room left they can't be stored: they go on being tried in the background (and the
    // iPad keeps them on its disk until they are), but the notebook closes: waiting here, Orbit was stuck
    const stored = await Promise.race([chain.then(() => true), new Promise<boolean>((r) => setTimeout(() => r(false), 8000))])
    if (!stored) void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: 'Your last writing isn’t stored yet. Free some space on this device and keep Samut open: it keeps trying.', error: true }) }).catch(() => {})
    // sync folders: this notebook and the library saved to them (in the background)
    void import('../sync/folderSync').then((m) => m.syncAfterClose(doc.id))
    // kept ready natively (not for the classic editor): up to date as of now
    if (result.reason !== 'classic') warmAt.set(doc.id, Date.now())
    else warmAt.delete(doc.id)
    // toolbar items and Pencil / finger mode changed in the native toolbar's settings
    await keepTools(result.tools)
    if (result.pageId && !boards.has(doc.id)) await db.documents.update(doc.id, { lastPageId: result.pageId })
    if (result.reason.startsWith('open:')) {
      // "open:<docId>" or "open:<docId>#<pageId>" (a search result in another notebook)
      const [docId, at] = result.reason.slice(5).split('#')
      return { reason: 'open', docId, pageId: at || undefined }
    }
    if (result.reason === 'versions') return { reason: 'versions', pageId: result.pageId }
    // "go:<route>": the editor closed to show a page of the app (My handwriting's letters)
    if (result.reason.startsWith('go:')) return { reason: 'go', to: result.reason.slice(3), pageId: result.pageId }
    return { reason: result.reason === 'classic' ? 'classic' : 'back', pageId: result.pageId }
  } finally {
    openCount = Math.max(0, openCount - 1)
    opening = false
    void import('../sync/folderSync').then((m) => m.notebookClosed(doc.id))
  }
}

/** a whiteboard in the native editor (iPad: no web canvas) */
export async function openNativeBoard(board: Board, onRequest?: (req: NativeRequest) => Promise<CanvasObject[]>) {
  const objs = await boardIntoView(board.id)
  boards.set(board.id, board)
  try {
    return await openNativeEditor(boardDoc(board, boardSize(objs)), undefined, onRequest)
  } finally {
    boards.delete(board.id)
  }
}

function bytesToBase64(b: Uint8Array): string {
  let s = ''
  for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode(...b.subarray(i, i + 0x8000))
  return btoa(s)
}

/** My stickers for the native sticker panel: small previews (first frame for GIFs is fine: the panel shows them still) */
async function stickerList() {
  const list = await db.stickers.orderBy('createdAt').reverse().toArray()
  const out: Array<{ id: string; fileId: string; name: string; animated: boolean; thumb: string; width: number; height: number }> = []
  for (const st of list) {
    const f = await db.files.get(st.fileId)
    if (!f) continue
    try {
      const bmp = await createImageBitmap(f.blob)
      const k = Math.min(1, 160 / Math.max(bmp.width, bmp.height))
      const cv = document.createElement('canvas')
      cv.width = Math.max(1, Math.round(bmp.width * k))
      cv.height = Math.max(1, Math.round(bmp.height * k))
      cv.getContext('2d')!.drawImage(bmp, 0, 0, cv.width, cv.height)
      out.push({ id: st.id, fileId: st.fileId, name: st.name, animated: !!st.animated, thumb: cv.toDataURL('image/png').split(',')[1] ?? '', width: bmp.width, height: bmp.height })
    } catch {
      /* unreadable picture: skip */
    }
  }
  return out
}
