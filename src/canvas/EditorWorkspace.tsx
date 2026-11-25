import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { useNavigate } from 'react-router-dom'
import { useStore, type StoreApi } from 'zustand'
import { createStore } from 'zustand/vanilla'
import { BookOpen, Sticker as StickerIcon, CircleAlert, CircleCheck, ClipboardPaste, Copy, CopyPlus, ExternalLink, Link2, Loader2, MessageSquarePlus, Scissors, Trash2 } from 'lucide-react'
import { CanvasEditor, type EditorHandle, type LongPressInfo } from './CanvasEditor'
import { EyedropperOverlay } from './Eyedropper'
import { ContextMenu, CommentDialog, CropDialog, LinkDialog, StyleBar, applyCrop, type MenuEntry } from './ItemMenus'
import { confirmDialog } from '../components/glass'
import { openLookUp } from '../features/lookup/LookUp'
import { PlaybackBar } from '../features/recording/RecordingUI'
import { StickerPanel, addToMyStickers } from '../features/stickers/StickerPanel'
import { usePlayback, useActiveRecordKey } from '../features/recording/recorder'
import { PhotoPanel } from './PhotoPanel'
import { photoPanelAvailable } from '../native'
import { createEditorStore, makeObject, type EditorStore, type Tool } from './store'
import type { CanvasObject, PaperBackground, Viewport } from '../db/types'
import { CanvasDataContext, InvertContext, type CanvasData } from './context'
import { useCanvasLiveData } from './useCanvasLiveData'
import { paperStyle } from './paper'
import { isBounded, type Surface } from './surface'
import { ScreenshotDialog, type Shot } from './ScreenshotDialog'
import { CanvasInspector, MainToolbar, SelectionBar, ZoomControls, type InsertKind } from './Toolbar'
import { Minimap } from './Minimap'
import { DEFAULT_SIZES } from './nodes'
import { DEFAULT_TEXT_WIDTH, measureTextHeight, textDefaults } from './text'
import {
  copySelection,
  cutSelection,
  deleteSelection,
  duplicateSelection,
  groupSelection,
  nudge,
  paste,
  hasClipboard,
  imageClipboard,
  textClipboard,
  reorder,
  selectAll,
  ungroupSelection,
} from './actions'
import { PickerDialog, type PickerItem } from '../components/Picker'
import { toast } from '../components/glass'
import { useSettings, useIsDark } from '../stores/settings'
import { updateSettings, createTask, createProject, setTaskDone } from '../db/repo'
import { db } from '../db/db'
import { useTaskDialog } from '../features/tasks/TaskDialog'
import { useFocus } from '../stores/focus'
import { newId, nowIso, cx, PHONE_QUERY, PHONE_UI_SCALE, useMedia, useNarrow, usePhoneUiSize } from '../lib/util'
import { useToolbarSide } from './toolbarPosition'
import type { RemoteCanvas } from '../sync/engine'
import { pickFile, storeImage } from '../lib/files'
import { FocusPill } from '../app/AppShell'
import type { Pt } from './geometry'

export interface EditorWorkspaceProps {
  kind: 'board' | 'document'
  surfaces: Surface[]
  background: PaperBackground
  initialViewport?: Viewport
  onViewportChange?: (v: Viewport) => void
  header: ReactNode | ((store: EditorStore) => ReactNode)
  headerRight?: ReactNode
  sidePanel?: ReactNode
  renderSurface?: (s: Surface, visible: boolean) => ReactNode
  onSurfaceTap?: (s: Surface, p: Pt) => boolean
  onVisibleSurfacesChange?: (ids: string[], primary: string | null) => void
  editorRef?: React.RefObject<EditorHandle | null>
  storeRef?: React.MutableRefObject<EditorStore | null>
  /** Called once the initial content is loaded (e.g. to zoom to fit / jump to page). */
  onReady?: (editor: EditorHandle, store: EditorStore) => void
  insets?: { top: number; left: number; right: number; bottom: number }
  /** Handle a long-press first (e.g. selecting PDF text). Return true if handled. */
  onLongPress?: (info: LongPressInfo, api: WorkspaceApi) => boolean
  /** Extra long-press menu entries for empty space (e.g. page copy/paste). */
  contextItems?: (info: LongPressInfo, api: WorkspaceApi) => MenuEntry[]
  /** Extra layer over the canvas (positioned like the canvas). */
  overlay?: (api: WorkspaceApi) => ReactNode
  /** show inverted colours (documents) */
  invert?: boolean
  /** id + name used for audio recordings made in this editor */
  recordKey?: string
  recordTitle?: string
}

/** What pages/overlays can ask the workspace to do. */
export interface WorkspaceApi {
  store: EditorStore
  editor: EditorHandle | null
  viewStore: StoreApi<{ view: Viewport; size: { width: number; height: number } }>
  surfaces: Surface[]
  /** open the comment editor for a new comment at a surface-local point */
  newComment: (surfaceId: string, at: Pt, quote?: string) => void
  /** ask for a link; `make` builds the items that get the link when saved */
  newLink: (make: (link: NonNullable<CanvasObject['link']>) => CanvasObject[]) => void
  /** open the context menu at a client point */
  showMenu: (at: Pt, items: MenuEntry[], title?: string) => void
  /** the standard press-and-hold menu (when a page decides not to handle the press itself) */
  defaultMenu: (info: LongPressInfo) => void
}

type PickerState = { kind: 'task' | 'project' | 'goal' | 'note' | 'document' | 'pdfDoc' } | { kind: 'pdfPage'; documentId: string } | null

export function SaveIndicator({ store }: { store: EditorStore }) {
  const status = useStore(store, (s) => s.saveStatus)
  const err = useStore(store, (s) => s.saveError)
  return (
    <span
      className={cx('flex items-center gap-1.5 text-[12px] font-medium', status === 'error' ? 'text-[var(--danger)]' : 'text-[var(--text-2)]')}
      title={err ?? 'Saved on this device'}
      data-testid="save-status"
      data-status={status}
      aria-live="polite"
    >
      {status === 'saved' && <CircleCheck size={14} className="text-[var(--success)]" />}
      {(status === 'saving' || status === 'unsaved') && <Loader2 size={14} className="animate-spin" />}
      {status === 'error' && <CircleAlert size={14} />}
      {/* on phones the icon alone says it (the words stay for screen readers) */}
      <span className="max-[699px]:sr-only">{status === 'saved' ? 'Saved' : status === 'error' ? 'Save failed — retrying' : 'Saving…'}</span>
    </span>
  )
}

