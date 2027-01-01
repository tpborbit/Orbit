import { OrbitNative, isAndroidApp, isIosApp } from '../native'
import { bringFile, isHere } from '../sync/bring'
import { backTarget } from '../lib/backTarget'
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { Image as KImage, Rect, Text } from 'react-konva'
import {
  ClipboardPaste,
  Contrast,
  Files,
  ChevronLeft,
  ChevronRight,
  Copy,
  Download,
  Ellipsis,
  FilePlus2,
  PanelLeft,
  Search,
  X,
  Star,
  Trash2,
  MonitorPlay,
} from 'lucide-react'
import { db } from '../db/db'
import { duplicateDocument } from '../db/repo'
import { trashDocument } from '../db/trash'
import type { CanvasObject, DocPage, OrbitDocument } from '../db/types'
import { EditorWorkspace, SaveIndicator, type WorkspaceApi } from '../canvas/EditorWorkspace'
import type { EditorHandle, LongPressInfo } from '../canvas/CanvasEditor'
import { TextSelectionLayer, type TextSel } from '../pdf/TextSelection'
import { cachedGlyphs, glyphAt, loadGlyphs, wordAt } from '../pdf/textSelect'
import { copyPages, onPageClipboard, pageClipboard, preparePaste } from '../pdf/pageClipboard'
import type { EditorStore } from '../canvas/store'
import { layoutPages, type Surface } from '../canvas/surface'
import { useSettledView, useViewScale } from '../canvas/context'
import { usePdfPageBitmap, usePdfRegion } from '../canvas/media'
import { TemplateLines } from '../canvas/nodes'
import { pageFileId, pageLinks } from '../pdf/pdf'
import { searchPdf, type SearchHit } from '../pdf/search'
import { PageSidebar } from '../pdf/PageSidebar'
import { closeWithZoom } from '../lib/motion'
import { useOpenDocs } from '../features/docs/openDocs'
import { nativeEditorCanOpen, nativeEditorEnabled, openNativeEditor } from '../features/nativeEditor/nativeEditor'
import { NativePicker, type NativeRequest } from '../features/nativeEditor/NativePicker'
import { useCurrentPage } from '../features/share/incoming'
import { ExportDialog, type PresentOptions } from '../pdf/ExportDialog'
import { PresentMode } from '../pdf/PresentMode'
import { AddPageDialog, type NewPagesPlan } from '../pdf/AddPageDialog'
import { GlassButton, GlassDialog, GlassPanel, GlassPopover, Field, GlassSegmentedControl, confirmDialog, toast } from '../components/glass'
import { cx, debounce, nowIso, PHONE_QUERY, PHONE_UI_SCALE, useMedia, useNarrow, usePhoneUiSize } from '../lib/util'
import { PAPER_COLORS } from '../canvas/paper'
import { invertColor } from '../canvas/context'

const PAPER_FILL: Record<string, string> = { white: '#ffffff', cream: '#fbf6e9', dark: '#1c1d21', transparent: '#ffffff' }

/** Page background inside the canvas: PDF bitmap at zoom-appropriate resolution, or a template. */
function PageBackground({ doc, page, at, visible, highlights, current }: { doc: OrbitDocument; page: DocPage; at: { x: number; y: number }; visible: boolean; highlights?: SearchHit['rects']; current?: boolean }) {
  const scale = useViewScale()
  const isPdf = page.source.kind === 'pdf'
  const fileId = pageFileId(doc, page)
  const inv = !!doc.invert
  const index = isPdf ? (page.source as { index: number }).index : 0
  const { bmp, error } = usePdfPageBitmap(fileId, index, scale * (window.devicePixelRatio || 1), visible && isPdf && !!fileId, inv)
  // zoomed in past what the whole-page image holds: draw the part on screen sharp (like Goodnotes)
  const sv = useSettledView()
  const dpr = window.devicePixelRatio || 1
  const want = sv ? sv.scale * dpr : 0
  const has = bmp ? bmp.canvas.width / page.width : 0
  let region: { x: number; y: number; w: number; h: number } | null = null
  if (sv && isPdf && !inv && visible && bmp && want > has * 1.15) {
    // the screen in page points, plus a margin so small pans stay sharp
    const vx = -sv.x / sv.scale - at.x
    const vy = -sv.y / sv.scale - at.y
    const vw = sv.width / sv.scale
    const vh = sv.height / sv.scale
    const m = 0.15
    const x0 = Math.max(0, vx - vw * m)
    const y0 = Math.max(0, vy - vh * m)
    const x1 = Math.min(page.width, vx + vw * (1 + m))
    const y1 = Math.min(page.height, vy + vh * (1 + m))
    if (x1 > x0 && y1 > y0) region = { x: x0, y: y0, w: x1 - x0, h: y1 - y0 }
  }
  const tile = usePdfRegion(fileId, index, region, want, !!region)
  const paper = isPdf ? '#ffffff' : PAPER_FILL[doc.paper]
  return (
    <>
      <Rect width={page.width} height={page.height} fill={inv ? invertColor(paper) : paper} listening={false} />
      {isPdf && bmp && <KImage image={bmp.canvas} width={page.width} height={page.height} listening={false} />}
      {tile && <KImage image={tile.canvas} x={tile.x} y={tile.y} width={tile.w} height={tile.h} listening={false} name="pdf-sharp-tile" />}
      {highlights?.map((r, i) => (
        <Rect key={i} x={r.x - 1} y={r.y} width={r.width + 2} height={r.height} fill={current ? 'rgba(255,149,0,0.45)' : 'rgba(255,204,0,0.38)'} cornerRadius={2} listening={false} />
      ))}
      {isPdf && !bmp && !error && <Text width={page.width} y={page.height / 2 - 10} align="center" text="Rendering page…" fill="#8e8e93" fontSize={16} listening={false} />}
      {error && <Text width={page.width} y={page.height / 2 - 10} align="center" text={`Could not render this page: ${error}`} fill="#ff3b30" fontSize={14} listening={false} />}
      {page.source.kind === 'template' && <TemplateLines w={page.width} h={page.height} template={page.source.template} dark={inv ? doc.paper !== 'dark' : doc.paper === 'dark'} />}
      <Rect width={page.width} height={page.height} stroke="rgba(0,0,0,0.12)" strokeWidth={1} listening={false} />
    </>
  )
}

