/*
 * The iPad app's native shell: the sidebar, Notebooks and Settings are drawn by the iPad itself (Swift), while
 * this web app stays underneath as the data and sync engine (the same code as Android and the web, so everything
 * keeps syncing). The web app sends the shell what to show ("shellState"); the shell sends back what the person
 * did ("shellCommand"). Screens that are not native yet are still the web pages, beside the native sidebar.
 */
import { useEffect, useRef } from 'react'
import { StateSender, memo } from './stateSender'
import { create } from 'zustand'
import { liveQuery } from 'dexie'
import type { Handwriting } from '../handwriting/types'
import { defaultHandwritingId, summary as hwSummary } from '../handwriting/store'
import { useNavigate } from 'react-router-dom'
import { db } from '../../db/db'
import type { CanvasObject, DocFolder, OrbitDocument, Settings } from '../../db/types'
import { toast } from '../../components/glass/toast'
import { storeImage } from '../../lib/files'
import { createBoard, createProject, createTask, deleteProject, deleteTask, getDayBoard, getSettings, setTaskDone, updateSettings, updateTask, duplicateDocument } from '../../db/repo'
import type { Board, CalendarEvent, DocVersion, Flashcard, RepeatRule, FocusSession, Playlist, Project, StudyVideo, Task, TrashItem, VideoCategory } from '../../db/types'
import { previewDays } from '../cards/cards'
import { cardsToSend } from '../cards/pace'
import { cardsInfo } from '../cards/summary'
import { recentLearned } from '../studyLog/studyLog'
import { emptyTrash, purgeTrash, restoreTrash, trashDocument } from '../../db/trash'
import { ORBIT, savePlannerEvent, shownCalendars, ownEvents, withDays, saveToDevice, refreshCalendars } from '../calendar/events'
import { deleteDeviceEvent } from '../calendar/device'
import { listEvents } from '../calendar/device'
import { fetchOEmbed, parseYouTubeId, watchUrl } from '../../lib/youtube'
import { ACCENTS, CUTE_ACCENTS, PAPER_PALETTES } from '../../lib/accent'
import { FONT_CHOICES } from '../../lib/fonts'
import { BREEDS } from '../pets/PetArt'
import { PAPER_COLORS, PAPER_PATTERNS } from '../../canvas/paper'
import { useToolbarSide, type ToolbarSide } from '../../canvas/toolbarPosition'
import { useOpenDocs } from '../docs/openDocs'
import { nativeFontFiles } from '../../lib/fonts'
import { useFocus } from '../../stores/focus'
import { remaining } from '../../lib/timer'
import { activeLayers, onAmbienceChange } from '../cafe/ambience'
import { patchFocusPrefs } from '../../lib/focusRooms'
import { nativeFocusAction, type NativeFocusCommand } from './nativeFocus'
import { createFolder, deleteFolder } from '../folders/folders'
import { downloadAgain, flushNotes, useSync, syncNow } from '../../sync/engine'
import { deleteMyAccount, signOut } from '../../sync/auth'
import { notebooksInCloud, onHeldChange, setNotebooksInCloud } from '../../sync/held'
import { setNoAccount } from '../../sync/noAccount'
import { isHere, stillComing } from '../../sync/bring'
import { isTester, keepPages } from '../plan/plan'
import { ACCOUNT_DELETE_READY } from '../../sync/backend'
import { adminFlag } from '../../sync/adminFlag'
import { checkFolders, chooseFolder, fillFolders, foldersOff, forgetFolderNotes, useFolders } from '../sync/folderSync'
import { writableTargets, savePlannerEvent as saveEv, deletePlannerEvent, useCalendars, connectDeviceCalendars, disconnectDeviceCalendars, setCalendarShown, setAccountShown, accountOf, loadCalendars } from '../calendar/events'
import { TOOLBAR_ITEM_LABEL } from '../../canvas/ToolbarCustomizer'
import { importAnyFile, importIntoDoc } from '../../pdf/ImportDialog'
import { useNativeEditorOpen } from '../nativeEditor/openState'
import { clearLeftImports, importOpened, opensFirst } from './openImport'
import { searchEverything } from '../../pdf/searchAll'
import type { ToolbarItem } from '../../db/types'
import { OrbitNative, handleWidgetOpen, isAndroidApp, isIosApp, readNativeFile } from '../../native'
import { widgetsDone } from '../../stores/widgetsFirst'
import { runWidgetActions, type WidgetAction } from './widgets'
import { ensureCopied } from '../../pdf/nativePdf'
import { nativeEditorAvailable, nativeEditorEnabled, setNativeEditorEnabled } from '../nativeEditor/flags'
import { backupFileName, deleteAllData, exportBackup, importBackup } from '../../lib/backup'
import { fromDateKey, newId, nowIso, toDateKey } from '../../lib/util'

/** the shell is on (the web app hides its own sidebar and leaves room for the native one) */
/** the native layout around the web page: the sidebar's width, or (Paper) the tab bar's height at the top */
export const useNativeShell = create<{ active: boolean; width: number; top: number; bottom: number; native: boolean }>(() => ({ active: false, width: 0, top: 0, bottom: 0, native: false }))

/** files from other apps (share, Open in, drop) waiting for the iPad to say where they go */
const incomingFiles = new Map<string, File>()
export function takeIncoming(f: File) {
  // an Anki deck (.apkg / .colpkg): straight to the flashcards preview sheet
  if (/\.(apkg|colpkg)$/i.test(f.name)) {
    void import('../cards/importFile').then(async (m) => {
      const preview = await m.previewCardsFile(f)
      void OrbitNative.shellReply({ json: JSON.stringify({ ...preview, kind: 'cardsPreview', fileKind: preview.kind }) })
    })
    return
  }
  const key = `in-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`
  incomingFiles.set(key, f)
  void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'incoming', key, name: f.name }) })
}

/** what a plain zip holds that can come in; null when the file isn't one (or is a deck or notebook itself) */
export async function filesInZip(f: File): Promise<Array<{ name: string; file: () => File }> | null> {
  if (!/\.zip$/i.test(f.name)) return null
  const { lookInZip, ownName } = await import('../../lib/zip')
  const zip = await lookInZip(new Uint8Array(await f.arrayBuffer()))
  if (zip.names.some((n) => /^collection\.anki/.test(n))) {
    const name = f.name.replace(/\.zip$/i, '.apkg')
    return [{ name, file: () => new File([f], name) }]
  }
  const type = (n: string) => (/\.pdf$/i.test(n) ? 'application/pdf' : /\.jpe?g$/i.test(n) ? 'image/jpeg' : /\.(png|heic|webp)$/i.test(n) ? `image/${n.split('.').pop()!.toLowerCase()}` : '')
  const paths = zip.names.filter((n) => /\.(pdf|docx?|pptx?|jpe?g|png|heic|webp|orbit|goodnotes|note|apkg|colpkg)$/i.test(n))
  // one of our own notebooks, sent as a zip
  if (paths.length === 1 && /\.orbit$/i.test(paths[0])) return null
  if (!paths.length && (await import('../../import/orbitFile').then((m) => m.mayBeOrbitFile(f)))) return null
  if (!paths.length) throw new Error('Nothing in this zip can come in (PDFs, pictures, Word and PowerPoint files, notebooks)')
  return paths.map((p) => ({ name: ownName(p), file: () => new File([zip.read(p) as BlobPart], ownName(p), { type: type(p) }) }))
}

/** bring one file in as the import sheet asked: into the open notebook, or as its own notebook / board */
async function bringIn(f: File, c: Record<string, unknown>): Promise<string> {
  const str = (k: string) => (typeof c[k] === 'string' ? (c[k] as string) : '')
  // an Anki deck chosen under Notebooks: it's flashcards
  if (/\.(apkg|colpkg)$/i.test(f.name)) {
    takeIncoming(f)
    return ''
  }
  // a plain zip (a folder from Google Drive…): every PDF, picture, Office file and notebook in it, one by one
  const inside = await filesInZip(f)
  if (inside) {
    let last = ''
    const missed: string[] = []
    let why: unknown
    // (added after a page, the last goes in first: they end up in order)
    for (const x of str('as') === 'into' && str('where') !== 'before' && str('where') !== 'end' ? inside.reverse() : inside)
      try {
        last = (await bringIn(x.file(), c)) || last
      } catch (e) {
        // (one that can't be read doesn't stop the others)
        missed.push(x.name)
        why ??= e
      }
    if (missed.length === inside.length) throw why
    if (missed.length) void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: `Couldn’t read ${missed.join(', ')}` }) })
    return last
  }
  if (str('as') === 'into' && str('docId')) {
    const r = await importIntoDoc(f, str('docId'), str('pageId'), (str('where') || 'after') as 'after')
    // the notebook is open: it shows the new pages and goes to the first one
    window.dispatchEvent(new CustomEvent('orbit:doc-pages', { detail: { docId: r.doc.id, focus: r.firstPageId } }))
    return ''
  }
  const r = await importAnyFile(f, str('folderId') || undefined, { as: (str('as') || 'notebook') as 'notebook', projectId: str('projectId') })
  if (!r.board && !/\.(orbit|samut)$/i.test(f.name)) await keepPages(r.doc, Number(c.maxPages) || 0)
  return r.board ? `/board/${r.board.id}` : `/doc/${r.doc.id}`
}

import { backupChanged, backupLong, backupMissed, backupPlan, dailyBackup, resumeBackups, setBackupPlan } from '../backup/folderBackup'
import { parseTaskEntry } from '../tasks/quickEntry'
import { restoreVersion, snapshotDoc, versionList } from '../versions/versions'

const SHELL_OFF_KEY = 'orbit-native-shell-off'
export function nativeShellAvailable() {
  // the iPad only: on Android every page, the tabs and Notebooks included, is drawn by the web app (src/app/paper)
  return isIosApp && nativeEditorAvailable()
}
export function nativeShellEnabled() {
  try {
    // the iPad app is native all the way (no web layout to switch to)
    return nativeShellAvailable()
  } catch {
    return false
  }
}
export function setNativeShellEnabled(on: boolean) {
  try {
    if (on) localStorage.removeItem(SHELL_OFF_KEY)
    else localStorage.setItem(SHELL_OFF_KEY, '1')
  } catch {
    /* ignore */
  }
  location.reload()
}

/** the look of the app right now, read from the CSS the themes set (so every theme and colour carries over);
 * each colour is resolved by the browser (rgb() / color(srgb …)), never sent as var() or color-mix() */
let probe: HTMLDivElement | null = null
/** Android's web view kept the first colour read from the one probe for every later read (all of the theme came
 * out as the background): a fresh element per colour, drawn into a pixel so oklab / color-mix come out as rgb() */
let pixel: CanvasRenderingContext2D | null = null
function androidColor(k: string): string {
  const el = document.createElement('div')
  el.style.cssText = `position:absolute;width:0;height:0;overflow:hidden;pointer-events:none;color:var(${k})`
  document.body.appendChild(el)
  const v = getComputedStyle(el).color
  el.remove()
  try {
    if (!pixel) {
      const cv = document.createElement('canvas')
      cv.width = cv.height = 1
      pixel = cv.getContext('2d', { willReadFrequently: true })
    }
    if (!pixel) return v
    pixel.clearRect(0, 0, 1, 1)
    pixel.fillStyle = v
    pixel.fillRect(0, 0, 1, 1)
    const [r, g, b, a] = pixel.getImageData(0, 0, 1, 1).data
    return a === 255 ? `rgb(${r}, ${g}, ${b})` : `rgba(${r}, ${g}, ${b}, ${(a / 255).toFixed(3)})`
  } catch {
    return v
  }
}