export function EditorWorkspace(props: EditorWorkspaceProps) {
  const { kind, surfaces } = props
  const [store] = useState(() => createEditorStore())
  const innerRef = useRef<EditorHandle>(null)
  const editorRef = props.editorRef ?? innerRef
  const settings = useSettings()
  const appDark = useIsDark()
  const live = useCanvasLiveData()
  const nav = useNavigate()
  const openTask = useTaskDialog((s) => s.open)
  const openNewTask = useTaskDialog((s) => s.openNew)
  const tool = useStore(store, (s) => s.tool)
  const loaded = useStore(store, (s) => s.loaded)
  const objects = useStore(store, (s) => s.objects)
  const [inspector, setInspector] = useState(false)
  const [shot, setShot] = useState<Shot | null>(null)
  const [picker, setPicker] = useState<PickerState>(null)
  // Viewport lives in a small store so only the zoom label / minimap re-render while panning.
  const [viewStore] = useState(() => createStore<{ view: Viewport; size: { width: number; height: number } }>(() => ({ view: props.initialViewport ?? { x: 0, y: 0, scale: 1 }, size: { width: 0, height: 0 } })))
  const [minimap, setMinimap] = useState(() => localStorage.getItem('orbit-minimap') === 'on')
  const readyFired = useRef(false)
  const [ready, setReady] = useState(false)

  if (props.storeRef) props.storeRef.current = store
  // Test hook (development builds only)
  useEffect(() => {
    if (!import.meta.env.DEV) return
    ;(window as unknown as { __orbit?: unknown }).__orbit = { editor: () => editorRef.current, store, surfaces }
  })

  /* --------------- Apple Pencil double-tap (iPad app only) --------------- */
  // follows the iPad's own setting (Settings → Apple Pencil): switch to eraser and back, or to the
  // previous tool; "Off" does nothing. Other choices act like "switch to eraser".
  useEffect(() => {
    let current = store.getState().tool
    let previous: Tool = current === 'eraser' ? 'pen' : current
    const unsub = store.subscribe((s) => {
      if (s.tool !== current) {
        previous = current
        current = s.tool
      }
    })
    const onTap = (e: Event) => {
      const action = (e as CustomEvent<string>).detail
      if (action === 'ignore') return
      const st = store.getState()
      if (action === 'switchPrevious') return st.setTool(previous)
      if (st.tool === 'eraser') st.setTool(previous === 'eraser' ? st.toolOptions.penType : previous)
      else st.setTool('eraser')
    }
    window.addEventListener('orbit:pencil-tap', onTap)
    return () => {
      unsub()
      window.removeEventListener('orbit:pencil-tap', onTap)
    }
  }, [store])

  /* ------------------------------ Loading ------------------------------- */

  const ownerKey = surfaces.map((s) => s.id).join('|')
  useEffect(() => {
    void store.getState().load(ownerKey ? ownerKey.split('|') : [])
  }, [store, ownerKey])

  // live notes: ink and edits from your other devices appear while this note is open
  useEffect(() => {
    const on = (e: Event) => {
      const d = (e as CustomEvent<RemoteCanvas>).detail
      store.getState().applyRemote(d.changed, d.deleted)
    }
    window.addEventListener('orbit:remote-canvas', on)
    return () => window.removeEventListener('orbit:remote-canvas', on)
  }, [store])

  useEffect(() => {
    if (loaded && !readyFired.current && editorRef.current) {
      readyFired.current = true
      // Wait until the stage exists and has been measured, otherwise "fit page" would be a no-op.
      let tries = 0
      const go = () => {
        const ed = editorRef.current
        const st = ed?.stage()
        if (ed && st && st.width() > 0 && st.height() > 0) {
          props.onReady?.(ed, store)
          setReady(true)
        }
        else if (tries++ < 120) requestAnimationFrame(go)
      }
      requestAnimationFrame(go)
    }
  })

  // Persist on leave / app switch. Nothing is discarded silently.
  useEffect(() => {
    const flush = () => void store.getState().flush()
    const onVis = () => document.visibilityState === 'hidden' && flush()
    window.addEventListener('pagehide', flush)
    document.addEventListener('visibilitychange', onVis)
    const beforeUnload = (e: BeforeUnloadEvent) => {
      const st = store.getState().saveStatus
      if (st === 'unsaved' || st === 'saving' || st === 'error') {
        flush()
        e.preventDefault()
      }
    }
    window.addEventListener('beforeunload', beforeUnload)
    return () => {
      window.removeEventListener('pagehide', flush)
      document.removeEventListener('visibilitychange', onVis)
      window.removeEventListener('beforeunload', beforeUnload)
      flush()
    }
  }, [store])

  /* ------------------------------ Placement ----------------------------- */

  const placeAtCenter = useCallback(
    (make: (surface: Surface, at: Pt) => CanvasObject | null) => {
      const ed = editorRef.current
      if (!ed) return
      const { world, surface } = ed.center()
      if (!surface) {
        toast('Scroll to a page first.', 'error')
        return
      }
      let at = { x: world.x - surface.x, y: world.y - surface.y }
      if (isBounded(surface)) at = { x: Math.min(Math.max(20, at.x), surface.width! - 40), y: Math.min(Math.max(20, at.y), surface.height! - 40) }
      const o = make(surface, at)
      if (!o) return
      // center the object on the point, keeping it inside bounded pages
      let x = o.x - o.width / 2
      let y = o.y - o.height / 2
      if (isBounded(surface)) {
        x = Math.min(Math.max(0, x), Math.max(0, surface.width! - o.width))
        y = Math.min(Math.max(0, y), Math.max(0, surface.height! - o.height))
      }
      const placed = { ...o, x, y } as CanvasObject
      store.getState().commit([placed])
      store.getState().setTool('select')
      store.getState().select([placed.id])
      return placed
    },
    [editorRef, store],
  )

  const placeRef = useCallback(
    (type: 'task' | 'project' | 'goal' | 'note' | 'document', refId: string) => {
      placeAtCenter((s, at) => {
        const sz = DEFAULT_SIZES[type]!
        return makeObject(type, s.id, store.getState().nextZ(s.id), { x: at.x, y: at.y, ...sz }, { refId })
      })
    },
    [placeAtCenter, store],
  )

  const insertImageFile = useCallback(
    async (file: File, world?: Pt) => {
      try {
        const img = await storeImage(file)
        const ed = editorRef.current!
        const c = ed.center()
        const surface = world ? (surfaces.find((s) => !isBounded(s) || (world.x >= s.x && world.x <= s.x + s.width! && world.y >= s.y && world.y <= s.y + s.height!)) ?? c.surface) : c.surface
        if (!surface) return
        const maxW = isBounded(surface) ? surface.width! * 0.6 : 480
        const k = Math.min(1, maxW / img.width)
        const w = img.width * k
        const h = img.height * k
        const at = world ? { x: world.x - surface.x, y: world.y - surface.y } : { x: c.world.x - surface.x, y: c.world.y - surface.y }
        const o = makeObject('image', surface.id, store.getState().nextZ(surface.id), { x: at.x - w / 2, y: at.y - h / 2, width: w, height: h }, {
          fileId: img.id,
          naturalWidth: img.width,
          naturalHeight: img.height,
        })
        store.getState().commit([o])
        store.getState().setTool('select')
        store.getState().select([o.id])
      } catch (e) {
        toast((e as Error).message, 'error')
      }
    },
    [editorRef, store, surfaces],
  )

  /** Screenshot of the area last circled with the lasso / box (everything in it: PDF, paper, ink) */
  const takeScreenshot = useCallback(async () => {
    const area = store.getState().captureArea
    const ed = editorRef.current
    if (!area || !ed) return
    // a box is 4 corners lined up with the axes; anything else is a lasso shape
    const box = area.length === 8 && area[1] === area[3] && area[2] === area[4] && area[5] === area[7] && area[6] === area[0]
    try {
      const r = await ed.capture(area, box ? 'box' : 'lasso')
      if (!r) return toast('That area is too small or off screen — zoom so it’s visible and try again.', 'info')
      setShot(r)
    } catch (e) {
      toast('Couldn’t take the screenshot: ' + (e as Error).message, 'error')
    }
  }, [store, editorRef])

  /** put the screenshot on the page next to where it came from, ready to drag */
  const pasteShot = useCallback(
    async (s: Shot) => {
      try {
        const img = await storeImage(new File([s.blob], 'Screenshot.png', { type: 'image/png' }))
        const b = s.bounds
        const cx = b.x + b.width / 2
        const cy = b.y + b.height / 2
        const surface = surfaces.find((x) => !isBounded(x) || (cx >= x.x && cx <= x.x + x.width! && cy >= x.y && cy <= x.y + x.height!)) ?? editorRef.current?.center().surface
        if (!surface) return
        const off = Math.max(16, Math.min(b.width, b.height) * 0.08)
        const o = makeObject('image', surface.id, store.getState().nextZ(surface.id), { x: b.x - surface.x + off, y: b.y - surface.y + off, width: b.width, height: b.height }, {
          fileId: img.id,
          naturalWidth: img.width,
          naturalHeight: img.height,
        })
        store.getState().commit([o])
        store.getState().setTool('select')
        store.getState().select([o.id])
        toast('Pasted — drag it where you want it', 'success')
      } catch (e) {
        toast((e as Error).message, 'error')
      }
    },
    [store, surfaces, editorRef],
  )

  const onInsert = useCallback(
    async (k: InsertKind) => {
      switch (k) {
        case 'text':
        case 'heading':
        case 'sticky':
        case 'callout':
        case 'checklist': {
          const o = placeAtCenter((s, at) => {
            const d = textDefaults(k, paperStyle(props.background.color, appDark).ink, store.getState().toolOptions.text.fontSize, store.getState().toolOptions.text.font)
            if (k === 'checklist') d.items = [{ id: newId(), text: 'First item', done: false }]
            const width = DEFAULT_TEXT_WIDTH[k]
            return makeObject('text', s.id, store.getState().nextZ(s.id), { x: at.x, y: at.y, width, height: measureTextHeight(d, width) }, d)
          })
          if (o) store.getState().setEditingText(o.id)
          break
        }
        case 'image': {
          // iPad app: Goodnotes-style panel with your recent photos
          if (photoPanelAvailable()) {
            setPhotos(true)
            break
          }
          const files = await pickFile('image/*')
          if (files[0]) await insertImageFile(files[0])
          break
        }
        case 'sticker':
          setStickers(true)
          break
        case 'calendar':
        case 'focus':
        case 'habits':
          placeAtCenter((s, at) => makeObject(k, s.id, store.getState().nextZ(s.id), { x: at.x, y: at.y, ...DEFAULT_SIZES[k]! }, {}))
          break
        case 'pdfPage':
          setPicker({ kind: 'pdfDoc' })
          break
        default:
          setPicker({ kind: k })
      }
    },
    [placeAtCenter, insertImageFile, store, props.background.color, appDark],
  )

  /* ----------------------------- Live actions --------------------------- */

  const data: CanvasData = useMemo(
    () => ({
      ...live,
      paper: paperStyle(props.background.color, appDark),
      interactive: tool === 'select',
      actions: {
        toggleTask: (id) => {
          const t = live.tasks.get(id)
          if (t) void setTaskDone(id, t.status !== 'done')
        },
        openTask: (id) => openTask(id),
        openDocument: (d, p) => nav(`/doc/${d}${p ? `?page=${p}` : ''}`),
        openProject: (id) => nav(`/projects/${id}`),
        openGoal: () => nav('/projects?tab=goals'),
        openNote: (id) => nav(`/documents?tab=notes&note=${id}`),
        openPlanner: (date) => nav(`/planner?date=${date}`),
        toggleHabit: async (habitId, date) => {
          const id = `${habitId}:${date}`
          if (await db.habitLogs.get(id)) await db.habitLogs.delete(id)
          else await db.habitLogs.put({ id, habitId, date, createdAt: nowIso() })
        },
        toggleFocus: () => {
          const f = useFocus.getState()
          if (f.timer.status === 'running') f.pause()
          else if (f.timer.status === 'paused') f.resume()
          else f.start()
        },
        toggleChecklistItem: (objectId, itemId) => {
          const o = store.getState().objects[objectId]
          if (o?.type !== 'text' || !o.data.items) return
          store.getState().commit([{ ...o, data: { ...o.data, items: o.data.items.map((i) => (i.id === itemId ? { ...i, done: !i.done } : i)) } }])
        },
      },
    }),
    [live, props.background.color, appDark, tool, openTask, nav, store],
  )

  /* ------------------------ Long-press, links, comments ------------------------ */

  const [ctxMenu, setCtxMenu] = useState<{ at: Pt; items: MenuEntry[]; title?: string } | null>(null)
  const [linkFor, setLinkFor] = useState<{ ids: string[] } | { make: (link: NonNullable<CanvasObject['link']>) => CanvasObject[] } | null>(null)
  const [comment, setComment] = useState<{ id: string } | { ownerId: string; at: Pt; quote?: string } | null>(null)
  const [cropId, setCropId] = useState<string | null>(null)
  const [stickers, setStickers] = useState(false)
  const [photos, setPhotos] = useState(false)

  // Recording playback for this editor (position quantised to 1/4 s so the canvas re-renders gently)
  const pbRec = usePlayback((s) => (s.rec && s.rec.ownerKey === props.recordKey ? s.rec : null))
  const pbQ = usePlayback((s) => (s.rec && s.rec.ownerKey === props.recordKey ? Math.floor(s.at / 250) : -1))
  const playbackView = useMemo(() => (pbRec ? { from: pbRec.startedAt, to: pbRec.startedAt + pbRec.durationMs, at: pbRec.startedAt + pbQ * 250 } : null), [pbRec, pbQ])
  useEffect(() => {
    if (!props.recordKey) return
    useActiveRecordKey.setState({ key: props.recordKey })
    return () => useActiveRecordKey.setState({ key: null })
  }, [props.recordKey])

  const linkPages = useMemo(() => surfaces.filter((s) => s.page).map((s, i) => ({ id: s.page!.id, label: `Page ${i + 1}` })), [surfaces])

  const api: WorkspaceApi = useMemo(
    () => ({
      store,
      get editor() {
        return editorRef.current
      },
      viewStore,
      surfaces,
      newComment: (surfaceId, at, quote) => setComment({ ownerId: surfaceId, at, quote }),
      newLink: (make) => setLinkFor({ make }),
      showMenu: (at, items, title) => setCtxMenu({ at, items, title }),
      defaultMenu: (info) => defaultMenuRef.current(info),
    }),
    [store, editorRef, viewStore, surfaces],
  )
  const defaultMenuRef = useRef<(info: LongPressInfo) => void>(() => {})

  const openLink = useCallback(
    async (o: CanvasObject) => {
      const l = o.link
      if (!l) return
      if (l.pageId) {
        const s = surfaces.find((x) => x.page?.id === l.pageId)
        if (s) editorRef.current?.showSurface(s.id, 'fit-page')
        else toast('That page was removed from this document.', 'info')
        return
      }
      if (l.url && (await confirmDialog({ title: 'Open link?', body: l.url, confirmLabel: 'Open' }))) window.open(l.url, '_blank', 'noopener,noreferrer')
    },
    [surfaces, editorRef],
  )

  const pasteTextAt = useCallback(
    (surface: Surface, at: Pt, text: string) => {
      const t = store.getState().toolOptions.text
      const data = { ...textDefaults('text', t.color, t.fontSize, t.font), text }
      const width = Math.min(DEFAULT_TEXT_WIDTH.text * 1.6, isBounded(surface) ? surface.width! * 0.8 : 440)
      const o = makeObject('text', surface.id, store.getState().nextZ(surface.id), { x: at.x - width / 2, y: at.y, width, height: measureTextHeight(data, width) }, data)
      store.getState().commit([o])
      store.getState().setTool('select')
      store.getState().select([o.id])
    },
    [store],
  )

  const pasteAt = useCallback(
    async (info: LongPressInfo) => {
      const surface = info.surface
      if (!surface || !info.local) return
      if (hasClipboard()) return paste(store, surfaces, surface, info.local)
      const pic = imageClipboard()
      if (pic) return insertImageFile(new File([pic], 'Screenshot.png', { type: 'image/png' }), { x: surface.x + info.local.x, y: surface.y + info.local.y })
      let text = textClipboard()
      if (!text) {
        try {
          text = await navigator.clipboard.readText()
        } catch {
          text = null
        }
      }
      if (text?.trim()) pasteTextAt(surface, info.local, text.trim())
      else toast('Nothing to paste yet — copy something first.', 'info')
    },
    [store, surfaces, pasteTextAt, insertImageFile],
  )

  const defaultMenu = useCallback(
    (info: LongPressInfo) => {
      const st = store.getState()
      const items: MenuEntry[] = []
      const o = info.hitId ? st.objects[info.hitId] : undefined
      if (o) {
        if (!st.selection.includes(o.id)) {
          const ids = o.groupId ? Object.values(st.objects).filter((x) => x.groupId === o.groupId).map((x) => x.id) : [o.id]
          st.select(ids)
        }
        const ids = store.getState().selection
        if (o.type === 'comment') items.push({ label: 'Open comment', icon: <MessageSquarePlus size={17} />, onClick: () => setComment({ id: o.id }) })
        if (o.link) items.push({ label: 'Open link', icon: <ExternalLink size={17} />, onClick: () => void openLink(o) })
        if (o.type === 'image') {
          const fid = o.data.fileId
          items.push({
            label: 'Save to My stickers',
            icon: <StickerIcon size={17} />,
            onClick: async () => {
              const f = await db.files.get(fid)
              if (!f) return toast('This image’s file is missing.', 'error')
              await addToMyStickers([f.blob], 'mine', 'Sticker')
              toast('Saved to My stickers', 'success')
            },
          })
        }
        if (o.type === 'text') {
          const txt = o.data.variant === 'checklist' ? (o.data.items ?? []).map((i) => i.text).join(' ') : o.data.text
          if (txt.trim()) items.push({ label: 'Look Up', icon: <BookOpen size={17} />, onClick: () => openLookUp(txt) })
        }
        items.push(
          { label: 'Cut', icon: <Scissors size={17} />, onClick: () => cutSelection(store), divider: items.length > 0 },
          { label: 'Copy', icon: <Copy size={17} />, onClick: () => void copySelection(store) },
          { label: 'Duplicate', icon: <CopyPlus size={17} />, onClick: () => duplicateSelection(store) },
        )
        if (o.type !== 'comment') {
          items.push({ label: o.link ? 'Edit link…' : 'Add link…', icon: <Link2 size={17} />, onClick: () => setLinkFor({ ids }), divider: true })
          items.push({
            label: 'Comment',
            icon: <MessageSquarePlus size={17} />,
            onClick: () => setComment({ ownerId: o.ownerId, at: { x: o.x + o.width + 6, y: o.y } }),
          })
        }
        items.push({ label: 'Delete', icon: <Trash2 size={17} />, danger: true, divider: true, onClick: () => deleteSelection(store) })
        setCtxMenu({ at: info.client, items })
        return
      }
      if (st.selection.length) st.select([])
      if (info.surface && info.local) {
        const local = info.local
        const sid = info.surface.id
        items.push(
          { label: 'Paste', icon: <ClipboardPaste size={17} />, onClick: () => void pasteAt(info) },
          { label: 'Add comment', icon: <MessageSquarePlus size={17} />, onClick: () => setComment({ ownerId: sid, at: { x: local.x, y: local.y - 30 } }) },
        )
      }
      const extra = props.contextItems?.(info, api) ?? []
      extra.forEach((e, i) => items.push(i === 0 && items.length ? { ...e, divider: true } : e))
      if (items.length) setCtxMenu({ at: info.client, items })
    },
    [props, api, store, openLink, pasteAt],
  )
  defaultMenuRef.current = defaultMenu
  const onLongPress = useCallback(
    (info: LongPressInfo) => {
      if (props.onLongPress?.(info, api)) return
      defaultMenu(info)
    },
    [props, api, defaultMenu],
  )

  const cropObj = cropId ? objects[cropId] : undefined
  const commentObj = comment && 'id' in comment ? objects[comment.id] : undefined
  const linkInitial = linkFor && 'ids' in linkFor ? objects[linkFor.ids[0]]?.link : undefined

  const replaceImage = useCallback(
    async (o: Extract<CanvasObject, { type: 'image' }>) => {
      const files = await pickFile('image/*')
      if (!files[0]) return
      try {
        const img = await storeImage(files[0])
        // keep the width, follow the new picture's proportions
        store.getState().commit([{ ...o, height: (o.width * img.height) / img.width, data: { ...o.data, fileId: img.id, naturalWidth: img.width, naturalHeight: img.height, crop: undefined, clip: undefined } }])
      } catch (e) {
        toast((e as Error).message, 'error')
      }
    },
    [store],
  )

  const onOpenObject = useCallback(
    (o: CanvasObject) => {
      switch (o.type) {
        case 'comment':
          return setComment({ id: o.id })
        case 'task':
          return openTask(o.data.refId)
        case 'project':
          return nav(`/projects/${o.data.refId}`)
        case 'goal':
          return nav('/projects?tab=goals')
        case 'note':
          return nav(`/documents?tab=notes&note=${o.data.refId}`)
        case 'document':
          return nav(`/doc/${o.data.refId}`)
        case 'pdfPage':
          return nav(`/doc/${o.data.documentId}?page=${o.data.pageId}`)
        case 'calendar':
          return nav('/planner')
        case 'focus':
          return nav('/focus')
        case 'habits':
          return nav('/planner')
      }
    },
    [openTask, nav],
  )

  const createTaskFromText = useCallback(
    async (o: Extract<CanvasObject, { type: 'text' }>) => {
      const text = o.data.variant === 'checklist' ? (o.data.items ?? []).map((i) => i.text).join('\n') : o.data.text
      const [first, ...rest] = text.split('\n')
      if (!first?.trim()) {
        toast('This text box is empty.', 'error')
        return
      }
      const t = await createTask({ title: first.trim().slice(0, 200), description: rest.join('\n').trim() })
      const sz = DEFAULT_SIZES.task!
      const card = makeObject('task', o.ownerId, store.getState().nextZ(o.ownerId), { x: o.x + o.width + 24, y: o.y, ...sz }, { refId: t.id })
      store.getState().commit([card])
      toast('Task created and placed next to the text', 'success')
    },
    [store],
  )

  /* ------------------------------ Keyboard ------------------------------ */

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const target = e.target as HTMLElement
      if (target.closest('input, textarea, select, [contenteditable="true"]')) return
      if (document.querySelector('[role="dialog"]')) return
      const S = store.getState()
      const mod = e.metaKey || e.ctrlKey
      const ed = editorRef.current
      const k = e.key.toLowerCase()
      if (mod && k === 'z') {
        e.preventDefault()
        if (e.shiftKey) S.redo()
        else S.undo()
        return
      }
      if (mod && k === 'y') return void (e.preventDefault(), S.redo())
      if (mod && k === 'd') return void (e.preventDefault(), duplicateSelection(store))
      if (mod && k === 'c') return void copySelection(store)
      if (mod && k === 'x') return void cutSelection(store)
      if (mod && k === 'a') return void (e.preventDefault(), S.setTool('select'), selectAll(store, new Set(surfaces.map((s) => s.id))))
      if (mod && k === 'g') return void (e.preventDefault(), e.shiftKey ? ungroupSelection(store) : groupSelection(store))
      if (mod && e.key === ']') return void (e.preventDefault(), reorder(store, e.shiftKey ? 'front' : 'forward'))
      if (mod && e.key === '[') return void (e.preventDefault(), reorder(store, e.shiftKey ? 'back' : 'backward'))
      if (mod && (e.key === '=' || e.key === '+')) return void (e.preventDefault(), ed?.zoomBy(1.25))
      if (mod && e.key === '-') return void (e.preventDefault(), ed?.zoomBy(0.8))
      if (mod && e.key === '0') return void (e.preventDefault(), ed?.zoomTo(1))
      if (mod) return
      if (e.shiftKey && e.code === 'Digit1') return void ed?.zoomToFit()
      if (e.shiftKey && e.code === 'Digit2') return void ed?.zoomToSelection()
      if (e.key === 'Delete' || e.key === 'Backspace') return void (e.preventDefault(), deleteSelection(store))
      if (e.key === 'Escape') {
        S.select([])
        S.setConnectFrom(null)
        return
      }
      if (e.key.startsWith('Arrow') && S.selection.length) {
        e.preventDefault()
        const d = e.shiftKey ? 10 : 1
        nudge(store, e.key === 'ArrowLeft' ? -d : e.key === 'ArrowRight' ? d : 0, e.key === 'ArrowUp' ? -d : e.key === 'ArrowDown' ? d : 0)
        return
      }
      const map: Record<string, Parameters<typeof S.setTool>[0]> = {
        v: 'select',
        h: 'hand',
        l: 'lasso',
        p: 'fountain',
        n: 'ballpoint',
        r: 'brush',
        b: 'pencil',
        i: 'highlighter',
        k: 'laser',
        e: 'eraser',
        t: 'text',
        s: 'shape',
        c: 'connector',
      }
      if (map[k]) S.setTool(map[k])
    }
    const onPaste = (e: ClipboardEvent) => {
      const target = e.target as HTMLElement
      if (target?.closest?.('input, textarea, [contenteditable="true"]')) return
      if (document.querySelector('[role="dialog"]')) return
      const files = [...(e.clipboardData?.files ?? [])].filter((f) => f.type.startsWith('image/'))
      e.preventDefault()
      if (files.length) {
        files.forEach((f) => void insertImageFile(f))
        return
      }
      paste(store, surfaces, editorRef.current?.center().surface ?? null)
    }
    window.addEventListener('keydown', onKey)
    window.addEventListener('paste', onPaste)
    return () => {
      window.removeEventListener('keydown', onKey)
      window.removeEventListener('paste', onPaste)
    }
  }, [store, surfaces, editorRef, insertImageFile])

  /* ------------------------------- Pickers ------------------------------ */

  const pickerItems: PickerItem[] = useMemo(() => {
    if (!picker) return []
    switch (picker.kind) {
      case 'task':
        return live.allTasks
          .filter((t) => t.status !== 'cancelled')
          .sort((a, b) => (a.status === 'done' ? 1 : 0) - (b.status === 'done' ? 1 : 0) || b.updatedAt.localeCompare(a.updatedAt))
          .map((t) => ({ id: t.id, title: t.title, subtitle: [t.status === 'done' ? 'Done' : null, t.dueDate ? `Due ${t.dueDate}` : null].filter(Boolean).join(' · ') }))
      case 'project':
        return [...live.projects.values()].map((p) => ({ id: p.id, title: `${p.icon} ${p.name}`, subtitle: p.status }))
      case 'goal':
        return [...live.goals.values()].filter((g) => !g.archived).map((g) => ({ id: g.id, title: g.title }))
      case 'note':
        return [...live.notes.values()].map((n) => ({ id: n.id, title: n.title || 'Untitled note', subtitle: n.body.slice(0, 60) }))
      case 'document':
      case 'pdfDoc':
        return [...live.documents.values()].map((d) => ({ id: d.id, title: d.title, subtitle: `${d.kind === 'pdf' ? 'PDF' : 'Notebook'} · ${d.pages.length} pages` }))
      case 'pdfPage': {
        const d = live.documents.get(picker.documentId)
        return (d?.pages ?? []).map((p, i) => ({ id: p.id, title: `Page ${i + 1}`, subtitle: p.source.kind === 'pdf' ? `PDF page ${p.source.index + 1}` : `${p.source.template} page` }))
      }
    }
  }, [picker, live])

  const onPick = async (id: string) => {
    const p = picker
    setPicker(null)
    if (!p) return
    if (p.kind === 'pdfDoc') return setPicker({ kind: 'pdfPage', documentId: id })
    if (p.kind === 'pdfPage') {
      const d = live.documents.get(p.documentId)
      const page = d?.pages.find((x) => x.id === id)
      if (!d || !page) return
      const width = 420
      const height = (page.height / page.width) * width
      placeAtCenter((s, at) => makeObject('pdfPage', s.id, store.getState().nextZ(s.id), { x: at.x, y: at.y, width, height }, { documentId: d.id, pageId: page.id }))
      return
    }
    placeRef(p.kind, id)
  }

  const onCreate = async (q: string) => {
    const p = picker
    setPicker(null)
    if (!p) return
    if (p.kind === 'task') openNewTask({ title: q }, (t) => placeRef('task', t.id))
    if (p.kind === 'project') {
      const pr = await createProject({ name: q || 'New project' })
      placeRef('project', pr.id)
    }
    if (p.kind === 'note') {
      const now = nowIso()
      const n = { id: newId(), title: q || 'Untitled note', body: '', tags: [], taskIds: [], boardIds: [], documentIds: [], favorite: false, createdAt: now, updatedAt: now }
      await db.notes.add(n)
      placeRef('note', n.id)
    }
  }

  const pickerTitle =
    picker?.kind === 'pdfPage'
      ? 'Choose a page'
      : picker?.kind === 'pdfDoc'
        ? 'Choose a document'
        : picker
          ? `Choose a ${picker.kind}`
          : ''

  /* -------------------------------- Render ------------------------------ */

  // Toolbar on any side: the space the chrome takes on each edge (screen px), used for page insets and panels.
  // Insets passed in by pages assume the toolbar on top.
  const tbSide = useToolbarSide((x) => x.side)
  const narrowScreen = useNarrow()
  const phoneScreen = useMedia(PHONE_QUERY)
  const phoneSize = usePhoneUiSize()
  const sc = phoneScreen ? PHONE_UI_SCALE[phoneSize] : 1
  const topWithBar = Math.round((narrowScreen ? 188 : 132) * sc) // header + toolbar (+ gaps)
  const headerOnly = Math.round(76 * sc)
  const barThick = Math.round((narrowScreen ? 124 : 68) * sc) // toolbar + its outer gap
  const chrome = {
    top: tbSide === 'top' ? topWithBar : headerOnly,
    left: tbSide === 'left' ? Math.round(72 * sc) : 0,
    right: tbSide === 'right' ? Math.round(72 * sc) : 0,
    bottom: tbSide === 'bottom' ? barThick : 0,
  }
  const baseInsets = props.insets ?? { top: 124, left: 0, right: 0, bottom: 56 }
  const insets = {
    top: Math.max(8, baseInsets.top - topWithBar + chrome.top),
    left: baseInsets.left + chrome.left,
    right: baseInsets.right + chrome.right,
    bottom: baseInsets.bottom + chrome.bottom,
  }
  // moving the toolbar: re-fit the page you're on so it clears the toolbar's new place
  const prevSide = useRef(tbSide)
  useEffect(() => {
    if (prevSide.current === tbSide) return
    prevSide.current = tbSide
    if (kind !== 'document') return
    const id = requestAnimationFrame(() => {
      const ed = editorRef.current
      const s = ed?.center().surface
      if (ed && s) ed.showSurface(s.id, window.innerHeight < 560 ? 'fit-width' : 'fit-page')
    })
    return () => cancelAnimationFrame(id)
  }, [tbSide, kind])
  const toolbar = (
    <MainToolbar
      store={store}
      onInsert={onInsert}
      kind={kind}
      inputMode={settings.inputMode}
      onInputMode={(m) => void updateSettings({ inputMode: m })}
      items={settings.toolbar}
      recordKey={props.recordKey}
      recordTitle={props.recordTitle}
    />
  )

  return (
    <CanvasDataContext.Provider value={data}>
      {/* invert colours: ink on the page AND the colours shown in the toolbar / palette follow it */}
      <InvertContext.Provider value={!!props.invert}>
      <div
        className="relative h-full w-full overflow-hidden"
        data-testid="editor"
        data-ready={ready}
        data-toolbar-side={tbSide}
        style={
          {
            '--chrome-top': `${chrome.top}px`,
            '--chrome-left': `${chrome.left}px`,
            '--chrome-right': `${chrome.right}px`,
            '--chrome-bottom': `${chrome.bottom}px`,
          } as React.CSSProperties
        }
      >
        <EyedropperOverlay stage={() => editorRef.current?.stage() ?? null} />
        <CanvasEditor
          invert={!!props.invert}
          ref={editorRef}
          store={store}
          surfaces={surfaces}
          kind={kind}
          background={props.background}
          appDark={appDark}
          settings={settings}
          initialViewport={props.initialViewport}
          onViewportChange={(v) => {
            const c = editorRef.current?.container()
            viewStore.setState({ view: v, size: c ? { width: c.clientWidth, height: c.clientHeight } : viewStore.getState().size })
            props.onViewportChange?.(v)
          }}
          renderSurface={props.renderSurface}
          insets={insets}
          onSurfaceTap={props.onSurfaceTap}
          onDoubleTapObject={onOpenObject}
          onLongPress={onLongPress}
          onOpenLink={(o) => void openLink(o)}
          onOpenComment={(o) => setComment({ id: o.id })}
          playback={playbackView}
          onPlaybackTap={(o) => {
            const pb = usePlayback.getState()
            if (!pb.rec) return false
            pb.seek(Date.parse(o.createdAt) - pb.rec.startedAt - 1500) // a moment before it was written
            if (!pb.playing) pb.toggle()
            return true
          }}
          onVisibleSurfacesChange={props.onVisibleSurfacesChange}
          onObjectsDropped={(files, world) => {
            const imgs = files.filter((f) => f.type.startsWith('image/'))
            if (!imgs.length) toast('Drop images here. Import PDFs, Notability and GoodNotes files from Notebooks & Docs.', 'info')
            imgs.forEach((f) => void insertImageFile(f, world))
          }}
        />
        <ScreenshotDialog shot={shot} onClose={() => setShot(null)} onPaste={(x) => void pasteShot(x)} />
        {!loaded && <div className="absolute inset-0 flex items-center justify-center text-[var(--text-2)]">Loading…</div>}

        {/* Top chrome */}
        <div className="phone-chrome pointer-events-none absolute inset-x-0 top-0 z-10 flex flex-col items-center gap-2 p-3" data-testid="editor-chrome">
          <div className="flex w-full items-start justify-between gap-2">
            <div className="pointer-events-auto min-w-0 max-[699px]:flex-1">{typeof props.header === 'function' ? props.header(store) : props.header}</div>
            <div className="pointer-events-auto flex shrink-0 items-center gap-2">
              <FocusPill />
              {/* phones: pinch to zoom; the zoom buttons would crowd the title out */}
              <div className="contents max-[699px]:hidden">
              <HeaderZoom viewStore={viewStore} editorRef={editorRef} kind={kind} minimap={minimap} onToggleMinimap={() =>
                setMinimap((m) => {
                  localStorage.setItem('orbit-minimap', m ? 'off' : 'on')
                  return !m
                })
              } />
              </div>
              {props.headerRight}
            </div>
          </div>
          {tbSide === 'top' && <div className="pointer-events-auto max-w-full">{toolbar}</div>}
          <div className="pointer-events-auto flex max-w-full flex-col items-center gap-2">
            <SelectionBar store={store} inspectorOpen={inspector} onInspector={() => setInspector((v) => !v)} onScreenshot={() => void takeScreenshot()} />
            <StyleBar
              store={store}
              onCrop={(o) => setCropId(o.id)}
              onReplace={(o) => void replaceImage(o)}
              onLink={() => setLinkFor({ ids: store.getState().selection })}
            />
          </div>
        </div>

        {tbSide === 'bottom' && (
          <div className="phone-chrome pointer-events-none absolute inset-x-0 bottom-0 z-10 flex justify-center p-3" data-testid="toolbar-dock">
            <div className="pointer-events-auto max-w-full">{toolbar}</div>
          </div>
        )}
        {(tbSide === 'left' || tbSide === 'right') && (
          <div
            className={cx('phone-chrome pointer-events-none absolute bottom-0 z-10 flex items-center p-3', tbSide === 'left' ? 'left-0' : 'right-0')}
            style={{ top: 64 }}
            data-testid="toolbar-dock"
          >
            <div className="pointer-events-auto flex max-h-full">{toolbar}</div>
          </div>
        )}

        {props.overlay?.(api)}

        {props.sidePanel}

        {inspector && (
          <div className="absolute z-20" style={{ top: 'var(--chrome-top)', right: 'calc(64px + var(--chrome-right))' }}>
            <CanvasInspector store={store} onClose={() => setInspector(false)} onOpen={onOpenObject} onCreateTaskFromText={createTaskFromText} />
          </div>
        )}

        {props.recordKey && (
          <div className="pointer-events-none absolute inset-x-0 z-10 flex justify-center px-3" style={{ bottom: 'calc(12px + var(--chrome-bottom))' }}>
            <div className="pointer-events-auto">
              <PlaybackBar recordKey={props.recordKey} />
            </div>
          </div>
        )}

        <ViewChrome
          viewStore={viewStore}
          editorRef={editorRef}
          objects={objects}
          kind={kind}
          dark={appDark || props.background.color === 'dark'}
          minimap={minimap}
        />
      </div>
      </InvertContext.Provider>
      {ctxMenu && <ContextMenu at={ctxMenu.at} items={ctxMenu.items} title={ctxMenu.title} onClose={() => setCtxMenu(null)} />}
      <LinkDialog
        open={!!linkFor}
        initial={linkInitial}
        pages={kind === 'document' ? linkPages : []}
        onClose={() => setLinkFor(null)}
        onSave={(link) => {
          const lf = linkFor
          setLinkFor(null)
          if (!lf) return
          if ('make' in lf) {
            if (link) store.getState().commit(lf.make(link))
            return
          }
          const st = store.getState()
          st.commit(lf.ids.map((id) => st.objects[id]).filter(Boolean).map((o) => ({ ...o!, link })) as CanvasObject[])
          toast(link ? 'Link added — tap it with your finger to open' : 'Link removed', 'success')
        }}
      />
      <CommentDialog
        open={!!comment && (!('id' in comment) || !!commentObj)}
        text={commentObj?.type === 'comment' ? commentObj.data.text : ''}
        quote={commentObj?.type === 'comment' ? commentObj.data.quote : comment && !('id' in comment) ? comment.quote : undefined}
        onClose={() => setComment(null)}
        onDelete={() => {
          if (commentObj) store.getState().commit([{ id: commentObj.id, delete: true }])
          setComment(null)
        }}
        onSave={(text) => {
          const c = comment
          setComment(null)
          if (!c) return
          if ('id' in c) {
            if (commentObj?.type === 'comment') store.getState().commit([{ ...commentObj, data: { ...commentObj.data, text } }])
            return
          }
          if (!text.trim() && !c.quote) return
          const o = makeObject('comment', c.ownerId, store.getState().nextZ(c.ownerId), { x: c.at.x, y: c.at.y, width: 30, height: 30 }, { text, quote: c.quote, color: '#ffcc00' })
          store.getState().commit([o])
        }}
      />
      <PhotoPanel
        open={photos}
        anchor={photos ? document.querySelector<HTMLElement>('[data-testid="image-button"]') : null}
        onClose={() => setPhotos(false)}
        onImage={async (f) => {
          await insertImageFile(f)
        }}
      />
      <StickerPanel
        open={stickers}
        onClose={() => setStickers(false)}
        onPlace={(fileId, w, h, natural) =>
          placeAtCenter((s, at) => {
            // a little smaller on small pages
            const k = isBounded(s) ? Math.min(1, (s.width! * 0.4) / Math.max(w, 1)) : 1
            return makeObject('image', s.id, store.getState().nextZ(s.id), { x: at.x, y: at.y, width: w * k, height: h * k }, { fileId, naturalWidth: natural.w, naturalHeight: natural.h })
          })
        }
      />
      <CropDialog
        open={!!cropObj && cropObj.type === 'image'}
        o={cropObj?.type === 'image' ? cropObj : null}
        onClose={() => setCropId(null)}
        onSave={(crop, clip, clipShape, clipRound) => {
          setCropId(null)
          if (cropObj?.type === 'image') store.getState().commit([applyCrop(cropObj, crop, clip, clipShape, clipRound)])
        }}
      />
      <PickerDialog
        open={!!picker}
        title={pickerTitle}
        items={pickerItems}
        onPick={onPick}
        onClose={() => setPicker(null)}
        createLabel="New"
        onCreate={picker && ['task', 'project', 'note'].includes(picker.kind) ? onCreate : undefined}
        emptyText={picker?.kind === 'goal' ? 'No goals yet — create them in Projects → Goals.' : 'Nothing here yet.'}
      />
    </CanvasDataContext.Provider>
  )
}