export function DocumentPage() {
  const { id = '' } = useParams()
  const doc = useLiveQuery(async () => (await db.documents.get(id)) ?? null, [id])
  const nav = useNavigate()
  if (doc === undefined) return <OpeningCard title="Opening your notebook…" />
  if (!doc)
    return (
      <div className="flex h-full flex-col items-center justify-center gap-3">
        <div className="text-[17px] font-semibold">This document no longer exists.</div>
        <GlassButton variant="primary" onClick={() => nav('/documents')}>
          Back to Notebooks & Docs
        </GlassButton>
      </div>
    )
  return (
    <LockGate key={doc.id} doc={doc}>
      <DocumentOpener doc={doc} />
    </LockGate>
  )
}

/** a notebook that takes a moment (its PDF is still coming to this device): what is going on, and a way back */
function OpeningCard({ title, note, after = 700 }: { title: string; note?: string; after?: number }) {
  const nav = useNavigate()
  const [show, setShow] = useState(false)
  useEffect(() => {
    const t = setTimeout(() => setShow(true), after)
    return () => clearTimeout(t)
  }, [after])
  if (!show) return null
  return (
    <div className="flex h-full flex-col items-center justify-center gap-3 px-8 text-center" data-testid="opening-card">
      <div className="h-7 w-7 animate-spin rounded-full border-[3px] border-[var(--text-2)] border-t-transparent opacity-60" aria-hidden />
      <div className="text-[17px] font-semibold">{title}</div>
      {note && <div className="max-w-[380px] text-[14px] text-[var(--text-2)]">{note}</div>}
      <GlassButton onClick={() => nav('/documents', { replace: true })}>Back to Notebooks</GlassButton>
    </div>
  )
}

/** a locked notebook in the Android app: the phone's lock is asked before anything of it is shown, whichever editor opens */
function LockGate({ doc, children }: { doc: OrbitDocument; children: React.ReactNode }) {
  const nav = useNavigate()
  const [open, setOpen] = useState(() => !(isAndroidApp && doc.locked))
  useEffect(() => {
    if (open) return
    let gone = false
    void OrbitNative.notebookUnlock({ id: doc.id, title: doc.title })
      .catch((): { ok: boolean; reason?: string } => ({ ok: false }))
      .then((r) => {
        if (gone) return
        if (r.ok) setOpen(true)
        else {
          if (r.reason) toast(r.reason, 'error')
          nav('/documents', { replace: true })
        }
      })
    return () => void (gone = true)
  }, [open, doc.id, doc.title, nav])
  return open ? <>{children}</> : null
}