export function themeTokens() {
  if (!probe) {
    probe = document.createElement('div')
    probe.style.cssText = 'position:absolute;width:0;height:0;overflow:hidden;pointer-events:none'
    document.body.appendChild(probe)
  }
  const c = (k: string) => {
    if (isAndroidApp) return androidColor(k)
    probe!.style.color = `var(${k})`
    return getComputedStyle(probe!).color
  }
  const el = document.documentElement
  return {
    dark: el.classList.contains('dark'),
    style: el.dataset.uiStyle ?? 'original',
    paper: el.dataset.paper ?? '',
    bg: c('--bg'),
    text: c('--text'),
    text2: c('--text-2'),
    text3: c('--text-3'),
    panel: c('--glass-solid'),
    separator: c('--separator'),
    hover: c('--hover'),
    accent: c('--accent'),
    onAccent: c('--on-accent'),
    accentText: c('--accent-text'),
    accentSoft: c('--accent-soft'),
    paperDark: el.dataset.paper ? c('--paper-dark') : '',
    // the whole palette, for the Paper planner layout (folder tabs in the palette's colours)
    paperSet: (() => {
      const k = (el.dataset.paper || 'muted') as keyof typeof PAPER_PALETTES
      const p = PAPER_PALETTES[k] ?? PAPER_PALETTES.muted
      return { dark: p.dark, mid: p.mid, light: p.light, sand: p.sand, ink: p.ink, inkDark: p.inkDark }
    })(),
    paperMid: el.dataset.paper ? c('--paper-mid') : '',
    paperLight: el.dataset.paper ? c('--paper-light') : '',
    paperSand: el.dataset.paper ? c('--paper-sand') : '',
    serif: el.classList.contains('ui-paper'),
    rounded: el.classList.contains('cute'),
    reduceMotion: el.classList.contains('reduce-motion'),
    reduceTransparency: el.classList.contains('reduce-transparency'),
  }
}

function docSummary(d: OrbitDocument) {
  const p = d.pages[0]
  const at = d.lastPageId ? d.pages.findIndex((x) => x.id === d.lastPageId) : -1
  return {
    id: d.id,
    title: d.title,
    kind: d.kind,
    folderId: d.folderId ?? '',
    favorite: !!d.favorite,
    locked: !!d.locked,
    updatedAt: d.updatedAt,
    pages: d.pages.length,
    page: at >= 0 ? at + 1 : 1,
    paper: d.paper,
    planner: !!d.isPlanner,
    pageIds: d.pages.map((x) => x.id),
    firstId: d.pages[0]?.id ?? '',
    first: p
      ? {
          kind: p.source.kind,
          fileId: p.source.kind === 'pdf' ? (p.source.fileId ?? d.fileId ?? '') : '',
          index: p.source.kind === 'pdf' ? p.source.index : 0,
          template: p.source.kind === 'template' ? p.source.template : '',
          w: p.width,
          h: p.height,
        }
      : null,
  }
}

function settingsSummary(s: Settings) {
  return {
    uiStyle: s.uiStyle ?? (s.cute ? 'cute' : 'original'),
    paperPalette: s.paperPalette ?? '',
    theme: s.theme,
    accent: s.accent,
    cuteAccent: s.cuteAccent ?? 'pink',
    headingFont: s.headingFont ?? 'default',
    bodyFont: s.bodyFont ?? 'default',
    pets: s.pets ?? [],
    reduceMotion: s.reduceMotion,
    reduceTransparency: s.reduceTransparency,
    inputMode: s.inputMode,
    pressure: s.pressure,
    snapToGrid: s.snapToGrid,
    paperColor: s.defaultPaper.color,
    paperPattern: s.defaultPaper.pattern,
    phoneUiSize: s.phoneUiSize ?? 'medium',
    nativeEditor: nativeEditorEnabled(),
    toolbarSide: useToolbarSide.getState().side,
  }
}

/** still pictures of every pet for the native pet picker (drawn once, after the shell starts) */
const petThumbs: Record<string, string> = {}
let shellSearchRun = 0
let coverQueue: Promise<void> = Promise.resolve()
/** covers whose PDF or picture isn't on this device yet (notebook → its cover's key): drawn when it has come */
const coversWaiting = new Map<string, string>()
/** one at a time, after the app has settled (many canvases at once strain the web view's graphics) */
function drawCover(id: string, key: string) {
  coverQueue = coverQueue.then(async () => {
    await new Promise((r) => setTimeout(r, 120))
    const d = await db.documents.get(id)
    const p = d?.pages[0]
    if (!d || !p) return
    try {
      // (its items first: a cover of ink and pictures needs no tasks, notes or other notebooks read)
      const items = (await db.canvasObjects.where('ownerId').equals(`${d.id}:${p.id}`).toArray()) as CanvasObject[]
      const pdf = p.source.kind === 'pdf' ? (p.source.fileId ?? d.fileId) : undefined
      if (pdf && !(await isHere(pdf))) return void coversWaiting.set(id, key)
      coversWaiting.delete(id)
      const { renderPageImage } = await import('../../pdf/export')
      const { canvasData } = await import('../nativeEditor/snapshots')
      const cv = await renderPageImage(d, p, await canvasData(d, items), Math.min(0.6, 300 / Math.max(1, p.width)), { annotations: true, background: true }, items)
      const data = cv.toDataURL('image/jpeg', 0.75).split(',')[1] ?? ''
      cv.width = cv.height = 0
      void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'cover', id: d.id, key, data }) })
    } catch {
      /* the plain cover stays */
    }
  })
}
let coversSoon: ReturnType<typeof setTimeout> | undefined
if (typeof window !== 'undefined')
  window.addEventListener?.('orbit:file-here', () => {
    if (!coversWaiting.size) return
    clearTimeout(coversSoon)
    coversSoon = setTimeout(() => {
      for (const [id, key] of [...coversWaiting]) drawCover(id, key)
    }, 1500)
  })

/** the toolbar's colours (the active palette of pens and of highlighters), edited in Settings */
async function toolColors() {
  const { loadToolOptions } = await import('../../canvas/store')
  const o = loadToolOptions()
  const of = (k: 'ink' | 'highlighter') => o.paletteSets[k].find((x) => x.id === o.activeSet[k])?.colors ?? o.palettes[k]
  return { ink: of('ink'), highlighter: of('highlighter'), toolbar: o.toolbarColor ?? '', toolbarInk: o.toolbarInk ?? '', headerColor: o.headerColor ?? '', headerInk: o.headerInk ?? '', barItems: o.barItems ?? {}, tabMode: o.tabMode ?? '', barStyle: o.barStyle ?? '' }
}
let toolColorsCache: Awaited<ReturnType<typeof toolColors>> = { ink: [], highlighter: [], toolbar: '', toolbarInk: '', headerColor: '', headerInk: '', barItems: {}, tabMode: '', barStyle: '' }

const OPTIONS = {
  accents: Object.entries(ACCENTS).map(([k, a]) => ({ k, label: a.label, color: a.accent })),
  cute: Object.entries(CUTE_ACCENTS).map(([k, a]) => ({ k, label: a.label, color: a.accent })),
  paper: [{ k: '', label: 'Classic', dark: '#b5532d', mid: '#e8dcc8', light: '#f4efe4', sand: '#d9c7a7' }, ...Object.entries(PAPER_PALETTES).map(([k, p]) => ({ k, label: p.label, dark: p.dark, mid: p.mid, light: p.light, sand: p.sand }))],
  fonts: FONT_CHOICES.map((f) => ({ k: f.id, label: f.label })),
  pets: BREEDS.map((b) => ({ k: b.id, label: b.label, species: b.species })),
  paperColors: PAPER_COLORS.map((c) => ({ k: c.value, label: c.label })),
  paperPatterns: PAPER_PATTERNS.map((c) => ({ k: c.value, label: c.label })),
}

const b64 = (blob: Blob) =>
  new Promise<string>((res, rej) => {
    const r = new FileReader()
    r.onload = () => res(String(r.result).split(',')[1] ?? '')
    r.onerror = () => rej(r.error)
    r.readAsDataURL(blob)
  })

/** mounted once in the app: starts the native shell on the iPad and keeps it up to date */
let restoredLastRoute = false

/** a day's page as a native notebook (dotted, in the "Day pages" folder): the iPad's day page and Today canvas */
/** commands that say why when they fail */
const FAILED: Record<string, string> = {
  backup: 'The backup couldn’t be made',
  deleteAccount: 'The account couldn’t be deleted',
  keepIn: 'The folder couldn’t be used',
  restore: 'Restore failed, nothing was replaced',
  exportFolder: 'The folder couldn’t be exported',
  newNotebook: 'The notebook couldn’t be made',
  duplicateDoc: 'The notebook couldn’t be copied',
  deleteDoc: 'It couldn’t be moved to the Recycle Bin',
  deleteFolder: 'The folder couldn’t be deleted',
  restoreTrash: 'It couldn’t be put back',
  restoreVersion: 'That version couldn’t be put back',
  saveEvent: 'The event couldn’t be saved',
  handwritingSave: 'Your handwriting couldn’t be saved',
}

const makingDay = new Map<string, Promise<OrbitDocument>>()
export function getDayNotebook(date: string): Promise<OrbitDocument> {
  // (tapped twice: one notebook, not two)
  const busy = makingDay.get(date)
  if (busy) return busy
  const p = makeDayNotebook(date).finally(() => makingDay.delete(date))
  makingDay.set(date, p)
  return p
}
async function makeDayNotebook(date: string) {
  const plan = await db.dayPlans.get(date)
  if (plan?.docId) {
    const d = await db.documents.get(plan.docId)
    if (d) return d
  }
  let folder = (await db.folders.toArray()).find((f) => f.name === 'Day pages' && !f.parentId)
  if (!folder) folder = await createFolder('Day pages', undefined, '#8e8e93')
  const now = nowIso()
  const { format } = await import('date-fns')
  const doc: OrbitDocument = {
    id: newId(),
    title: `Day · ${format(fromDateKey(date), 'EEE d MMM yyyy')}`,
    kind: 'notebook',
    pages: Array.from({ length: 3 }, () => ({ id: newId(), source: { kind: 'template' as const, template: 'dotted' as const }, width: 595, height: 842, rotation: 0 })),
    favorite: false,
    paper: 'white',
    isPlanner: false,
    folderId: folder.id,
    createdAt: now,
    updatedAt: now,
  }
  await db.transaction('rw', db.documents, db.dayPlans, async () => {
    await db.documents.add(doc)
    // the rest of the day stays (what was learned, notes, the board)
    await db.dayPlans.put({ priorityTaskIds: [], notes: '', ...(await db.dayPlans.get(date)), date, docId: doc.id, updatedAt: now })
  })
  return doc
}