function ViewChrome({
  viewStore,
  editorRef,
  objects,
  kind,
  dark,
  minimap,
}: {
  viewStore: StoreApi<{ view: Viewport; size: { width: number; height: number } }>
  editorRef: React.RefObject<EditorHandle | null>
  objects: Record<string, CanvasObject>
  kind: 'board' | 'document'
  dark: boolean
  minimap: boolean
}) {
  const view = useStore(viewStore, (s) => s.view)
  const size = useStore(viewStore, (s) => s.size)
  return (
    <div className="safe-bottom pointer-events-none absolute right-3 bottom-3 z-10 flex flex-col items-end gap-2" data-testid="view-chrome">
      {minimap && kind === 'board' && (
        <div className="pointer-events-auto">
          <Minimap
            objects={objects}
            view={view}
            size={size}
            dark={dark}
            onNavigate={(w) => {
              const ed = editorRef.current
              if (!ed) return
              const v = ed.getViewport()
              ed.setViewport({ scale: v.scale, x: size.width / 2 - w.x * v.scale, y: size.height / 2 - w.y * v.scale })
            }}
          />
        </div>
      )}
    </div>
  )
}

/** Zoom controls in the top row, next to the page counter and the other header buttons. */
function HeaderZoom({
  viewStore,
  editorRef,
  kind,
  minimap,
  onToggleMinimap,
}: {
  viewStore: StoreApi<{ view: Viewport; size: { width: number; height: number } }>
  editorRef: React.RefObject<EditorHandle | null>
  kind: 'board' | 'document'
  minimap: boolean
  onToggleMinimap: () => void
}) {
  const scale = useStore(viewStore, (s) => s.view.scale)
  return (
    <ZoomControls
      scale={scale}
      onZoomIn={() => editorRef.current?.zoomBy(1.25)}
      onZoomOut={() => editorRef.current?.zoomBy(0.8)}
      onReset={() => editorRef.current?.zoomTo(1)}
      onFit={() => editorRef.current?.zoomToFit()}
      minimapOn={minimap}
      onMinimap={kind === 'board' ? onToggleMinimap : undefined}
    />
  )
}