/** iPad app with the native editor switched on: the document opens there; "Classic editor" comes back here */
function DocumentOpener({ doc }: { doc: OrbitDocument }) {
  const nav = useNavigate()
  const [params] = useSearchParams()
  const [classic, setClassic] = useState(() => !isIosApp && (params.get('classic') === '1' || !nativeEditorEnabled() || !nativeEditorCanOpen(doc)))
  const started = useRef(false)
  const left = useRef(false)
  const [coming, setComing] = useState(false)
  const [pick, setPick] = useState<{ req: NativeRequest; done: (o: CanvasObject[]) => void } | null>(null)
  useEffect(() => {
    left.current = false
    if (started.current) return () => void (left.current = true)
    // (the classic editor waits for its files too: its pages showed only an error until it was opened again)
    if (!classic) started.current = true
    const start = () => {
    useOpenDocs.getState().open(doc.id)
    openNativeEditor(doc, params.get('pageId') ?? undefined, (req) => new Promise<CanvasObject[]>((done) => setPick({ req, done })))
      .then((r) => {
        if (r.reason === 'open' && r.docId) {
          // another document from the Open tab
          nav(`/doc/${r.docId}${r.pageId ? `?pageId=${r.pageId}` : ''}`, { replace: true })
          return
        }
        if (r.reason === 'go' && r.to) {
          nav(r.to, { replace: true })
          return
        }
        if (r.reason === 'versions') {
          // ⋯ › Version history in the editor: this notebook's versions (with one saved just now)
          void import('../features/versions/versions').then((m) => m.snapshotDoc(doc.id)).finally(() => nav(`/versions?doc=${doc.id}`, { replace: true }))
          return
        }
        if (r.reason === 'classic' && !isIosApp) {
          // same document, same page, in the classic editor
          nav(`/doc/${doc.id}?classic=1${r.pageId ? `&page=${r.pageId}` : ''}`, { replace: true })
          setClassic(true)
        }
        // another page was chosen while the notebook was still opening: stay on it (one step back would open this again)
        else if (!location.hash.startsWith(`#/doc/${doc.id}`)) return
        else if (window.history.length > 1) nav(-1)
        else nav('/documents')
      })
      .catch((e) => {
        toast(`The native editor couldn't open this document: ${(e as Error).message}`, 'error')
        // iPad: back to Notebooks (no web editor there)
        if (isIosApp) nav('/documents')
        else setClassic(true)
      })
    }
    void (async () => {
      // its PDFs that aren't on this device yet come now, before every other notebook's
      const need = [...new Set(doc.pages.map((p) => (p.source.kind === 'pdf' ? (p.source.fileId ?? doc.fileId) : undefined)).filter((x): x is string => !!x))]
      const gone: string[] = []
      for (const f of need) if (!(await isHere(f))) gone.push(f)
      if (gone.length) {
        setComing(true)
        // one at a time, as everywhere else: a notebook can be made of many PDFs, too much for the memory together
        let all = true
        for (const f of gone) {
          all = await bringFile(f)
          if (!all || left.current) break
        }
        if (left.current) return
        setComing(false)
        // (the classic editor opens all the same: what is written on the pages can be seen without them)
        if (!all && !classic) {
          toast(navigator.onLine ? `“${doc.title}” isn’t on this device yet. Try again in a moment.` : `“${doc.title}” isn’t on this device yet. Connect to the internet to get it.`, 'error')
          nav('/documents', { replace: true })
          return
        }
      }
      if (!left.current && !classic) start()
    })()
    return () => {
      left.current = true
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [classic, doc.id])
  if (!classic)
    return (
      <div className="flex h-full items-center justify-center text-[var(--text-2)]" data-testid="native-editor-open">
        {pick ? (
          <NativePicker
            key={pick.req.kind + pick.req.x}
            req={pick.req}
            onDone={(objs) => {
              pick.done(objs)
              setPick(null)
            }}
          />
        ) : coming ? (
          <OpeningCard after={300} title={`Getting “${doc.title}”`} note="It comes before your other notebooks, and opens by itself." />
        ) : null /* the native editor opens over this (the last page stays on screen while it does) */}
      </div>
    )
  if (coming) return <OpeningCard after={300} title={`Getting “${doc.title}”`} note="It comes before your other notebooks, and opens by itself." />
  return <DocumentEditor doc={doc} />
}

function DocumentEditor({ doc }: { doc: OrbitDocument }) {
  const nav = useNavigate()
  const [params] = useSearchParams()
  const editorRef = useRef<EditorHandle>(null)
  const storeRef = useRef<EditorStore | null>(null)
  const surfaces = useMemo(() => layoutPages(doc.id, doc.pages), [doc.id, doc.pages])
  useEffect(() => useOpenDocs.getState().open(doc.id), [doc.id])
  // a file shared into Orbit can be added before / after the page you're on
  useEffect(() => () => useCurrentPage.getState().set(null, null), [doc.id])
  const [current, setCurrent] = useState<string | null>(null)
  const narrow = useNarrow() // phones: two-row toolbar, so pages start lower
  const phone = useMedia(PHONE_QUERY)
  const phoneSize = usePhoneUiSize()
  const chromeScale = phone ? PHONE_UI_SCALE[phoneSize] : 1
  const [thumbs, setThumbs] = useState(() => window.innerWidth >= 1000 && localStorage.getItem('orbit-thumbs') !== 'off')
  // swipe in from the left edge to show the page panel; swipe it back to the left to hide it (fingers only — the pen keeps drawing)
  useEffect(() => {
    let start: { id: number; x: number; y: number; open: boolean } | null = null
    const down = (e: PointerEvent) => {
      if (e.pointerType !== 'touch' || (e.target as HTMLElement).closest?.('[data-testid="page-grid"],[role="dialog"]')) return
      const panel = document.querySelector('[aria-label="Pages"]')?.getBoundingClientRect()
      if (!thumbs && e.clientX <= 28) start = { id: e.pointerId, x: e.clientX, y: e.clientY, open: true }
      else if (thumbs && panel && e.clientX <= panel.right && e.clientY >= panel.top) start = { id: e.pointerId, x: e.clientX, y: e.clientY, open: false }
      else start = null
    }
    const move = (e: PointerEvent) => {
      if (!start || e.pointerId !== start.id) return
      const dx = e.clientX - start.x
      const dy = Math.abs(e.clientY - start.y)
      if (dy > 40 && dy > Math.abs(dx)) return void (start = null) // a vertical scroll or reorder
      if (Math.abs(dx) > 60 && Math.abs(dx) > dy * 2 && (start.open ? dx > 0 : dx < 0)) {
        const show = start.open
        start = null
        setThumbs(show)
        localStorage.setItem('orbit-thumbs', show ? 'on' : 'off')
      }
    }
    const up = () => (start = null)
    window.addEventListener('pointerdown', down, true)
    window.addEventListener('pointermove', move, true)
    window.addEventListener('pointerup', up, true)
    window.addEventListener('pointercancel', up, true)
    return () => {
      window.removeEventListener('pointerdown', down, true)
      window.removeEventListener('pointermove', move, true)
      window.removeEventListener('pointerup', up, true)
      window.removeEventListener('pointercancel', up, true)
    }
  }, [thumbs])
  const [title, setTitle] = useState(doc.title)
  const [menu, setMenu] = useState(false)
  const [info, setInfo] = useState(false)
  const [exporting, setExporting] = useState(false)
  /** export only these pages (null = whole document) */
  const [exportPages, setExportPages] = useState<string[] | null>(null)
  const [presenting, setPresenting] = useState<PresentOptions | null>(null)
  const [addOpen, setAddOpen] = useState(false)
  const [search, setSearch] = useState<{ open: boolean; q: string; hits: SearchHit[]; active: number; busy: boolean; done: number }>({ open: false, q: '', hits: [], active: 0, busy: false, done: 0 })
  const searchSignal = useRef({ cancelled: false })
  const menuRef = useRef<HTMLButtonElement>(null)
  // the page you're on; if it was just removed, stay at the same place (not page 1) until the view reports the new page
  const lastIndex = useRef(0)
  const found = surfaces.findIndex((s) => s.id === current)
  const pageIndex = found >= 0 ? found : Math.min(lastIndex.current, Math.max(0, surfaces.length - 1))
  lastIndex.current = pageIndex
  const currentPage = doc.pages[pageIndex]
  useEffect(() => useCurrentPage.getState().set(doc.id, currentPage?.id ?? null), [doc.id, currentPage?.id])

  const saveLast = useMemo(() => debounce((pageId: string) => void db.documents.update(doc.id, { lastPageId: pageId }), 1000), [doc.id])
  useEffect(() => {
    const f = () => saveLast.flush()
    window.addEventListener('pagehide', f)
    document.addEventListener('visibilitychange', f)
    return () => {
      window.removeEventListener('pagehide', f)
      document.removeEventListener('visibilitychange', f)
      f()
    }
  }, [saveLast])

  const pageBySurface = useCallback((sid: string) => doc.pages.find((p) => `${doc.id}:${p.id}` === sid), [doc])
  const onVisible = useCallback(
    (ids: string[], primary: string | null) => {
      // Load the text layer of visible PDF pages so press-and-hold can select words instantly.
      for (const id of ids) {
        const pg = pageBySurface(id)
        const f = pg && pageFileId(doc, pg)
        if (pg && f && pg.source.kind === 'pdf') void loadGlyphs(f, pg.source.index).catch(() => {})
      }
      if (!primary) return
      setCurrent(primary)
      saveLast(primary.split(':')[1])
    },
    [saveLast, pageBySurface, doc],
  )

  const goTo = useCallback(
    (index: number) => {
      const s = surfaces[Math.max(0, Math.min(surfaces.length - 1, index))]
      if (s) editorRef.current?.showSurface(s.id, 'fit-page', true)
    },
    [surfaces],
  )
  /** the page on screen as a picture + where it is (for the shrink-into-cover animation when leaving) */
  const pageSnapshot = () => {
    const ed = editorRef.current
    const st = ed?.stage()
    const cont = ed?.container()
    const sf = surfaces[pageIndex]
    if (!ed || !st || !cont || !sf) return null
    const v = ed.getViewport()
    const cr = cont.getBoundingClientRect()
    const x = v.x + sf.x * v.scale
    const y = v.y + sf.y * v.scale
    const x0 = Math.max(0, x)
    const y0 = Math.max(0, y)
    const x1 = Math.min(cr.width, x + sf.width! * v.scale)
    const y1 = Math.min(cr.height, y + sf.height! * v.scale)
    if (x1 - x0 < 24 || y1 - y0 < 24) return null
    let canvas: HTMLCanvasElement | null = null
    try {
      canvas = st.toCanvas({ x: x0, y: y0, width: x1 - x0, height: y1 - y0, pixelRatio: 1 })
    } catch {
      canvas = null
    }
    return { canvas, rect: { left: cr.left + x0, top: cr.top + y0, width: x1 - x0, height: y1 - y0 } }
  }
  /** show a page as soon as it's in the document (after adding / pasting / moving pages) */
  const pendingPage = useRef<string | null>(null)
  const goToPageId = useCallback((pageId: string) => {
    pendingPage.current = pageId
  }, [])
  useEffect(() => {
    const id = pendingPage.current
    if (!id) return
    const s = surfaces.find((x) => x.id === `${doc.id}:${id}`)
    if (!s) return
    pendingPage.current = null
    // wait a frame so the editor has laid out the new page
    requestAnimationFrame(() => editorRef.current?.showSurface(s.id, 'fit-page', true))
  }, [surfaces, doc.id])

  /* --------------------------- PDF text selection --------------------------- */

  const [textSel, setTextSel] = useState<TextSel | null>(null)
  const onLongPress = useCallback(
    (info: LongPressInfo, api: WorkspaceApi) => {
      if (info.hitId || !info.surface || !info.local) return false
      const pg = pageBySurface(info.surface.id)
      const f = pg && pageFileId(doc, pg)
      if (!pg || !f || pg.source.kind !== 'pdf') return false
      const surfaceId = info.surface.id
      const at = info.local
      const index = pg.source.index
      // Handled here (also when the page's text is still loading); falls back to the normal menu.
      void (async () => {
        let glyphs = cachedGlyphs(f, index) ?? null
        if (!glyphs) {
          try {
            glyphs = await loadGlyphs(f, index)
          } catch (e) {
            // Reading failed — say so; never pretend the page has no text.
            toast(`Couldn’t read this page’s text: ${(e as Error).message}`, 'error')
            api.defaultMenu(info)
            return
          }
        }
        const hasText = glyphs.glyphs.some((g) => g.ch.trim())
        // A thumb covers a lot of the screen: accept text within ~22 screen px of the press.
        const tol = 22 / api.viewStore.getState().view.scale
        const i = hasText ? glyphAt(glyphs, at.x, at.y, tol) : -1
        if (i >= 0) {
          const [a, b] = wordAt(glyphs, i)
          setTextSel({ parts: [{ surfaceId, fileId: f, index, a, b }] })
          return
        }
        if (!hasText) toast('This page has no selectable text — its words are part of the picture (scanned or flattened PDF).', 'info')
        api.defaultMenu(info)
      })()
      return true
    },
    [doc, pageBySurface],
  )
  const pdfPageOf = useCallback(
    (surfaceId: string) => {
      const pg = pageBySurface(surfaceId)
      const f = pg && pg.source.kind === 'pdf' ? pageFileId(doc, pg) : null
      return pg && f && pg.source.kind === 'pdf' ? { fileId: f, index: pg.source.index } : null
    },
    [doc, pageBySurface],
  )
  const overlay = useCallback((api: WorkspaceApi) => (textSel ? <TextSelectionLayer api={api} sel={textSel} onChange={setTextSel} pageOf={pdfPageOf} /> : null), [textSel, pdfPageOf])

  /* ----------------------------- Page clipboard ----------------------------- */

  const [, bumpClip] = useState(0)
  useEffect(() => onPageClipboard(() => bumpClip((n) => n + 1)), [])
  const clip = pageClipboard()
  const copyPage = useCallback(
    (i: number) => {
      const p = doc.pages[i]
      if (!p) return
      copyPages(doc, [p.id], Object.values(storeRef.current?.getState().objects ?? {}))
      toast(`Page ${i + 1} copied — paste it here or in another document`, 'success')
    },
    [doc],
  )
  const pastePagesAfter = useCallback(
    async (i: number) => {
      const prep = preparePaste(doc, i)
      if (!prep) return toast('Copy a page first.', 'info')
      const first = prep.inserted[0]
      if (first) goToPageId(first.id)
      await db.documents.update(doc.id, { pages: prep.pages, updatedAt: nowIso() })
      if (prep.objects.length) storeRef.current?.getState().commit(prep.objects)
      toast(prep.inserted.length === 1 ? 'Page pasted' : `${prep.inserted.length} pages pasted`, 'success')
    },
    [doc, goToPageId],
  )
  /** PDF-backed pages with the file their content comes from (pasted pages may use another file). */
  const pdfPages = useMemo(
    () => doc.pages.flatMap((p) => {
      const f = pageFileId(doc, p)
      return f && p.source.kind === 'pdf' ? [{ id: p.id, fileId: f, index: p.source.index }] : []
    }),
    [doc],
  )
  const goToHit = useCallback(
    (hit: SearchHit | undefined) => {
      if (!hit) return
      const i = doc.pages.findIndex((p) => p.id === hit.pageId)
      if (i >= 0) goTo(i)
    },
    [doc.pages, goTo],
  )
  const runSearch = useCallback(
    async (q: string) => {
      searchSignal.current.cancelled = true
      const signal = { cancelled: false }
      searchSignal.current = signal
      if (!q.trim() || !pdfPages.length) {
        setSearch((s) => ({ ...s, hits: [], active: 0, busy: false, done: 0 }))
        return
      }
      setSearch((s) => ({ ...s, busy: true, hits: [], active: 0, done: 0 }))
      try {
        const files = [...new Set(pdfPages.map((p) => p.fileId))]
        const byFile = new Map<string, SearchHit[]>()
        let offset = 0
        for (const f of files) {
          const idx = [...new Set(pdfPages.filter((p) => p.fileId === f).map((p) => p.index))]
          const base = offset
          byFile.set(f, await searchPdf(f, idx, q, (done) => !signal.cancelled && setSearch((s) => ({ ...s, done: base + done })), signal))
          offset += idx.length
          if (signal.cancelled) return
        }
        // one hit per document page, in page order
        const hits: SearchHit[] = []
        for (const p of pdfPages) {
          const h = byFile.get(p.fileId)?.find((x) => x.pageIndex === p.index)
          if (h) hits.push({ ...h, pageId: p.id })
        }
        if (signal.cancelled) return
        setSearch((s) => ({ ...s, hits, active: 0, busy: false }))
        goToHit(hits[0])
      } catch (e) {
        if (!signal.cancelled) {
          setSearch((s) => ({ ...s, busy: false }))
          toast(`Search failed: ${(e as Error).message}`, 'error')
        }
      }
    },
    [pdfPages, goToHit],
  )
  const stepHit = (d: 1 | -1) =>
    setSearch((s) => {
      if (!s.hits.length) return s
      const active = (s.active + d + s.hits.length) % s.hits.length
      goToHit(s.hits[active])
      return { ...s, active }
    })

  // ?page= deep link (e.g. from a page card on a board or a task)
  const pageParam = params.get('page')
  useEffect(() => {
    if (!pageParam) return
    const i = doc.pages.findIndex((p) => p.id === pageParam)
    if (i >= 0) setTimeout(() => goTo(i), 50)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [pageParam, doc.pages.length])

  const onSurfaceTap = useCallback(
    (s: Surface, p: { x: number; y: number }) => {
      const fileId = s.page ? pageFileId(doc, s.page) : undefined
      if (!s.page || s.page.source.kind !== 'pdf' || !fileId) return false
      const src = s.page.source
      // Links are resolved asynchronously; consume the tap only if a link is hit.
      void pageLinks(fileId, src.index).then((links) => {
        const hit = links.find((l) => p.x >= l.x && p.x <= l.x + l.width && p.y >= l.y && p.y <= l.y + l.height)
        if (!hit) return
        if (hit.pageIndex !== undefined) {
          const target = doc.pages.findIndex((pg) => pg.source.kind === 'pdf' && pg.source.index === hit.pageIndex && pageFileId(doc, pg) === fileId)
          if (target >= 0) goTo(target)
          else toast('That linked page was removed from this document.', 'info')
        } else if (hit.url) {
          void confirmDialog({ title: 'Open link?', body: hit.url, confirmLabel: 'Open' }).then((ok) => ok && window.open(hit.url, '_blank', 'noopener,noreferrer'))
        }
      })
      return false
    },
    [doc, goTo],
  )

  const renderSurface = useCallback(
    (s: Surface, visible: boolean) => {
      if (!s.page) return null
      const src = s.page.source
      const hit = src.kind === 'pdf' ? search.hits.find((h) => h.pageId === s.page!.id) : undefined
      const cur = src.kind === 'pdf' && search.hits[search.active]?.pageId === s.page.id
      return <PageBackground doc={doc} page={s.page} at={{ x: s.x, y: s.y }} visible={visible} highlights={hit?.rects} current={cur} />
    },
    [doc, search.hits, search.active],
  )

  /* ------------------------------ Page ops ------------------------------ */

  const updatePages = async (pages: DocPage[]) => {
    await db.documents.update(doc.id, { pages, updatedAt: nowIso() })
  }
  const addPages = async ({ pages: added, at }: NewPagesPlan) => {
    const pages = [...doc.pages]
    pages.splice(at, 0, ...added)
    if (added[0]) goToPageId(added[0].id)
    await updatePages(pages)
    setAddOpen(false)
    toast(`${added.length} page${added.length === 1 ? '' : 's'} added`, 'success')
  }
  /** Move a page to a new position (annotations are keyed by page id, so they move with it). */
  const movePageTo = async (from: number, to: number) => {
    if (from === to || to < 0 || to >= doc.pages.length) return
    const pages = [...doc.pages]
    const [p] = pages.splice(from, 1)
    pages.splice(to, 0, p)
    // keep looking at the page that was moved
    goToPageId(p.id)
    await updatePages(pages)
  }
  const removePage = async (i: number) => {
    if (doc.pages.length <= 1) return toast('A document needs at least one page.', 'error')
    const p = doc.pages[i]
    const n = await db.canvasObjects.where('ownerId').equals(`${doc.id}:${p.id}`).count()
    const ok = await confirmDialog({
      title: `Remove page ${i + 1}?`,
      body: `${n ? `Its ${n} annotation${n === 1 ? '' : 's'} will be deleted. ` : ''}The original PDF file is not changed.`,
      confirmLabel: 'Remove page',
      danger: true,
    })
    if (!ok) return
    await removePages([p.id])
  }

  /** Remove pages with their annotations — undoable (toolbar Undo, two-finger tap, or the notification). */
  const removePages = async (ids: string[]) => {
    await storeRef.current?.getState().flush()
    const d0 = await db.documents.get(doc.id)
    if (!d0) return
    const removed = d0.pages.map((pg, i) => ({ pg, i })).filter((x) => ids.includes(x.pg.id))
    const owners = ids.map((id) => `${doc.id}:${id}`)
    const objs = await db.canvasObjects.where('ownerId').anyOf(owners).toArray()
    const remove = async () => {
      await db.transaction('rw', db.documents, db.canvasObjects, db.thumbs, async () => {
        await db.canvasObjects.where('ownerId').anyOf(owners).delete()
        await db.thumbs.bulkDelete(owners)
        const cur = await db.documents.get(doc.id)
        if (cur) await db.documents.update(doc.id, { pages: cur.pages.filter((x) => !ids.includes(x.id)), updatedAt: nowIso() })
      })
    }
    const restore = async () => {
      await db.transaction('rw', db.documents, db.canvasObjects, async () => {
        const cur = await db.documents.get(doc.id)
        if (!cur) return
        const pages = [...cur.pages]
        for (const { pg, i } of removed) if (!pages.some((x) => x.id === pg.id)) pages.splice(Math.min(i, pages.length), 0, pg)
        const now = nowIso()
        await db.documents.update(doc.id, { pages, updatedAt: now })
        // (newer than the deletion, so the restored writing also wins on other devices)
        if (objs.length) await db.canvasObjects.bulkPut(objs.map((o) => ({ ...o, updatedAt: now })))
      })
    }
    await remove()
    const step = { undo: restore, redo: remove }
    storeRef.current?.getState().pushCustom(step)
    toast(`${ids.length === 1 ? 'Page' : `${ids.length} pages`} removed`, 'info', {
      duration: 8000,
      action: { label: 'Undo', run: () => storeRef.current?.getState().undoCustom(step) },
    })
  }

  const rename = (v: string) => {
    const t = v.trim() || 'Untitled'
    setTitle(t)
    void db.documents.update(doc.id, { title: t, updatedAt: nowIso() })
  }

  const header = (store: EditorStore) => (
    <div className="glass glass-lg flex h-12 max-w-[min(440px,calc(100vw-530px))] min-w-[180px] items-center gap-1 rounded-[18px] pr-3 pl-1 max-[699px]:max-w-none max-[699px]:min-w-0">
      <GlassButton iconOnly size="sm" aria-label="Back" icon={<ChevronLeft size={22} />} onClick={() => closeWithZoom(doc.id, pageSnapshot(), () => nav(backTarget(doc.folderId ? `/documents?folder=${doc.folderId}` : '/documents')))} />
      <GlassButton iconOnly size="sm" aria-label="Page thumbnails" icon={<PanelLeft size={18} />} active={thumbs} onClick={() => (setThumbs((t) => !t), localStorage.setItem('orbit-thumbs', thumbs ? 'off' : 'on'))} />
      <input
        className="min-w-0 flex-1 truncate bg-transparent text-[15px] font-semibold outline-none"
        value={title}
        aria-label="Document title"
        onChange={(e) => setTitle(e.target.value)}
        onBlur={(e) => rename(e.target.value)}
        onKeyDown={(e) => e.key === 'Enter' && (e.target as HTMLInputElement).blur()}
      />
      <SaveIndicator store={store} />
    </div>
  )

  const headerRight = (
    <>
      <GlassButton
        variant="glass"
        iconOnly
        aria-label="Search in document"
        icon={<Search size={19} />}
        active={search.open}
        onClick={() => setSearch((s) => ({ ...s, open: !s.open }))}
        data-testid="doc-search-button"
      />
      <div className="glass glass-lg flex h-12 items-center gap-0.5 rounded-[18px] px-1" aria-label="Page navigation">
        <GlassButton iconOnly size="sm" className="max-[699px]:hidden" aria-label="Previous page" icon={<ChevronLeft size={18} />} disabled={pageIndex <= 0} onClick={() => goTo(pageIndex - 1)} />
        <span className="flex items-center gap-1 text-[13px] font-medium tabular-nums">
          <input
            aria-label="Page number"
            className="w-9 rounded-md bg-[var(--hover)] py-0.5 text-center outline-none"
            key={pageIndex}
            defaultValue={pageIndex + 1}
            onKeyDown={(e) => {
              if (e.key === 'Enter') {
                goTo(Number((e.target as HTMLInputElement).value) - 1)
                ;(e.target as HTMLInputElement).blur()
              }
            }}
            data-testid="page-input"
          />
          <span className="text-[var(--text-2)]">/ {doc.pages.length}</span>
        </span>
        <GlassButton iconOnly size="sm" className="max-[699px]:hidden" aria-label="Next page" icon={<ChevronRight size={18} />} disabled={pageIndex >= doc.pages.length - 1} onClick={() => goTo(pageIndex + 1)} />
      </div>
      <GlassButton ref={menuRef} variant="glass" iconOnly aria-label="Document options" icon={<Ellipsis size={20} />} onClick={() => setMenu((m) => !m)} />
      <GlassPopover anchor={menuRef.current} open={menu} onClose={() => setMenu(false)} className="w-64">
        <MenuItem icon={<Download size={17} />} label="Export, share or print…" onClick={() => (setMenu(false), setExporting(true))} />
        <MenuItem
          icon={<MonitorPlay size={17} />}
          label="Present"
          onClick={() => {
            setMenu(false)
            void storeRef.current?.getState().flush()
            setPresenting({ pageIds: doc.pages.map((p) => p.id), annotations: true, background: true, start: pageIndex })
          }}
        />
        <MenuItem icon={<FilePlus2 size={17} />} label="Add pages…" onClick={() => (setMenu(false), setAddOpen(true))} />
        <MenuItem icon={<Files size={17} />} label="Copy this page" onClick={() => (setMenu(false), copyPage(pageIndex))} />
        {clip && <MenuItem icon={<ClipboardPaste size={17} />} label={`Paste ${clip.pages.length === 1 ? 'page' : `${clip.pages.length} pages`} after this one`} onClick={() => (setMenu(false), void pastePagesAfter(pageIndex))} />}
        <MenuItem
          icon={<Contrast size={17} />}
          label={doc.invert ? 'Normal colours' : 'Invert colours'}
          onClick={() => (setMenu(false), void db.documents.update(doc.id, { invert: !doc.invert }))}
        />
        <MenuItem icon={<Star size={17} />} label={doc.favorite ? 'Remove from favourites' : 'Add to favourites'} onClick={() => (setMenu(false), void db.documents.update(doc.id, { favorite: !doc.favorite }))} />
        <MenuItem icon={<Ellipsis size={17} />} label="Details & links…" onClick={() => (setMenu(false), setInfo(true))} />
        <MenuItem
          icon={<Copy size={17} />}
          label="Duplicate"
          onClick={async () => {
            setMenu(false)
            await storeRef.current?.getState().flush()
            const c = await duplicateDocument(doc)
            toast('Duplicated', 'success')
            nav(`/doc/${c.id}`)
          }}
        />
        <div className="my-1 h-px bg-[var(--separator)]" />
        <MenuItem
          danger
          icon={<Trash2 size={17} />}
          label="Delete document"
          onClick={async () => {
            setMenu(false)
            if (await confirmDialog({ title: `Delete “${doc.title}”?`, body: 'You can restore it from the Recycle Bin for 30 days.', confirmLabel: 'Delete', danger: true })) {
              await trashDocument(doc)
              toast('Moved to the Recycle Bin')
              nav('/documents')
            }
          }}
        />
      </GlassPopover>
    </>
  )

  const sidePanel = thumbs ? (
    <PageSidebar
      doc={doc}
      current={pageIndex}
      onGo={goTo}
      onAdd={() => setAddOpen(true)}
      onMove={(from, to) => void movePageTo(from, to)}
      onCopy={copyPage}
      onPaste={clip ? (i) => void pastePagesAfter(i) : null}
      onRemove={(i) => void removePage(i)}
      onFlag={(ids, flagged) => {
        void updatePages(doc.pages.map((p) => (ids.includes(p.id) ? { ...p, flagged: flagged || undefined } : p)))
        toast(flagged ? `${ids.length === 1 ? 'Page' : `${ids.length} pages`} flagged` : 'Flag removed', 'success')
      }}
      onCopyMany={(ids) => {
        copyPages(doc, ids, Object.values(storeRef.current?.getState().objects ?? {}))
        toast(`${ids.length} page${ids.length === 1 ? '' : 's'} copied — paste them here or in another document`, 'success')
      }}
      onExportMany={(ids) => {
        setExportPages(ids)
        setExporting(true)
      }}
      onRemoveMany={async (ids) => {
        if (ids.length >= doc.pages.length) {
          toast('A document needs at least one page.', 'error')
          return false
        }
        const ok = await confirmDialog({ title: `Remove ${ids.length} page${ids.length === 1 ? '' : 's'}?`, body: 'Their annotations are deleted too. The original PDF file is not changed.', confirmLabel: 'Remove', danger: true })
        if (!ok) return false
        await removePages(ids)
        return true
      }}
    />
  ) : null

  return (
    <>
      <EditorWorkspace
        kind="document"
        invert={!!doc.invert}
        recordKey={doc.id}
        recordTitle={doc.title}
        surfaces={surfaces}
        background={{ color: doc.paper, pattern: 'none' }}
        header={header}
        headerRight={headerRight}
        sidePanel={
          <>
            {sidePanel}
            {search.open && (
              <SearchPanel
                state={search}
                hasText={pdfPages.length > 0}
                onQuery={(q) => setSearch((s) => ({ ...s, q }))}
                onRun={(q) => void runSearch(q)}
                onStep={stepHit}
                onPick={(i) => {
                  setSearch((s) => ({ ...s, active: i }))
                  goToHit(search.hits[i])
                }}
                onClose={() => {
                  searchSignal.current.cancelled = true
                  setSearch({ open: false, q: '', hits: [], active: 0, busy: false, done: 0 })
                }}
                pageNumber={(h) => doc.pages.findIndex((p) => p.id === h.pageId) + 1}
                total={pdfPages.length}
              />
            )}
          </>
        }
        renderSurface={renderSurface}
        onSurfaceTap={onSurfaceTap}
        onVisibleSurfacesChange={onVisible}
        onLongPress={onLongPress}
        overlay={overlay}
        insets={{ top: Math.round((narrow ? 188 : 132) * chromeScale), left: thumbs ? 162 : 0, right: 0, bottom: 8 }}
        editorRef={editorRef}
        storeRef={storeRef}
        onReady={(ed) => {
          const want = pageParam ?? doc.lastPageId
          const i = Math.max(0, doc.pages.findIndex((p) => p.id === want))
          // short screens (phones in landscape): a whole page would be tiny — fit the width instead
          ed.showSurface(surfaces[i]?.id ?? surfaces[0]?.id, window.innerHeight < 560 ? 'fit-width' : 'fit-page')
        }}
      />
      <AddPageDialog open={addOpen} onClose={() => setAddOpen(false)} doc={doc} index={pageIndex} onAdd={(plan) => void addPages(plan)} />
      <DocInfoDialog open={info} onClose={() => setInfo(false)} doc={doc} />
      <ExportDialog
        open={exporting}
        onClose={() => (setExporting(false), setExportPages(null))}
        doc={doc}
        currentIndex={currentPage ? pageIndex : 0}
        selectedIds={exportPages}
        beforeExport={() => storeRef.current?.getState().flush()}
        onPresent={(o) => {
          void storeRef.current?.getState().flush()
          setExporting(false)
          setExportPages(null)
          setPresenting(o)
        }}
      />
      {presenting && <PresentMode doc={doc} opts={presenting} onClose={() => setPresenting(null)} />}
    </>
  )
}

function MenuItem({ icon, label, onClick, danger }: { icon: React.ReactNode; label: string; onClick: () => void; danger?: boolean }) {
  return (
    <button className={cx('glass-control flex h-10 w-full items-center gap-3 rounded-[10px] px-3 text-[14px]', danger && 'text-[var(--danger)]')} onClick={onClick}>
      {icon}
      {label}
    </button>
  )
}

export function DocInfoDialog({ open, onClose, doc }: { open: boolean; onClose: () => void; doc: OrbitDocument }) {
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const workspaces = useLiveQuery(() => db.workspaces.toArray(), []) ?? []
  const folders = useLiveQuery(() => db.folders.toArray(), []) ?? []
  const upd = (p: Partial<OrbitDocument>) => void db.documents.update(doc.id, { ...p, updatedAt: nowIso() })
  return (
    <GlassDialog open={open} onClose={onClose} title="Details & links" width={460}>
      <div className="flex flex-col gap-4">
        <Field label="Project">
          <select className="field" value={doc.projectId ?? ''} onChange={(e) => upd({ projectId: e.target.value || undefined })}>
            <option value="">None</option>
            {projects.map((p) => (
              <option key={p.id} value={p.id}>
                {p.icon} {p.name}
              </option>
            ))}
          </select>
        </Field>
        <Field label="Linked date" hint="Shows this document on that day in the Planner">
          <input type="date" className="field" value={doc.linkedDate ?? ''} onChange={(e) => upd({ linkedDate: e.target.value || undefined })} />
        </Field>
        <Field label="Workspace">
          <select className="field" value={doc.workspaceId ?? ''} onChange={(e) => upd({ workspaceId: e.target.value || undefined })}>
            <option value="">None</option>
            {workspaces.map((w) => (
              <option key={w.id} value={w.id}>
                {w.name}
              </option>
            ))}
          </select>
        </Field>
        <Field label="Folder">
          <select className="field" value={doc.folderId ?? ''} onChange={(e) => upd({ folderId: e.target.value || undefined })}>
            <option value="">All documents (top level)</option>
            {folders.map((f) => (
              <option key={f.id} value={f.id}>
                {f.name}
              </option>
            ))}
          </select>
        </Field>
        <label className="flex items-center gap-2 text-[14px]">
          <input type="checkbox" className="h-5 w-5 accent-[var(--accent)]" checked={doc.isPlanner} onChange={(e) => upd({ isPlanner: e.target.checked })} />
          Show in Planner as a planner notebook
        </label>
        {doc.kind === 'notebook' && (
          <Field label="Paper colour">
            <GlassSegmentedControl size="sm" value={doc.paper} onChange={(paper) => upd({ paper })} options={PAPER_COLORS.filter((c) => c.value !== 'transparent').map((c) => ({ value: c.value, label: c.label }))} />
          </Field>
        )}
        {doc.fileName && (
          <p className="text-[12px] text-[var(--text-3)]">
            Original file: {doc.fileName} · {doc.pages.length} pages · stored on this device only
          </p>
        )}
      </div>
    </GlassDialog>
  )
}

function SearchPanel({
  state,
  hasText,
  onQuery,
  onRun,
  onStep,
  onPick,
  onClose,
  pageNumber,
  total,
}: {
  state: { q: string; hits: SearchHit[]; active: number; busy: boolean; done: number }
  hasText: boolean
  onQuery: (q: string) => void
  onRun: (q: string) => void
  onStep: (d: 1 | -1) => void
  onPick: (i: number) => void
  onClose: () => void
  pageNumber: (h: SearchHit) => number
  total: number
}) {
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null)
  return (
    <GlassPanel large strong style={{ top: 'var(--chrome-top, 132px)', right: 'calc(64px + var(--chrome-right, 0px))' }} className="anim-pop absolute z-20 flex max-h-[calc(100dvh-220px)] w-[min(340px,calc(100vw-88px))] flex-col rounded-[22px] p-3" aria-label="Search in document">
      <div className="flex items-center gap-2">
        <div className="relative flex-1">
          <Search size={16} className="absolute top-1/2 left-3 -translate-y-1/2 text-[var(--text-3)]" />
          <input
            autoFocus
            className="field h-10 w-full pl-9"
            placeholder="Search words in this PDF"
            value={state.q}
            data-testid="doc-search-input"
            onChange={(e) => {
              onQuery(e.target.value)
              if (timer.current) clearTimeout(timer.current)
              const v = e.target.value
              timer.current = setTimeout(() => onRun(v), 300)
            }}
            onKeyDown={(e) => {
              if (e.key === 'Enter') onStep(e.shiftKey ? -1 : 1)
              if (e.key === 'Escape') onClose()
            }}
          />
        </div>
        <GlassButton iconOnly size="sm" aria-label="Previous match" icon={<ChevronLeft size={17} />} disabled={!state.hits.length} onClick={() => onStep(-1)} />
        <GlassButton iconOnly size="sm" aria-label="Next match" icon={<ChevronRight size={17} />} disabled={!state.hits.length} onClick={() => onStep(1)} />
        <GlassButton iconOnly size="sm" aria-label="Close search" icon={<X size={17} />} onClick={onClose} />
      </div>
      <div className="mt-2 px-1 text-[12px] text-[var(--text-2)]" data-testid="doc-search-status">
        {!hasText
          ? 'This notebook has no PDF text to search.'
          : state.busy
            ? `Searching… ${state.done}/${total} pages`
            : state.q.trim()
              ? state.hits.length
                ? `Found on ${state.hits.length} page${state.hits.length === 1 ? '' : 's'}`
                : 'No matches. Handwriting and scanned pages can’t be searched.'
              : 'Searches the PDF’s text (not handwriting).'}
      </div>
      {state.hits.length > 0 && (
        <div className="scroll-y mt-2 min-h-0 flex-1 overscroll-contain">
          {state.hits.map((h, i) => (
            <button
              key={h.pageId ?? h.pageIndex}
              onClick={() => onPick(i)}
              className={cx('glass-control mb-1 flex w-full flex-col items-start rounded-[12px] px-3 py-2 text-left', i === state.active && 'bg-[var(--accent-soft)]')}
              data-testid="doc-search-hit"
            >
              <span className="text-[12px] font-semibold">Page {pageNumber(h)}</span>
              <span className="line-clamp-2 text-[12px] text-[var(--text-2)]">{h.snippet}</span>
            </button>
          ))}
        </div>
      )}
    </GlassPanel>
  )
}