export function useNativeShellBridge() {
  // react-router gives a new navigate on every page change: keep the latest in a ref, so the bridge starts once
  // (restarting it on each change also re-ran "back to where you were", which bounced Today away)
  const navigate = useNavigate()
  const navRef = useRef(navigate)
  navRef.current = navigate
  useEffect(() => {
    const nav = (to: string) => navRef.current(to)
    /** the notebook before is closed for good (its last writing saved, its page left): opening another one while
     *  that was still going on was undone by its step back, so nothing opened */
    const closed = async (id?: string) => {
      const here = () => location.hash.split('?')[0]
      const waiting = () => (isIosApp ? here().startsWith('#/doc/') : !!id && here() === `#/doc/${id}`)
      for (let i = 0; i < 200 && waiting() && !useNativeEditorOpen.getState().open; i++) await new Promise((r) => setTimeout(r, 50))
    }
    /** one file: its notebook opens blank at once, and fills when the file is in */
    const importFirst = (name: string, file: () => Promise<File>, c: Record<string, unknown>) =>
      importOpened(name, file, c, async (id) => {
        nav(`/doc/${id}`)
        // (on screen, or after a few seconds anyway)
        for (let i = 0; i < 60 && !useNativeEditorOpen.getState().shown; i++) await new Promise((r) => setTimeout(r, 100))
      })
    const importFailed = (name: string, e: unknown) => void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: `${name}: ${e instanceof Error ? e.message : String(e)}` }) })
    if (!nativeShellEnabled()) return
    // where you were last time (a section, not a notebook): Orbit opens there again
    const LAST = 'orbit-shell-last-route'
    const here = location.hash.replace(/^#/, '').split('?')[0] || '/'
    const last = localStorage.getItem(LAST)
    if (!restoredLastRoute && here === '/' && last && last !== '/' && !/^\/(doc|board)\//.test(last)) nav(last)
    restoredLastRoute = true
    const remember = () => {
      const r = location.hash.replace(/^#/, '').split('?')[0] || '/'
      if (!/^\/(doc|board)\//.test(r)) localStorage.setItem(LAST, r)
    }
    window.addEventListener('hashchange', remember)
    let docs: OrbitDocument[] = []
    let folders: DocFolder[] = []
    let settings: Settings | null = null
    let tasks: Task[] = []
    let projects: Project[] = []
    let sessions: FocusSession[] = []
    let videos: StudyVideo[] = []
    let cats: VideoCategory[] = []
    let playlists: Playlist[] = []
    // (the lists only: a deleted notebook's items and a version's packed copy stay in the database)
    let trash: Pick<TrashItem, 'id' | 'kind' | 'name' | 'deletedAt'>[] = []
    let versions: Pick<DocVersion, 'id' | 'at' | 'pages' | 'changed'>[] = []
    let boards: Board[] = []
    let cards: Flashcard[] = []
    let handwritings: Handwriting[] = []
    let learned: { date: string; items: string[] }[] = []
    let storage = 0
    let pending = 0
    let pendingAway = 0
    let started = false
    let notOwner = false
    let nativeFontsFor = ''
    let nativeFonts: { heading: Record<string, string> | null; body: Record<string, string> | null } = { heading: null, body: null }
    const sender = new StateSender()
    // parts made again only when what they come from changed
    const themeOnce = memo<Record<string, unknown>>()
    const focusOnce = memo<Record<string, unknown>>()
    const docsOnce = memo<ReturnType<typeof docSummary>[]>()
    const tasksOnce = memo<Record<string, unknown>[]>()
    const sessionsOnce = memo<Record<string, unknown>[]>()
    const videosOnce = memo<Record<string, unknown>[]>()
    const handsOnce = memo<ReturnType<typeof hwSummary>[]>()
    const cardsOnce = memo<Record<string, unknown>[]>()
    const cardsInfoOnce = memo<ReturnType<typeof cardsInfo>>()
    const optionsOnce = memo<Record<string, unknown>>()
    // Version history: only the versions of the notebook being looked at (each holds a packed copy of the whole
    // notebook, and all of them were read at every start)
    let versionsFor = ''
    let versionsSub: { unsubscribe: () => void } | undefined
    /** true when a list is on its way (the page shows with it, not empty first) */
    const watchVersions = () => {
      const id = location.hash.startsWith('#/versions') ? (new URLSearchParams(location.hash.split('?')[1] ?? '').get('doc') ?? '') : ''
      if (id === versionsFor) return false
      versionsSub?.unsubscribe()
      versionsSub = undefined
      versionsFor = id
      versions = []
      if (!id) return false
      versionsSub = liveQuery(() => versionList(id)).subscribe(
        (x) => ((versions = x), push()),
        () => push(),
      )
      return true
    }
    let retries = 0
    // "Access requests" in Settings is only for the admin
    const isAdmin = adminFlag(async () => {
      const b = (await import('../../sync/backend')).getBackend()
      if (!b?.isAdmin) return false
      return b.isAdmin()
    }, () => push())
    const push = () => {
      cancelAnimationFrame(pending)
      window.clearTimeout(pendingAway)
      // (not on screen: no frames are drawn, but the widgets still want to know)
      const soon = (f: () => void) => {
        // (nor while the start screen covers this: the native pages came late)
        if (!started || document.visibilityState === 'hidden') pendingAway = window.setTimeout(f, started ? 50 : 0)
        else pending = requestAnimationFrame(f)
      }
      soon(() => {
        // (a version list on its way: this comes again with it)
        if (!settings || watchVersions()) return
        const timer = useFocus.getState().timer
        // the chosen app fonts' files, for the native screens (worked out once per choice)
        const fontKey = `${settings.headingFont ?? ''}|${settings.bodyFont ?? ''}`
        if (fontKey !== nativeFontsFor) {
          nativeFontsFor = fontKey
          const [heading, body] = [settings.headingFont, settings.bodyFont]
          void Promise.all([nativeFontFiles(heading), nativeFontFiles(body)]).then(([h, b]) => {
            nativeFonts = { heading: h, body: b }
            push()
          })
        }
        const look = themeTokens()
        const state = {
          theme: themeOnce([JSON.stringify(look), nativeFonts], () => ({ ...look, fonts: nativeFonts })),
          route: location.hash.replace(/^#/, '').split('?')[0] || '/',
          docs: docsOnce([docs], () => docs.map(docSummary)),
          folders: folders.map((f) => ({ id: f.id, name: f.name, color: f.color, parentId: f.parentId ?? '' })),
          open: useOpenDocs.getState().ids,
          // (the iPad counts down from here by itself: sent again only when the timer changes)
          focus: focusOnce([timer.status, timer.mode, timer.plannedMs, timer.accumulatedMs, timer.segmentStartedAt], () => {
            const at = Date.now()
            return { status: timer.status, mode: timer.mode, leftMs: remaining(timer, at), at }
          }),
          settings: settingsSummary(settings),
          tasks: tasksOnce([tasks], () => tasks.filter((t) => t.status !== 'cancelled').map((t) => ({ id: t.id, title: t.title, status: t.status, priority: t.priority, dueDate: t.dueDate ?? '', dueTime: t.dueTime ?? '', projectId: t.projectId ?? '', subject: t.subject ?? '', completedAt: t.completedAt ?? '', subtasks: t.subtasks.length, subtasksDone: t.subtasks.filter((x) => x.done).length, subtaskList: t.subtasks, repeat: t.recurrence ? `${t.recurrence.freq}:${t.recurrence.interval}` : '', repeatDays: t.recurrence?.days?.join(',') ?? '', scheduledStart: t.scheduledStart ?? 0, estimate: t.estimateMinutes ?? 0, updatedAt: t.updatedAt, tags: t.tags ?? [], doc: t.documentId ?? '', page: t.pageId ?? '', review: t.reviewStep ?? -1, forExam: t.description?.startsWith('exam:') ? t.description.slice(5) : '' }))),
          projects: projects.map((p) => ({ id: p.id, name: p.name, color: p.color, icon: p.icon, status: p.status, targetDate: p.targetDate ?? '', description: p.description })),
          sessions: sessionsOnce([sessions], () => sessions.map((x) => ({ id: x.id, note: x.note ?? '', cafe: !!x.cafe, drink: x.cafe?.drink ?? '', date: x.date, mode: x.mode, elapsedMs: x.elapsedMs, startedAt: x.startedAt, endedAt: x.endedAt, subject: x.subject ?? '', taskId: x.taskId ?? '', projectId: x.projectId ?? '', status: x.status }))),
          videos: videosOnce([videos], () => videos.map((v) => ({ id: v.id, videoId: v.videoId, title: v.title, channel: v.channel, categoryId: v.categoryId ?? '', favorite: v.favorite, sample: v.sample, durationSec: v.durationSec ?? 0, createdAt: v.createdAt }))),
          // flashcards (ShellCards.swift): each with its answers' gaps in days, for the study buttons
          // Study log (ShellStudyLog.swift): what was learned, the last two weeks
          learned,
          // My handwriting (docs/handwriting.md): the list, without strokes (handwritingGet sends one whole)
          handwritings: handsOnce([handwritings, defaultHandwritingId()], () => handwritings.map(hwSummary)),
          // due ones first, so a big (Anki) library still sends everything there is to study today
          cards: cardsOnce([cards, cards.length > 3000 ? toDateKey() : ''], () =>
            cardsToSend(cards, 3000)
              .map((c) => ({ id: c.id, deck: c.deck, front: c.front.slice(0, 600), back: c.back.slice(0, 1200), due: c.due, reps: c.reps, interval: c.interval, lapses: c.lapses, ease: c.ease, created: c.createdAt, reviewedOn: c.reviewedOn ?? '', next: previewDays(c), img: (c.frontImages?.length ?? 0) + (c.backImages?.length ?? 0), fi: c.frontImages ?? [], bi: c.backImages ?? [], au: c.audio ?? [], src: c.source ?? '', cover: c.cover ?? null, started: c.startedOn ?? '', doc: c.documentId ?? '', page: c.documentId ? (c.pageId ?? '') : '' })),
          ),
          // Today's flashcards and the exams (docs/flashcards.md)
          cardsInfo: cardsInfoOnce([cards, tasks, toDateKey(), settings.newCardsPerDay], () => cardsInfo(cards, tasks, new Date(), settings?.newCardsPerDay)),
          // each deck's study options (ShellCardOptions.swift)
          cardStudy: settings.cardStudy ?? {},
          categories: cats.map((c) => ({ id: c.id, name: c.name })),
          playlists: playlists.map((p) => ({ id: p.id, name: p.name, videoIds: p.videoIds, favorite: p.favorite })),
          trash,
          versions: (() => {
            // the notebook whose history is shown: /versions?doc=<id>
            const d = docs.find((x) => x.id === versionsFor)
            return { docId: versionsFor, title: d?.title ?? '', list: versions }
          })(),
          backupPlan: backupPlan(),
          boards: boards.map((b) => ({ id: b.id, name: b.name, updatedAt: b.updatedAt, plannerDate: b.plannerDate ?? '', favorite: b.favorite })),
          focusPrefs: { ...settings.focus },
          focusLink: { taskId: timer.taskId ?? '', subject: timer.subject ?? '', planned: timer.plannedMs, focusCount: timer.focusCount, projectId: timer.projectId ?? '', note: timer.note ?? '', sessionId: timer.sessionId ?? '', ambience: activeLayers() },
          video: { id: useFocus.getState().videoId ?? '', queue: useFocus.getState().queue },
          account: (() => {
            const y = useSync.getState()
            return { admin: isAdmin(y.user?.id), id: y.user?.id ?? '', tester: isTester(y.user),  canDelete: ACCOUNT_DELETE_READY, email: y.user?.email ?? '', state: y.state, pending: y.pending, lastSync: y.lastSync ?? 0, error: y.error ?? '', used: y.space?.used ?? 0, cap: y.space?.cap ?? 0, noCloud: y.space?.cap === 0, noRoom: y.noRoom }
          })(),
          // Settings › Where your notes are kept
          keep: { ...useFolders.getState(), cloud: notebooksInCloud() },
          eventTargets: writableTargets(),
          calendars: (() => {
            const c = useCalendars.getState()
            return { connected: c.connected, access: c.access ?? '', accounts: c.accounts, list: c.calendars.map((x) => ({ id: x.id, title: x.title, color: x.color, account: accountOf(x), shown: !c.hidden.includes(x.id) })) }
          })(),
          toolColors: toolColorsCache,
          toolbar: { items: settings.toolbar, all: Object.entries(TOOLBAR_ITEM_LABEL).map(([k, label]) => ({ k, label })) },
          projectsFull: projects.map((p) => ({ id: p.id, notes: p.notes, startDate: p.startDate ?? '', milestones: p.milestones.map((m) => ({ id: m.id, title: m.title, dueDate: m.dueDate ?? '', done: m.done })) })),
          options: optionsOnce([Object.keys(petThumbs).length], () => ({ ...OPTIONS, pets: OPTIONS.pets.map((p) => ({ ...p, thumb: petThumbs[p.k] ?? '' })) })),
          storage,
          timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone,
          nativeEditorAvailable: nativeEditorAvailable(),
          // pages that show the time or the day (Today, the planner's now line) draw again when it has moved on, 5 minutes at a time
          clock: Math.floor(Date.now() / 300_000),
        }
        if (notOwner) return
        if (!started) {
          started = true
          const json = sender.whole(state)
          // another Orbit window already has the native layout: this one keeps the web layout
          void OrbitNative.shellStart({ json }).then((r) => {
            if (r && r.owner === false) notOwner = true
            // opened from a Home Screen widget: there now
            else handleWidgetOpen((w) => void run({ cmd: 'widgetOpen', ...w }))
          })
          return
        }
        // Android reads the whole state every time; the iPad only what changed (nothing changed: nothing is sent)
        const json = isIosApp ? sender.changes(state) : JSON.stringify(state)
        if (!json) return
        const sent = OrbitNative.shellState({ json })
        if (!isIosApp) return
        // it couldn't take it in (its window wasn't there yet): everything again, a few times soon, else with the next change
        const missed = () => {
          sender.forget()
          if (retries++ < 5) setTimeout(push, 250)
        }
        void sent.then((x) => (x && x.ok === false ? missed() : (retries = 0)), missed)
      })
    }
    const subs = [
      liveQuery(() => db.documents.toArray()).subscribe((d) => ((docs = d), push())),
      liveQuery(() => db.folders.toArray()).subscribe((f) => ((folders = f), push())),
      liveQuery(() => getSettings()).subscribe((s) => ((settings = s), push())),
      liveQuery(() => db.tasks.toArray()).subscribe((x) => ((tasks = x), push())),
      liveQuery(() => db.projects.toArray()).subscribe((x) => ((projects = x), push())),
      liveQuery(() => db.focusSessions.where('startedAt').above(Date.now() - 120 * 86_400_000).toArray()).subscribe((x) => ((sessions = x), push())),
      liveQuery(() => db.videos.toArray()).subscribe((x) => ((videos = x), push())),
      liveQuery(() => db.videoCategories.toArray()).subscribe((x) => ((cats = x), push())),
      liveQuery(() => db.playlists.toArray()).subscribe((x) => ((playlists = x), push())),
      liveQuery(() => db.cards.toArray()).subscribe((x) => ((cards = x), push())),
      liveQuery(() => db.handwritings.orderBy('updatedAt').reverse().toArray()).subscribe((x) => ((handwritings = x), push())),
      liveQuery(() => recentLearned(14)).subscribe((x) => ((learned = x), push())),
      liveQuery(() => db.trash.toArray().then((l) => l.map(({ id, kind, name, deletedAt }) => ({ id, kind, name, deletedAt })))).subscribe((x) => ((trash = x), push())),
      liveQuery(() => db.boards.orderBy('updatedAt').reverse().limit(60).toArray()).subscribe((x) => ((boards = x), push())),
    ]
    const unOpen = useOpenDocs.subscribe(push)
    const unSide = useToolbarSide.subscribe(push)
    const unSync = useSync.subscribe((a, b) => { if (a.state !== b.state || a.pending !== b.pending || a.user?.email !== b.user?.email || a.lastSync !== b.lastSync || a.space !== b.space || a.noRoom !== b.noRoom) push() })
    const unCal = useCalendars.subscribe(push)
    const unKeep = useFolders.subscribe(push)
    const unHeld = onHeldChange(push)
    // a study day missed: its tasks move to the days left before the exam
    let unExams = () => {}
    let gone = false
    void import('../studyPlan/autoCatchUp').then((m) => !gone && (unExams = m.startExamCatchUp()))
    // once a day: notebooks changed since their last backup go to the backup folders (if any are on)
    dailyBackup()
    resumeBackups()
    void clearLeftImports().catch(() => {})
    if (sessionStorage.getItem('samut-folder-off')) {
      sessionStorage.removeItem('samut-folder-off')
      setTimeout(() => toast('Your backup is restored. Syncing with your cloud is off now. Turn it on again in Settings › Sync & backup.', 'info', { duration: 12000 }), 2500)
    }
    void loadCalendars()
    void toolColors().then((c) => ((toolColorsCache = c), push()))
    void (async () => {
      const { petThumb } = await import('../nativeEditor/petArt')
      for (const b of BREEDS) {
        if (petThumbs[b.id]) continue
        petThumbs[b.id] = await petThumb(b.id).catch(() => '')
      }
      push()
    })()
    let lastStatus = ''
    const unFocus = useFocus.subscribe((s) => {
      // the shell runs its own clock; only changes of state are sent
      const k = `${s.timer.status}|${s.timer.mode}|${s.timer.plannedMs}|${s.timer.accumulatedMs}|${s.timer.segmentStartedAt ?? ''}|${s.timer.taskId ?? ''}|${s.timer.projectId ?? ''}|${s.timer.note ?? ''}|${s.timer.subject ?? ''}|${s.videoId ?? ''}|${s.queue.length}`
      if (k !== lastStatus) ((lastStatus = k), push())
    })
    const unSounds = onAmbienceChange(push)
    // the theme can change without a settings change (system light/dark)
    const mo = new MutationObserver(push)
    mo.observe(document.documentElement, { attributes: true, attributeFilter: ['class', 'data-paper', 'style', 'data-ui-style'] })
    const onHash = () => push()
    window.addEventListener('hashchange', onHash)
    // back in Orbit (maybe the next morning): the day may be another one
    const onShown = () => document.visibilityState === 'visible' && push()
    document.addEventListener('visibilitychange', onShown)
    // Orbit left open past midnight: today's cards, plans and counts are the new day's
    let midnight = 0
    const nextDay = () => {
      const d = new Date()
      midnight = window.setTimeout(() => (push(), nextDay()), new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1, 0, 0, 2).getTime() - d.getTime())
    }
    nextDay()
    navigator.storage?.estimate?.().then((e) => ((storage = e.usage ?? 0), push()))

    const run = async (c: Record<string, unknown>) => {
      const s = (k: string) => String(c[k] ?? '')
      switch (c.cmd) {
        case 'layout':
          useNativeShell.setState({ active: !!c.active, width: Number(c.width) || 0, top: Number(c.top) || 0, bottom: Number(c.bottom) || 0, native: !!c.native })
          break
        case 'nav':
          nav(s('to') || '/')
          break
        case 'openDoc':
          // the same notebook again while it is still closing (its last writing being saved): once it has
          await closed(s('id'))
          nav(`/doc/${s('id')}${c.pageId ? `?pageId=${s('pageId')}` : ''}`)
          break
        case 'todayCanvas':
          nav(`/doc/${(await getDayNotebook(toDateKey())).id}`)
          break
        case 'addToday':
          // "lab report fri 3pm" lands on Friday, as it does in Tasks; without a date it's for today
          if (s('title').trim()) {
            const e = parseTaskEntry(s('title'))
            await createTask({ title: e.title, dueDate: e.dueDate ?? toDateKey(), ...(e.dueTime ? { dueTime: e.dueTime } : {}), ...(e.recurrence ? { recurrence: e.recurrence } : {}) })
            if (e.dueDate && e.dueDate !== toDateKey())
              void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: `Added for ${new Date(`${e.dueDate}T12:00`).toLocaleDateString(undefined, { weekday: 'long', day: 'numeric', month: 'long' })}` }) })
          }
          break
        case 'import':
          nav('/documents?import=1')
          break
        case 'newNotebook': {
          const now = nowIso()
          // the size, paper and landscape chosen in the iPad's New notebook sheet
          const { paperSize } = await import('../../pdf/pageSizes')
          const ps = paperSize(s('size') || 'a4')
          const land = !!c.landscape
          const w = land ? ps.h : ps.w
          const h = land ? ps.w : ps.h
          const doc: OrbitDocument = {
            id: newId(),
            title: s('title').trim() || 'Untitled notebook',
            kind: 'notebook',
            pages: Array.from({ length: Math.max(1, Math.min(200, Number(c.count) || 10)) }, () => ({ id: newId(), source: { kind: 'template' as const, template: (s('template') || 'lined') as 'lined' }, width: w, height: h, rotation: 0 })),
            favorite: false,
            paper: (s('paper') || settings?.defaultPaper.color || 'white') as OrbitDocument['paper'],
            isPlanner: false,
            folderId: s('folderId') || undefined,
            createdAt: now,
            updatedAt: now,
          }
          await db.documents.add(doc)
          await closed()
          nav(`/doc/${doc.id}`)
          break
        }
        case 'renameDoc':
          await db.documents.update(s('id'), { title: s('title').trim() || 'Untitled', updatedAt: nowIso() })
          break
        case 'favoriteDoc':
          await db.documents.update(s('id'), { favorite: !!c.on, updatedAt: nowIso() })
          break
        case 'moveDoc':
          await db.documents.update(s('id'), { folderId: s('folderId') || undefined, updatedAt: nowIso() })
          break
        case 'duplicateDoc': {
          const d = await db.documents.get(s('id'))
          if (d) await duplicateDocument(d)
          break
        }
        case 'deleteDoc': {
          const d = await db.documents.get(s('id'))
          // to the Recycle Bin (as the iPad's menu says), never erased straight away
          if (d) await trashDocument(d)
          useOpenDocs.getState().close(s('id'))
          break
        }
        case 'newWindow':
          void OrbitNative.openWindow({ docId: s('id') })
          break
        case 'newFolder':
          await createFolder(s('name').trim() || 'New folder', s('parentId') || undefined, s('color') || undefined)
          break
        case 'moveFolder': {
          // never into itself or one of its own folders
          const id = s('id')
          const to = s('parentId') || undefined
          let loop = false
          for (let p = to, n = 0; p && n < 50; n++) {
            if (p === id) { loop = true; break }
            p = (await db.folders.get(p))?.parentId
          }
          if (!loop) await db.folders.update(id, { parentId: to, updatedAt: nowIso() })
          break
        }
        case 'renameFolder':
          await db.folders.update(s('id'), { name: s('name').trim() || 'Folder', updatedAt: nowIso() })
          break
        case 'folderColor':
          await db.folders.update(s('id'), { color: s('color'), updatedAt: nowIso() })
          break
        case 'deleteFolder': {
          const f = await db.folders.get(s('id'))
          if (f) await deleteFolder(f)
          break
        }
        case 'closeOpen':
          useOpenDocs.getState().close(s('id'))
          break
        case 'settings': {
          const patch = (c.patch ?? {}) as Record<string, unknown>
          const allowed = ['uiStyle', 'cute', 'paperPalette', 'theme', 'accent', 'cuteAccent', 'headingFont', 'bodyFont', 'pets', 'reduceMotion', 'reduceTransparency', 'inputMode', 'pressure', 'snapToGrid', 'phoneUiSize']
          const out: Record<string, unknown> = {}
          for (const k of allowed) if (k in patch) out[k] = patch[k] === '' ? undefined : patch[k]
          if (out.uiStyle) out.cute = out.uiStyle === 'cute'
          if ('paperColor' in patch || 'paperPattern' in patch) {
            const cur = (await getSettings()).defaultPaper
            out.defaultPaper = { ...cur, ...(patch.paperColor ? { color: patch.paperColor } : {}), ...(patch.paperPattern ? { pattern: patch.paperPattern } : {}) }
          }
          if (Object.keys(out).length) await updateSettings(out as Partial<Settings>)
          if ('toolbarSide' in patch) useToolbarSide.getState().setSide(String(patch.toolbarSide) as ToolbarSide)
          if ('nativeEditor' in patch) setNativeEditorEnabled(!!patch.nativeEditor)
          break
        }
        case 'ensureFile':
          await ensureCopied(s('fileId')).catch(() => undefined)
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'fileReady', fileId: s('fileId') }) })
          break
        case 'focus': {
          const f = useFocus.getState()
          if (c.action === 'pause') f.pause()
          else if (c.action === 'resume') f.resume()
          else nav('/focus')
          break
        }
        case 'exportFolder': {
          // a folder's notebooks (and its folders' notebooks) as Orbit files, in one zip with the folders inside
          const all = await db.folders.toArray()
          const root = all.find((f) => f.id === s('id'))
          if (!root) break
          const safe = (x: string) => x.replace(/[\\/:*?"<>|]+/g, '-').trim() || 'Untitled'
          const { exportOrbitPdf } = await import('../../import/orbitFile')
          const { canvasData } = await import('../nativeEditor/snapshots')
          const { zipSync } = await import('fflate')
          const files: Record<string, Uint8Array> = {}
          const walk = async (id: string, path: string) => {
            const docs = await db.documents.filter((d) => d.folderId === id).toArray()
            for (const d of docs) {
              let name = `${path}${safe(d.title)}.orbit.pdf`
              for (let k = 2; files[name]; k++) name = `${path}${safe(d.title)} (${k}).orbit.pdf`
              const f = await exportOrbitPdf(d, await canvasData(d))
              files[name] = new Uint8Array(await f.arrayBuffer())
            }
            for (const sub of all.filter((f) => f.parentId === id)) await walk(sub.id, `${path}${safe(sub.name)}/`)
          }
          await walk(root.id, '')
          if (!Object.keys(files).length) {
            void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: `“${root.name}” has no notebooks to export` }) })
            break
          }
          const zip = zipSync(files, { level: 0 })
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'file', name: `${safe(root.name)}.zip`, data: await b64(new Blob([zip], { type: 'application/zip' })) }) })
          break
        }
        case 'backup': {
          const without = (await stillComing()).size
          const blob = await exportBackup()
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'file', name: backupFileName(without), data: await b64(blob) }) })
          if (without) void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: `This backup is without ${without} file${without === 1 ? '' : 's'} still downloading. Back up again once they are here.` }) })
          break
        }
        case 'restore': {
          const bin = Uint8Array.from(atob(s('data')), (x) => x.charCodeAt(0))
          // Your own cloud folder waits until you switch it on again: then what was restored stays, newer work from
          // your other devices comes back too, and nothing is deleted for them
          const was = await foldersOff(true)
          try {
            await importBackup(new File([bin], 'backup.zip', { type: 'application/zip' }))
            await forgetFolderNotes()
          } catch (e) {
            for (const slot of was) await chooseFolder(slot, true)
            throw e
          }
          // (what the backup brought is uploaded too: the reload used to come before it was noted)
          await flushNotes()
          await downloadAgain()
          if (was.length) sessionStorage.setItem('samut-folder-off', '1') // (said after the reload)
          location.reload()
          break
        }
        case 'deleteAll':
          await deleteAllData()
          location.reload()
          break
        // ---- tasks & projects
        case 'addTask': {
          // typed dates: "lab report fri 3pm" → due Friday at 15:00
          const qe = parseTaskEntry(s('title'))
          if (qe.title)
            await createTask({
              title: qe.title,
              dueDate: qe.dueDate || s('dueDate') || undefined,
              ...(qe.dueTime ? { dueTime: qe.dueTime } : {}),
              ...(qe.recurrence ? { recurrence: qe.recurrence } : {}),
              projectId: s('projectId') || undefined,
              ...(Number(c.scheduledStart) > 0 ? { scheduledStart: Number(c.scheduledStart), estimateMinutes: Number(c.estimateMinutes) || 30 } : {}),
            })
          break
        }
        // ---- My handwriting (docs/handwriting.md)
        case 'handwritingSave': {
          const st = await import('../handwriting/store')
          const h = c.handwriting && typeof c.handwriting === 'object' ? c.handwriting : JSON.parse(s('json') || '{}')
          const id = await st.saveHandwriting(h)
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'handwritingSaved', id, requestId: s('requestId') }) })
          break
        }
        case 'handwritingTestHand': {
          // the simulator's self-test: the synthetic handwriting under a fixed id
          await import('../handwriting/store').then((m) => m.ensureTestHandwriting())
          push()
          break
        }
        case 'handwritingLearn': {
          // My handwriting › Learn from my words: every line so far; `save` keeps what was learned, `reset` forgets it
          const h = await db.handwritings.get(s('id'))
          if (!h) break
          if (c.reset) {
            const plain = { ...h, updatedAt: nowIso() }
            delete plain.letterGap
            delete plain.wordGap
            delete plain.markGap
            await db.handwritings.put(plain)
            break
          }
          const [{ learn, withLearned }, { handwrite }] = await Promise.all([import('../handwriting/learn'), import('../handwriting/engine')])
          const l = learn(JSON.parse(s('lines') || '[]'), h)
          const after = withLearned(h, l, c.addVersions !== false)
          if (c.save) await import('../handwriting/store').then((m) => m.saveHandwriting(after))
          const show = (x: Handwriting) => handwrite(s('sample') || 'Mast cells', x, { size: 26, color: '#1d1d1f', width: 2000, lineHeight: 40, messiness: 0.2, seed: 5 }).strokes
          void OrbitNative.shellReply({
            json: JSON.stringify({ kind: 'handwritingLearned', requestId: s('requestId'), saved: !!c.save, lines: l.lines, learned: l.letterGap !== undefined, letterGap: l.letterGap, wordGap: l.wordGap, markGap: l.markGap, before: show(h), after: show(after) }),
          })
          break
        }
        case 'handwritingDelete':
          await import('../handwriting/store').then((m) => m.deleteHandwriting(s('id')))
          break
        case 'handwritingDefault':
          await import('../handwriting/store').then((m) => m.setDefaultHandwriting(s('id')))
          push()
          break
        case 'handwritingFont': {
          const reply = (o: object) => void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'handwritingFont', ...o }) })
          try {
            const { fontFor, base64 } = await import('../handwriting/exportFont')
            const f = await fontFor(s('id'))
            reply(f ? { file: f.file, data: base64(f.bytes) } : { error: 'Write a few letters first' })
          } catch (e) {
            console.warn('[orbit] font', e)
            reply({ error: 'The font couldn’t be made' })
          }
          break
        }
        case 'handwritingGet': {
          const h = await db.handwritings.get(s('id'))
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'handwriting', id: s('id'), json: h ? JSON.stringify(h) : '' }) })
          break
        }
        // ---- flashcards
        case 'cardsAdd': {
          const m = await import('../cards/cards')
          const list = m.parseCards(s('text'))
          const n = list.length ? await m.addCards(s('deck'), list) : 0
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: list.length ? `Added ${n} card${n === 1 ? '' : 's'}${list.length > n ? ` · ${list.length - n} updated` : ''}` : 'Write each card as “question :: answer”' }) })
          break
        }
        case 'cardRate':
          await import('../cards/cards').then((m) => m.rateCard(s('id'), Math.max(0, Math.min(3, Number(c.grade) || 0)) as 0 | 1 | 2 | 3))
          break
        case 'cardUnrate':
          // Undo in the study sheet: the schedule only
          if (!(await import('../cards/cards').then((m) => m.unrateCard(s('id'))))) void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: 'That card has changed since, so its answer was kept' }) })
          break
        case 'deckPace':
          // new cards a day: a number, 0 = all of them at once, none = Orbit's own pace
          await import('../cards/cards').then((m) => m.setNewPerDay(s('deck'), typeof c.n === 'number' ? c.n : null))
          break
        case 'deckStudy':
          // a deck's study options: what changed, or back to normal
          await import('../cards/cards').then((m) => m.setStudyOptions(s('deck'), c.reset ? null : ((c.patch ?? {}) as Record<string, unknown>)))
          break
        case 'cardSave':
          await import('../cards/cards').then((m) => m.saveCard(s('id'), s('front'), s('back')))
          break
        case 'cardDelete':
          await import('../cards/cards').then((m) => m.deleteCard(s('id')))
          break
        case 'deckRename':
          await import('../cards/cards').then((m) => m.renameDeck(s('from'), s('to')))
          break
        case 'deckDelete':
          await import('../cards/cards').then((m) => m.deleteDeck(s('deck')))
          break
        case 'deckReset':
          await import('../cards/cards').then((m) => m.resetDeck(s('deck')))
          break
        // ---- flashcards: the redesign (docs/flashcards.md)
        case 'cardsMakeDeck': {
          const r = await import('../cards/importFile').then((m) => m.makeDeckFromLines(s('text'), s('deck') || undefined))
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: r.added ? `“${r.deck}”: ${r.added} card${r.added === 1 ? '' : 's'}` : 'Write each card as “front :: back”' }) })
          if (r.added) void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'deckMade', deck: r.deck }) })
          break
        }
        case 'cardsImportFile': {
          // a file the app copied (Import › Anki deck / Text, or opened from another app)
          const m = await import('../cards/importFile')
          let preview
          try {
            const blob = await readNativeFile(s('path'))
            preview = await m.previewCardsFile(new File([blob], s('name') || 'cards', { type: blob.type }))
          } catch (e) {
            preview = { importId: '', name: s('name'), kind: 'text', total: 0, decks: [], pictures: 0, sounds: 0, rows: [], error: e instanceof Error ? e.message : String(e) }
          }
          void OrbitNative.shellReply({ json: JSON.stringify({ ...preview, kind: 'cardsPreview', fileKind: preview.kind }) })
          break
        }
        case 'cardsImportConfirm': {
          const m = await import('../cards/importFile')
          const id = s('importId')
          try {
            const r = await m.confirmCardsImport(id, { keepProgress: c.keepProgress !== false, into: s('into') }, (done, total) =>
              void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'cardsImportProgress', importId: id, done, total }) }),
            )
            void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'cardsImported', importId: id, ...r }) })
            void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: `Imported ${r.added} card${r.added === 1 ? '' : 's'}${r.decks.length > 1 ? ` into ${r.decks.length} decks` : ` into “${r.decks[0]}”`}` }) })
          } catch (e) {
            void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'cardsImported', importId: id, added: 0, decks: [], error: e instanceof Error ? e.message : String(e) }) })
          }
          push()
          break
        }
        case 'cardsImportCancel':
          await import('../cards/importFile').then((m) => m.cancelCardsImport(s('importId')))
          break
        case 'deckExport':
        case 'deckShare': {
          const apkg = c.cmd === 'deckExport' && s('format') === 'apkg'
          try {
            const f = apkg ? await import('../cards/anki').then((m) => m.exportAnkiDeck(s('deck'))) : await import('../cards/importFile').then((m) => m.deckAsText(s('deck')))
            void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'file', name: f.name, data: await b64(f) }) })
          } catch (e) {
            void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: `Couldn’t export: ${e instanceof Error ? e.message : String(e)}`, error: true }) })
          }
          break
        }
        case 'cardFile': {
          // a card's picture or sound (Anki), for the native study screen
          const f = await db.files.get(s('id'))
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'cardFile', id: s('id'), type: f?.type ?? '', data: f ? await b64(f.blob) : '' }) })
          break
        }
        case 'examUpdate': {
          const patch: Partial<Task> = {}
          if (typeof c.title === 'string' && c.title.trim()) patch.title = c.title.trim()
          if (typeof c.dueDate === 'string') patch.dueDate = c.dueDate || undefined
          if (typeof c.dueTime === 'string') patch.dueTime = c.dueTime || undefined
          await updateTask(s('id'), patch)
          break
        }
        case 'examDone':
          await setTaskDone(s('id'), c.done !== false)
          break
        case 'examLinkDeck': {
          const t = await db.tasks.get(s('id'))
          if (!t) break
          const tags = (t.tags ?? []).filter((x) => !x.startsWith('deck:') || x !== `deck:${s('deck')}`)
          await updateTask(t.id, { tags: c.unlink ? tags : [...tags, `deck:${s('deck')}`] })
          break
        }
        case 'cardsFromHighlights': {
          // Flashcards › Import › From a notebook's highlights (the iPad's import sheet)
          const r = await import('../cards/fromHighlights').then((m) => m.cardsFromHighlights(s('doc'))).catch(() => null)
          const text = !r ? 'Couldn’t read that notebook' : r.added ? `Added ${r.added} card${r.added === 1 ? '' : 's'} to “${r.deck}”` : r.found ? 'Those highlights are cards already' : 'No highlighted words in that notebook yet'
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text }) })
          break
        }
        // ---- study log
        case 'learnAdd':
          await import('../studyLog/studyLog').then((m) => m.addLearned(s('text')))
          break
        case 'learnRemove':
          await import('../studyLog/studyLog').then((m) => m.removeLearned(s('date'), Number(c.index) || 0))
          break
        case 'addExam':
          await import('../studyPlan/studyPlan').then((m) => m.addExam(s('title')))
          break
        case 'planExam': {
          const n = await import('../studyPlan/studyPlan').then((m) => m.planExam(s('id'), (c.docs as string[]) ?? [], new Date(), (c.decks as string[]) ?? []))
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: n ? `Added ${n} study task${n === 1 ? '' : 's'} before the exam` : 'Those are already in the plan' }) })
          break
        }
        case 'examCatchUp':
          // the exam page's "Fit them into the days left"
          await import('../studyPlan/autoCatchUp').then((m) => m.catchUpNow())
          break
        case 'reviewPage': {
          const r = await import('../studyPlan/studyPlan').then((m) => m.scheduleReview(s('id'), s('pageId')))
          if (r) void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: r.added ? 'Review tomorrow, then after 3, 7, 14 and 30 days' : 'This page is already waiting for a review' }) })
          break
        }
        case 'toggleTask':
          await setTaskDone(s('id'), !!c.done)
          break
        case 'updateTask':
          await updateTask(s('id'), (c.patch ?? {}) as Partial<Task>)
          // an exam that came forward: study planned for after it moves before it
          if ((c.patch as Partial<Task> | undefined)?.dueDate && (await db.tasks.get(s('id')))?.tags?.includes('exam'))
            await import('../studyPlan/autoCatchUp').then((m) => (m.upToDate(useSync.getState()) ? m.catchUpNow() : 0))
          break
        case 'deleteTask':
          await deleteTask(s('id'))
          break
        case 'addProject':
          await createProject({ name: s('name').trim() || 'New project', color: s('color') || '#0a84ff' })
          break
        case 'updateProject':
          await db.projects.update(s('id'), { ...((c.patch ?? {}) as Partial<Project>), updatedAt: nowIso() })
          break
        case 'deleteProject':
          await deleteProject(s('id'))
          break
        case 'openProject':
          nav(`/projects/${s('id')}`)
          break
        // ---- planner
        case 'events': {
          const from = Number(c.from), to = Number(c.to)
          const own = await ownEvents(from, to)
          const extra = (e: { location?: string; url?: string; repeat?: string; repeatUntil?: string; alerts?: number[] }) => ({ location: e.location ?? '', url: e.url ?? '', repeat: e.repeat ?? '', repeatUntil: e.repeatUntil ?? '', alerts: e.alerts ?? [] })
          let ext: Array<Record<string, unknown>> = []
          const shown = shownCalendars()
          if (shown.length) {
            const byId = new Map(shown.map((x) => [x.id, x]))
            ext = (await listEvents(from, to, [...byId.keys()]).catch(() => [])).map((r) => ({
              id: `dev:${r.id}:${r.start}`,
              title: r.title || '(No title)',
              start: r.start,
              end: r.end,
              allDay: r.allDay,
              color: byId.get(r.calendarId)?.color ?? '#8e8e93',
              eventId: r.id,
              calendarId: r.calendarId,
              calendarName: byId.get(r.calendarId)?.title ?? '',
              notes: r.notes ?? '',
              // repeating ones too: a change applies to this repeat and the later ones
              editable: r.writable,
              recurring: r.recurring,
              occurrence: r.start,
              ...extra(r),
            }))
          }
          void OrbitNative.shellReply({
            json: JSON.stringify({ kind: 'events', from, to, events: [...own.map((e) => ({ id: e.id, title: e.title, start: e.start, end: e.end, allDay: e.allDay, color: e.color, notes: e.notes ?? '', editable: true, calendarId: ORBIT, calendarName: 'Samut', ...extra(e) })), ...ext] }),
          })
          break
        }
        case 'addEvent':
          await savePlannerEvent({ id: newId(), title: s('title').trim() || 'Event', start: Number(c.start), end: Number(c.end), allDay: false, color: '#0a84ff', notes: '', createdAt: nowIso(), updatedAt: nowIso() }, ORBIT)
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'eventsChanged' }) })
          break
        // show the iPad's calendars (asks for access): then they can be picked in the event editor
        case 'connectCalendars': {
          const r = await connectDeviceCalendars().catch(() => 'denied' as const)
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: r === 'granted' ? 'Your iPad calendars are on' : 'Allow Samut in Settings → Privacy → Calendars' }) })
          break
        }
        // the native event editor: a new event or a change — title, place, times, repeat, alerts, colour, link, notes,
        // and which calendar (changing it moves the event there)
        case 'saveEvent': {
          const start = Number(c.start), end = Math.max(Number(c.end), Number(c.start) + (c.allDay ? 86_400_000 : 15 * 60000))
          const alerts = Array.isArray(c.alerts) ? (c.alerts as unknown[]).map(Number).filter((x) => x >= 0) : []
          const rep = s('repeat') as RepeatRule | ''
          const fields = {
            title: s('title').trim() || 'Event', start, end, allDay: !!c.allDay, color: s('color') || '#0a84ff', notes: s('notes'),
            location: s('location').trim() || undefined, url: s('url').trim() || undefined, repeat: rep || undefined, repeatUntil: (rep && s('repeatUntil')) || undefined, alerts: alerts.length ? alerts : undefined,
          }
          const target = s('target') || ORBIT
          const from = s('eventId') ? s('calendarId') : s('id') ? ORBIT : ''
          const id = s('id') || s('newId') || newId()
          if (from && from !== target) {
            // moved to another calendar: made there, then taken off the old one
            if (target === ORBIT) await db.events.put(withDays({ ...fields, id: s('newId') || newId(), createdAt: nowIso(), updatedAt: nowIso() }))
            else await saveToDevice({ ...fields, id, createdAt: '', updatedAt: '' }, target)
            if (s('eventId')) await deleteDeviceEvent(s('eventId')).catch(() => {})
            else await db.events.delete(id.split('@')[0])
            await refreshCalendars()
          } else if (s('eventId')) {
            await saveToDevice({ ...fields, id, createdAt: '', updatedAt: '' }, s('calendarId'), s('eventId'), c.recurring ? Number(c.occurrence) : undefined)
          } else if (s('id')) {
            const e = await db.events.get(id.split('@')[0])
            await saveEv({ ...(e ?? { createdAt: nowIso() }), ...fields, id, createdAt: e?.createdAt ?? nowIso(), updatedAt: nowIso() } as CalendarEvent)
          } else {
            await saveEv({ ...fields, id, createdAt: nowIso(), updatedAt: nowIso() }, target)
          }
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'eventsChanged' }) })
          break
        }
        case 'deleteEvent': {
          if (s('eventId')) {
            await deletePlannerEvent({ id: s('id'), title: '', start: 0, end: 0, allDay: false, color: '', notes: '', createdAt: '', updatedAt: '', ext: { provider: 'device', eventId: s('eventId'), calendarId: s('calendarId'), calendarName: '', editable: true, recurring: false } })
          } else await db.events.delete(s('id').split('@')[0])
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'eventsChanged' }) })
          break
        }
        // dragged in the Planner's day: your own events and the iPad's (where the calendar lets you)
        case 'moveEvent': {
          const start = Number(c.start), end = Number(c.end)
          if (s('eventId')) {
            await savePlannerEvent({ id: s('id'), title: s('title'), start, end, allDay: false, color: '', notes: s('notes'), createdAt: '', updatedAt: '', ext: { provider: 'device', eventId: s('eventId'), calendarId: s('calendarId'), calendarName: '', editable: true, recurring: false } }, ORBIT, Number(s('id').split(':').pop()) || undefined)
          } else {
            const [bid, occ] = s('id').split('@')
            const e = await db.events.get(bid)
            if (e) {
              const d = start - (occ ? Number(occ) : e.start)
              await db.events.put({ ...e, start: e.start + d, end: e.start + d + (end - start), updatedAt: nowIso() })
            }
          }
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'eventsChanged' }) })
          break
        }
        case 'dayPage':
          nav(`/doc/${(await getDayNotebook(s('date') || toDateKey())).id}`)
          break
        case 'dayBoard':
          nav(`/board/${(await getDayBoard(s('date') || toDateKey())).id}`)
          break
        // ---- Home Screen widgets (Shell/OrbitWidgets.swift)
        case 'widgetActions': {
          const ids = await runWidgetActions((c.list as WidgetAction[] | undefined) ?? [])
          if (ids.length) void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'widgetDone', ids }) })
          widgetsDone()
          break
        }
        case 'widgetOpen': {
          const place = s('place')
          const to: Record<string, string> = { today: '/', cards: '/', addtask: '/', tasks: '/tasks', exam: '/tasks', addexam: '/tasks', planexam: '/tasks', focus: '/focus', week: '/analytics', notebooks: '/documents' }
          if (place === 'quicknote') nav(`/doc/${(await getDayNotebook(toDateKey())).id}`)
          else if (place === 'doc' || place === 'last') {
            // the notebook on the widget; gone meanwhile: the library
            const d = place === 'doc' ? await db.documents.get(s('id')) : docs.filter((x) => !x.isPlanner && !x.locked).sort((a, b) => b.updatedAt.localeCompare(a.updatedAt))[0]
            nav(d ? `/doc/${d.id}` : '/documents')
          } else if (to[place]) {
            nav(to[place])
            void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'widgetOpen', place, id: s('id') }) })
          }
          break
        }
        // ---- focus
        case 'focusStart':
          if (c.taskId !== undefined || c.subject !== undefined) useFocus.getState().setLink({ taskId: s('taskId') || undefined, subject: s('subject') || undefined })
          useFocus.getState().start()
          break
        case 'focusPause':
          useFocus.getState().pause()
          break
        case 'focusResume':
          useFocus.getState().resume()
          break
        case 'focusStop':
          await useFocus.getState().reset()
          break
        case 'focusMode':
          await useFocus.getState().setMode(s('mode') as 'focus')
          break
        case 'focusLink':
          useFocus.getState().setLink({ taskId: s('taskId') || undefined, subject: s('subject') || undefined })
          break
        // ---- study with me
        case 'playVideo':
          useFocus.getState().openVideo(s('id'), (c.queue as string[] | undefined) ?? undefined)
          break
        case 'nextVideo':
          useFocus.getState().nextVideo()
          break
        case 'favoriteVideo':
          await db.videos.update(s('id'), { favorite: !!c.on, updatedAt: nowIso() })
          break
        case 'deleteVideo':
          await db.videos.delete(s('id'))
          break
        case 'addVideo': {
          const vid = parseYouTubeId(s('url'))
          if (!vid) {
            void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: 'That isn’t a YouTube link.' }) })
            break
          }
          // added while a playlist is open: it goes into that playlist too
          const intoPlaylist = async (videoRowId: string) => {
            const pl = s('playlistId') ? await db.playlists.get(s('playlistId')) : undefined
            if (pl && !pl.videoIds.includes(videoRowId)) await db.playlists.update(pl.id, { videoIds: [...pl.videoIds, videoRowId], updatedAt: nowIso() })
            return pl
          }
          const existing = await db.videos.where('videoId').equals(vid).first()
          if (existing) {
            const pl = await intoPlaylist(existing.id)
            void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: pl ? `Added to “${pl.name}” (it was already in your library)` : 'That video is already in your library.' }) })
            break
          }
          const meta = await fetchOEmbed(vid).catch(() => null)
          const now = nowIso()
          const rowId = newId()
          await db.videos.add({ id: rowId, videoId: vid, url: watchUrl(vid), title: meta?.title || 'Untitled video', channel: meta?.channel ?? '', description: '', categoryId: s('categoryId') || undefined, favorite: false, sample: false, createdAt: now, updatedAt: now })
          const pl = await intoPlaylist(rowId)
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: pl ? `Video added to “${pl.name}”` : 'Video added' }) })
          break
        }
        case 'videoCategory':
          await db.videos.update(s('id'), { categoryId: s('categoryId') || undefined, updatedAt: nowIso() })
          break
        case 'newPlaylist': {
          const now = nowIso()
          await db.playlists.add({ id: newId(), name: s('name').trim() || 'New playlist', videoIds: (c.videoIds as string[]) ?? [], favorite: false, createdAt: now, updatedAt: now })
          break
        }
        case 'addToPlaylist': {
          const p = await db.playlists.get(s('playlistId'))
          if (p && !p.videoIds.includes(s('videoId'))) await db.playlists.update(p.id, { videoIds: [...p.videoIds, s('videoId')], updatedAt: nowIso() })
          break
        }
        case 'removeFromPlaylist': {
          const p = await db.playlists.get(s('playlistId'))
          if (p) await db.playlists.update(p.id, { videoIds: p.videoIds.filter((x) => x !== s('videoId')), updatedAt: nowIso() })
          break
        }
        // several videos at once (Select in Study With Me)
        case 'videosBulk': {
          const ids = (c.ids as string[]) ?? []
          const now = nowIso()
          const action = s('action')
          if (action === 'playlistAdd' || action === 'playlistRemove') {
            const pl = await db.playlists.get(s('playlistId'))
            if (pl) {
              const videoIds = action === 'playlistAdd' ? [...pl.videoIds, ...ids.filter((x) => !pl.videoIds.includes(x))] : pl.videoIds.filter((x) => !ids.includes(x))
              await db.playlists.update(pl.id, { videoIds, updatedAt: now })
              void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: `${ids.length} video${ids.length === 1 ? '' : 's'} ${action === 'playlistAdd' ? 'added to' : 'removed from'} “${pl.name}”` }) })
            }
          } else if (action === 'newPlaylist') {
            await db.playlists.add({ id: newId(), name: s('name').trim() || 'New playlist', videoIds: ids, favorite: false, createdAt: now, updatedAt: now })
          } else if (action === 'favorite') {
            await db.videos.bulkUpdate(ids.map((id) => ({ key: id, changes: { favorite: !!c.on, updatedAt: now } })))
          } else if (action === 'category') {
            await db.videos.bulkUpdate(ids.map((id) => ({ key: id, changes: { categoryId: s('categoryId') || undefined, updatedAt: now } })))
          } else if (action === 'delete') {
            await db.videos.bulkDelete(ids)
            const pls = await db.playlists.toArray()
            for (const pl of pls) if (pl.videoIds.some((x) => ids.includes(x))) await db.playlists.update(pl.id, { videoIds: pl.videoIds.filter((x) => !ids.includes(x)), updatedAt: now })
          }
          break
        }
        // arrange a playlist: one video to a new place, or the whole list by name / date / creator
        case 'playlistMove': {
          const pl = await db.playlists.get(s('id'))
          if (pl) {
            const ids = pl.videoIds.filter((x) => x !== s('videoId'))
            ids.splice(Math.max(0, Math.min(ids.length, Number(c.to) || 0)), 0, s('videoId'))
            await db.playlists.update(pl.id, { videoIds: ids, updatedAt: nowIso() })
          }
          break
        }
        case 'playlistSort': {
          const pl = await db.playlists.get(s('id'))
          if (pl) {
            const vids = (await db.videos.bulkGet(pl.videoIds)).filter((v): v is NonNullable<typeof v> => !!v)
            const by = s('by')
            const cmp = (a: (typeof vids)[number], b: (typeof vids)[number]) =>
              by === 'oldest' ? a.createdAt.localeCompare(b.createdAt)
              : by === 'name' ? a.title.localeCompare(b.title)
              : by === 'nameDesc' ? b.title.localeCompare(a.title)
              : by === 'channel' ? (a.channel || '').localeCompare(b.channel || '') || a.title.localeCompare(b.title)
              : b.createdAt.localeCompare(a.createdAt)
            await db.playlists.update(pl.id, { videoIds: vids.sort(cmp).map((v) => v.id), updatedAt: nowIso() })
          }
          break
        }
        case 'deletePlaylist':
          await db.playlists.delete(s('id'))
          break
        // ---- recycle bin & boards
        case 'showVersions': {
          await snapshotDoc(s('id')).catch(() => false)
          nav(`/versions?doc=${s('id')}`)
          break
        }
        case 'restoreVersion': {
          const v = await db.versions.get(s('id'))
          if (!v) break
          // the notebook can't be open while it's put back
          if (!c.copy) useOpenDocs.getState().close(v.docId)
          const id = await restoreVersion(s('id'), !!c.copy)
          if (id && !c.copy) (await import('../nativeEditor/nativeEditor')).forgetWarm(id)
          if (id) nav(`/doc/${id}`)
          break
        }
        case 'lockDoc':
          await db.documents.update(s('id'), { locked: !!c.on })
          break
        case 'setBackupPlan':
          setBackupPlan(s('every') || 'close')
          push()
          break
        case 'restoreTrash': {
          const t = await db.trash.get(s('id'))
          if (t) await restoreTrash(t)
          break
        }
        case 'purgeTrash': {
          const t = await db.trash.get(s('id'))
          if (t) await purgeTrash(t)
          break
        }
        case 'emptyTrash':
          await emptyTrash()
          break
        case 'openBoard':
          nav(`/board/${s('id')}`)
          break
        case 'newBoard': {
          const b = await createBoard({ name: s('name').trim() || 'Untitled board' })
          nav(`/board/${b.id}`)
          break
        }
        // ---- account & calendars & toolbar
        // Café: the web Focus page, on its Café tab (shown under the native sidebar or Paper's tabs)
        case 'cafe':
          try {
            localStorage.setItem('orbit-focus-tab', 'cafe')
          } catch {
            /* private mode */
          }
          nav('/focus')
          window.dispatchEvent(new Event('orbit:cafe'))
          break
        case 'syncNow':
          await syncNow().catch(() => undefined)
          break
        case 'signOut':
          await signOut()
          break
        case 'calConnect':
          await connectDeviceCalendars()
          break
        case 'calDisconnect':
          disconnectDeviceCalendars()
          break
        case 'calShown':
          setCalendarShown(s('id'), !!c.shown)
          break
        case 'calAccount':
          setAccountShown(s('account'), !!c.shown)
          break
        case 'toolbarColor': {
          const { loadToolOptions } = await import('../../canvas/store')
          const o = loadToolOptions()
          // which colour: the toolbar's background (default), its icons, or the top bar's background / icons
          const key = s('key')
          const k = key === 'toolbarInk' || key === 'headerColor' || key === 'headerInk' ? key : 'toolbarColor'
          o[k] = s('hex')
          o.barStyle = 'own'
          localStorage.setItem('orbit-tool-options', JSON.stringify(o))
          toolColorsCache = await toolColors()
          push()
          break
        }
        case 'barStyle':
        case 'tabMode': {
          // a ready-made bar style (sets everything at once) or how notebook tabs are coloured
          const { loadToolOptions, PAPER_BARS } = await import('../../canvas/store')
          const o = loadToolOptions()
          if (c.cmd === 'tabMode') {
            const m = s('mode')
            o.tabMode = m === 'paper' || m === 'one' ? m : ''
            o.barStyle = 'own'
          } else {
            const style = s('style')
            const looks: Record<string, Partial<typeof o>> = {
              auto: { toolbarColor: '', toolbarInk: '', headerColor: '', headerInk: '', tabMode: '', barItems: {}, barStyle: 'auto' },
              paper: { ...PAPER_BARS, barItems: {} },
              accent: { toolbarColor: 'theme', toolbarInk: '', headerColor: 'theme', headerInk: 'theme:accentText', tabMode: 'one', barItems: {}, barStyle: 'accent' },
              own: { barStyle: 'own' },
            }
            Object.assign(o, looks[style] ?? {})
          }
          localStorage.setItem('orbit-tool-options', JSON.stringify(o))
          toolColorsCache = await toolColors()
          push()
          break
        }
        case 'barItemColor': {
          // one bar item's own background or icon colour ('' = back to Auto)
          const { loadToolOptions } = await import('../../canvas/store')
          const o = loadToolOptions()
          const item = s('item')
          const part = s('part') === 'ink' ? 'ink' : 'bg'
          const items = { ...(o.barItems ?? {}) }
          const cur = { ...(items[item] ?? {}) }
          if (s('hex')) cur[part] = s('hex')
          else delete cur[part]
          if (cur.bg || cur.ink) items[item] = cur
          else delete items[item]
          o.barItems = items
          o.barStyle = 'own'
          localStorage.setItem('orbit-tool-options', JSON.stringify(o))
          toolColorsCache = await toolColors()
          push()
          break
        }
        case 'toolColors': {
          const { loadToolOptions, DEFAULT_TOOL_OPTIONS } = await import('../../canvas/store')
          const k = (s('kind') === 'highlighter' ? 'highlighter' : 'ink') as 'ink' | 'highlighter'
          const o = loadToolOptions()
          const colors = c.reset ? DEFAULT_TOOL_OPTIONS.palettes[k] : ((c.colors as string[]) ?? []).slice(0, 24)
          o.palettes = { ...o.palettes, [k]: colors }
          o.paletteSets = { ...o.paletteSets, [k]: o.paletteSets[k].map((x) => (x.id === o.activeSet[k] ? { ...x, colors } : x)) }
          localStorage.setItem('orbit-tool-options', JSON.stringify(o))
          toolColorsCache = await toolColors()
          push()
          break
        }
        case 'toolbarItems':
          await updateSettings({ toolbar: (c.items as ToolbarItem[]) ?? [] })
          break
        case 'focusDurations': {
          const f = (await getSettings()).focus
          await updateSettings({ focus: patchFocusPrefs(f, (c.patch ?? {}) as Partial<typeof f>) })
          break
        }
        case 'projectMilestones':
          await db.projects.update(s('id'), {
            milestones: ((c.milestones as { id?: string; title: string; dueDate?: string; done: boolean }[]) ?? []).map((m) => ({ id: m.id || crypto.randomUUID(), title: m.title, dueDate: m.dueDate || undefined, done: !!m.done })),
            updatedAt: nowIso(),
          })
          break
        case 'projectNotes':
          await db.projects.update(s('id'), { notes: s('notes'), updatedAt: nowIso() })
          break
        // ---- import (files the iPad picked, read straight from its temporary folder)
        case 'importPaths': {
          const paths = (c.paths as string[]) ?? []
          const names = (c.names as string[]) ?? []
          if (isIosApp && paths.length === 1 && opensFirst(names[0] ?? '', c)) {
            const name = names[0] || 'file'
            void importFirst(name, async () => readNativeFile(paths[0]).then((b) => new File([b], name, { type: b.type })), c).catch((e) => importFailed(name, e))
            break
          }
          let done = 0
          let last = ''
          for (let i = 0; i < paths.length; i++) {
            try {
              const blob = await readNativeFile(paths[i])
              last = await bringIn(new File([blob], names[i] ?? 'file', { type: blob.type }), c)
              done++
            } catch (e) {
              void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: `${names[i]}: ${e instanceof Error ? e.message : String(e)}` }) })
            }
          }
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: done ? `Imported ${done} file${done === 1 ? '' : 's'}` : 'Nothing imported' }) })
          // what you imported opens (the last one, when there were several)
          if (last) nav(last)
          break
        }
        // ---- search inside every notebook (PDF text, typed text; handwriting is searched on the iPad)
        // a notebook's first page as it looks now (with your writing), for its cover in Notebooks
        case 'cover':
          drawCover(s('id'), s('key'))
          break
        case 'searchAll': {
          const q = s('q')
          const run = ++shellSearchRun
          const reply = (hits: unknown[], done: boolean) => void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'search', q, hits: hits.slice(0, 200), done }) })
          const out = await searchEverything(q, (h) => run === shellSearchRun && reply(h, false), () => run !== shellSearchRun)
          if (out && run === shellSearchRun) reply(out, true)
          break
        }
        case 'importIncoming': {
          const f = incomingFiles.get(s('key'))
          incomingFiles.delete(s('key'))
          if (!f) break
          if (isIosApp && opensFirst(f.name, c)) {
            void importFirst(f.name, async () => f, c).catch((e) => importFailed(f.name, e))
            break
          }
          try {
            const to = await bringIn(f, c)
            if (to) nav(to)
          } catch (e) {
            void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: `${f.name}: ${e instanceof Error ? e.message : String(e)}` }) })
          }
          break
        }
        case 'importLink': {
          const r = await OrbitNative.openWebImport({ url: s('url') }).catch(() => ({ data: '', name: '', mime: '' }))
          if (!r.data) break
          const bin = Uint8Array.from(atob(r.data), (x) => x.charCodeAt(0))
          const linked = new File([bin], r.name || 'download.pdf', { type: r.mime || 'application/pdf' })
          if (isIosApp && opensFirst(linked.name, c)) {
            void importFirst(linked.name, async () => linked, c).catch((e) => importFailed(linked.name, e))
            break
          }
          try {
            const to = await bringIn(new File([bin], r.name || 'download.pdf', { type: r.mime || 'application/pdf' }), c)
            if (to) nav(to)
          } catch (e) {
            void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text: e instanceof Error ? e.message : String(e) }) })
          }
          break
        }
        // Settings → Storage → Back up now (or a backup folder was just turned on)
        case 'backupNow': {
          const toast = (text: string) => void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'toast', text }) })
          toast('Backing up…')
          const n = await backupChanged(!!c.all)
          const missed = backupMissed()
          const long = backupLong()
          if (long.length) toast(`${long.length === 1 ? `“${long[0]}” is` : `${long.length} notebooks are`} too long to back up (over 400 pages). Keep a copy with Export › Samut file.`)
          else if (missed) toast(`${missed} notebook${missed === 1 ? '' : 's'} couldn’t be backed up. Check the backup folder in Files and the free space.`)
          else toast(n ? `Backed up ${n} notebook${n === 1 ? '' : 's'}` : 'Everything is already backed up')
          break
        }
        // ---- Settings → Icons (native): what can be swapped, Orbit's icons and emoji, and the choice
        case 'iconList': {
          const [{ iconPng }, { BUILTIN }, { NAV }, settings] = await Promise.all([import('../nativeEditor/iconPng'), import('../icons/customIcons'), import('../../app/nav'), getSettings()])
          const custom = settings.customIcons ?? {}
          const current: Record<string, string> = {}
          for (const [k, ch] of Object.entries(custom)) {
            const png = await iconPng(ch, 72).catch(() => null)
            if (png) current[k] = png
          }
          const builtins: Array<{ id: string; name: string; png: string }> = []
          for (const b of BUILTIN.values()) {
            const png = await iconPng({ kind: 'builtin', id: b.id }, 72).catch(() => null)
            if (png) builtins.push({ id: b.id, name: b.name, png })
          }
          void OrbitNative.shellReply({
            json: JSON.stringify({
              kind: 'icons',
              groups: [
                { title: 'Sidebar', items: NAV.map((n) => ({ k: `nav:${n.to}`, label: n.label })) },
                { title: 'Toolbar tools', items: Object.entries(TOOLBAR_ITEM_LABEL).map(([t, label]) => ({ k: `tool:${t}`, label })) },
              ],
              current,
              builtins,
            }),
          })
          break
        }
        case 'iconSet': {
          const { setCustomIcon } = await import('../icons/customIcons')
          if (c.builtin) await setCustomIcon(s('k'), { kind: 'builtin', id: s('builtin') })
          else if (c.image) {
            const bytes = Uint8Array.from(atob(s('image')), (ch) => ch.charCodeAt(0))
            const img = await storeImage(new File([bytes], 'icon.png', { type: 'image/png' }))
            await setCustomIcon(s('k'), { kind: 'image', fileId: img.id, shape: 'square' })
          } else if (c.reset === 'all') await updateSettings({ customIcons: {} })
          else await setCustomIcon(s('k'), undefined)
          break
        }
        // ---- Settings → People with access (the admin), native
        case 'accessList': {
          const { getBackend } = await import('../../sync/backend')
          const b = getBackend()
          let rows: unknown[] = [], error = ''
          try {
            rows = (b?.accessRequests ? await b.accessRequests() : null) ?? []
          } catch (e) {
            error = (e as Error).message
          }
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'access', rows, error }) })
          break
        }
        case 'accessReview': {
          const { getBackend } = await import('../../sync/backend')
          const b = getBackend()
          try {
            if (!b?.reviewAccess) throw new Error('Cloud sync isn’t set up.')
            await b.reviewAccess(s('token'), !!c.approve)
            toast(c.approve ? 'Approved — they can use Samut now' : 'Done — they can’t use Samut')
          } catch (e) {
            toast((e as Error).message, 'error')
          }
          const rows = b?.accessRequests ? await b.accessRequests().catch(() => []) : []
          void OrbitNative.shellReply({ json: JSON.stringify({ kind: 'access', rows }) })
          break
        }
        case 'planProof':
          await (await import('../../sync/backend')).getBackend()?.planProof?.((c.proofs as string[]) ?? []).catch((e) => console.warn('plan', e))
          break
        case 'signInNow':
          // back online: the sign-in screen comes up by itself; offline: say so
          if (!navigator.onLine) toast('Connect to the internet to sign in.', 'error')
          else {
            // (it was put away with "without an account")
            setNoAccount(false)
            void (await import('../../sync/engine')).startSync()
          }
          break
        case 'deleteAccount':
          await deleteMyAccount()
          toast('Your account and everything in Samut’s cloud are deleted. This iPad keeps its notes.', 'success', { duration: 8000 })
          break
        // ---- Settings → Where your notes are kept: your own cloud folder (it's picked first when there's none)
        case 'keepIn': {
          const on = await chooseFolder(s('slot'), !!c.on, !!c.home)
          if (c.on) toast(on ? 'Copying your notebooks. You can go on working.' : 'No folder chosen, so nothing changed')
          break
        }
        case 'keepCheck':
          await fillFolders()
          await checkFolders()
          break
        case 'keepCloud':
          // only once everything is safely in the folder
          if (!c.on && (await checkFolders()).phase !== 'done') toast('Not everything is in your folder yet. Try again when it is.', 'error')
          else setNotebooksInCloud(!!c.on)
          break
        case 'toastAction':
          ;(await import('../../components/glass/toast')).runNativeToastAction(s('id'))
          break
        // ---- the focus rooms (Timer, Cookie oven, Café): the same actions as in a notebook
        case 'bigRoom': {
          // the Focus page's big room, drawn for this screen (features/cafe/bigRooms.ts)
          const { bigRoomJpeg } = await import('../cafe/bigRoomPicture')
          const jpg = await bigRoomJpeg(c as unknown as Parameters<typeof bigRoomJpeg>[0])
          await OrbitNative.shellReply({ json: JSON.stringify({ kind: 'bigRoom', key: s('key'), jpg }) })
          break
        }
        case 'focusDo':
          await nativeFocusAction(c as unknown as NativeFocusCommand)
          break
        case 'webSettings':
          nav(`/settings${c.section ? `?section=${s('section')}` : ''}`)
          break
        case 'shellOff':
          setNativeShellEnabled(false)
          break
      }
    }
    const h = OrbitNative.addListener('shellCommand', (d) => {
      try {
        const c = JSON.parse(d.json) as Record<string, unknown>
        void run(c).catch((e) => {
          console.warn('shell command', e)
          // what you asked for didn't happen: say so (it used to fail without a word)
          const what = FAILED[String(c.cmd)]
          if (what) toast(`${what}: ${e instanceof Error ? e.message : String(e)}`, 'error')
        })
      } catch {
        /* ignore */
      }
    })
    return () => {
      handleWidgetOpen(null)
      window.removeEventListener('hashchange', remember)
      subs.forEach((x) => x.unsubscribe())
      versionsSub?.unsubscribe()
      unOpen()
      unSide()
      unSync()
      unCal()
      unKeep()
      unHeld()
      gone = true
      unExams()
      unFocus()
      unSounds()
      mo.disconnect()
      window.removeEventListener('hashchange', onHash)
      document.removeEventListener('visibilitychange', onShown)
      window.clearTimeout(midnight)
      void h.then((x) => x.remove())
    }
  }, [])
}
