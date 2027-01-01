import { useEffect, useMemo, useRef, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { ChevronLeft, Download, Ellipsis, Star, Trash2 } from 'lucide-react'
import { db } from '../db/db'
import { isIosApp } from '../native'
import { trashBoard } from '../db/trash'
import type { Board, Viewport } from '../db/types'
import { EditorWorkspace, SaveIndicator } from '../canvas/EditorWorkspace'
import type { EditorHandle } from '../canvas/CanvasEditor'
import type { EditorStore } from '../canvas/store'
import { GlassButton, GlassPopover, GlassSegmentedControl, confirmDialog, toast } from '../components/glass'
import { PAPER_COLORS, PAPER_PATTERNS } from '../canvas/paper'
import { debounce, downloadBlob, cx, nowIso } from '../lib/util'
import type { Surface } from '../canvas/surface'

export function BoardPage() {
  const { id = '' } = useParams()
  const board = useLiveQuery(() => db.boards.get(id), [id])
  if (board === undefined) return isIosApp ? null : <div className="flex h-full items-center justify-center text-[var(--text-2)]">Loading…</div>
  if (!board) return <NotFound />
  // iPad: whiteboards open in the native editor (one big canvas)
  if (isIosApp) return <NativeBoard key={board.id} board={board} />
  return <BoardEditor key={board.id} board={board} />
}

function NativeBoard({ board }: { board: Board }) {
  const nav = useNavigate()
  const started = useRef(false)
  useEffect(() => {
    if (started.current) return
    started.current = true
    void import('../features/nativeEditor/nativeEditor')
      .then((m) => m.openNativeBoard(board))
      .then((r) => {
        if (r.reason === 'open' && r.docId) nav(`/doc/${r.docId}${r.pageId ? `?pageId=${r.pageId}` : ''}`, { replace: true })
        else if (r.reason === 'go' && r.to) nav(r.to, { replace: true })
        else if (window.history.length > 1) nav(-1)
        else nav('/workspace')
      })
      .catch((e) => {
        toast(`This board couldn’t open: ${(e as Error).message}`, 'error')
        nav('/workspace')
      })
    // once per board
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return null
}

function NotFound() {
  const nav = useNavigate()
  return (
    <div className="flex h-full flex-col items-center justify-center gap-3">
      <div className="text-[17px] font-semibold">This board no longer exists.</div>
      <GlassButton variant="primary" onClick={() => nav('/workspace')}>
        Back to My Workspace
      </GlassButton>
    </div>
  )
}

export function captureBoardThumb(editor: EditorHandle | null, boardId: string) {
  const st = editor?.stage()
  const layer = st?.getLayers()[1]
  if (!st || !layer || !st.width()) return
  try {
    layer.toBlob({ pixelRatio: Math.min(0.5, 420 / st.width()), mimeType: 'image/png' }).then((blob) => {
      if (blob) void db.thumbs.put({ key: `board:${boardId}`, blob: blob as Blob, createdAt: nowIso() })
    })
  } catch {
    /* tainted / unavailable — thumbnails are optional */
  }
}

function BoardEditor({ board }: { board: Board }) {
  const nav = useNavigate()
  const editorRef = useRef<EditorHandle>(null)
  const storeRef = useRef<EditorStore | null>(null)
  const menuRef = useRef<HTMLButtonElement>(null)
  const [menu, setMenu] = useState(false)
  const [title, setTitle] = useState(board.name)
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const surfaces: Surface[] = useMemo(() => [{ id: board.id, x: 0, y: 0 }], [board.id])
  const hasSavedViewport = board.viewport.x !== 0 || board.viewport.y !== 0 || board.viewport.scale !== 1
  const [initial] = useState<Viewport>(() => board.viewport)

  const saveViewport = useMemo(() => debounce((v: Viewport) => void db.boards.update(board.id, { viewport: v }), 700), [board.id])
  useEffect(() => () => saveViewport.flush(), [saveViewport])

  // Keep a small preview for the workspace grid
  useEffect(() => {
    const st = storeRef.current
    if (!st) return
    const snap = debounce(() => captureBoardThumb(editorRef.current, board.id), 2500)
    const unsub = st.subscribe((s, prev) => {
      if (s.saveStatus === 'saved' && prev.saveStatus !== 'saved') {
        snap()
        void db.boards.update(board.id, { updatedAt: nowIso() })
      }
    })
    return () => {
      unsub()
      snap.cancel()
    }
  }, [board.id])

  const rename = (name: string) => {
    const n = name.trim() || 'Untitled board'
    setTitle(n)
    void db.boards.update(board.id, { name: n, updatedAt: nowIso() })
  }

  const exportPng = async () => {
    setMenu(false)
    const ed = editorRef.current
    if (!ed) return
    const before = ed.getViewport()
    ed.zoomToFit()
    await new Promise((r) => setTimeout(r, 250))
    const st = ed.stage()!
    const layer = st.getLayers()[1]
    try {
      const blob = (await layer.toBlob({ pixelRatio: Math.min(4, Math.max(1, 3000 / st.width())) })) as Blob
      downloadBlob(blob, `${board.name || 'board'}.png`)
      toast('Board exported as PNG', 'success')
    } catch (e) {
      toast(`Export failed: ${(e as Error).message}`, 'error')
    } finally {
      ed.setViewport(before)
    }
  }

  const back = () => nav(board.plannerDate ? `/planner?date=${board.plannerDate}` : '/workspace')

  const header = (store: EditorStore) => (
    <div className="glass glass-lg flex h-12 max-w-[min(440px,calc(100vw-400px))] min-w-[180px] items-center gap-1 rounded-[18px] pr-3 pl-1 max-[699px]:max-w-none max-[699px]:min-w-0">
      <GlassButton iconOnly size="sm" aria-label="Back" icon={<ChevronLeft size={22} />} onClick={back} />
      <input
        className="min-w-0 flex-1 truncate bg-transparent text-[15px] font-semibold outline-none"
        value={title}
        aria-label="Board name"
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
        aria-label={board.favorite ? 'Remove from favourites' : 'Add to favourites'}
        icon={<Star size={19} fill={board.favorite ? '#ffcc00' : 'none'} color={board.favorite ? '#ffb800' : 'currentColor'} />}
        onClick={() => void db.boards.update(board.id, { favorite: !board.favorite })}
      />
      <GlassButton ref={menuRef} variant="glass" iconOnly aria-label="Board options" icon={<Ellipsis size={20} />} onClick={() => setMenu((m) => !m)} />
      <GlassPopover anchor={menuRef.current} open={menu} onClose={() => setMenu(false)} className="w-72 p-3">
        <div className="mb-2 text-[12px] font-semibold text-[var(--text-2)]">Paper</div>
        <div className="mb-3 flex gap-2">
          {PAPER_COLORS.map((c) => (
            <button
              key={c.value}
              aria-label={c.label}
              title={c.label}
              onClick={() => void db.boards.update(board.id, { background: { ...board.background, color: c.value } })}
              className={cx('h-9 w-9 rounded-full border border-black/15', board.background.color === c.value && 'ring-2 ring-[var(--accent)] ring-offset-2 ring-offset-[var(--glass-solid)]')}
              style={{ background: c.swatch }}
            />
          ))}
        </div>
        <GlassSegmentedControl
          size="sm"
          label="Pattern"
          value={board.background.pattern}
          onChange={(pattern) => void db.boards.update(board.id, { background: { ...board.background, pattern } })}
          options={PAPER_PATTERNS}
        />
        <div className="mt-4 mb-1 text-[12px] font-semibold text-[var(--text-2)]">Project</div>
        <select className="field w-full" value={board.projectId ?? ''} onChange={(e) => void db.boards.update(board.id, { projectId: e.target.value || undefined })}>
          <option value="">Not linked</option>
          {projects.map((p) => (
            <option key={p.id} value={p.id}>
              {p.icon} {p.name}
            </option>
          ))}
        </select>
        <div className="my-3 h-px bg-[var(--separator)]" />
        <button className="glass-control flex h-10 w-full items-center gap-3 rounded-[10px] px-2 text-[14px]" onClick={exportPng}>
          <Download size={17} /> Export as PNG
        </button>
        <button
          className="glass-control flex h-10 w-full items-center gap-3 rounded-[10px] px-2 text-[14px] text-[var(--danger)]"
          onClick={async () => {
            setMenu(false)
            if (await confirmDialog({ title: `Delete “${board.name}”?`, body: 'You can restore it from the Recycle Bin for 30 days.', confirmLabel: 'Delete board', danger: true })) {
              await trashBoard(board.id)
              toast('Moved to the Recycle Bin')
              back()
            }
          }}
        >
          <Trash2 size={17} /> Delete board
        </button>
      </GlassPopover>
    </>
  )

  return (
    <EditorWorkspace
      kind="board"
      recordKey={board.id}
      recordTitle={board.name}
      surfaces={surfaces}
      background={board.background}
      initialViewport={hasSavedViewport ? initial : undefined}
      onViewportChange={saveViewport}
      header={header}
      headerRight={headerRight}
      editorRef={editorRef}
      storeRef={storeRef}
      onReady={(ed, store) => {
        if (!hasSavedViewport) {
          if (Object.keys(store.getState().objects).length) ed.zoomToFit()
          else {
            const c = ed.container()
            ed.setViewport({ scale: 1, x: (c?.clientWidth ?? 0) / 2, y: (c?.clientHeight ?? 0) / 3 })
          }
        }
      }}
    />
  )
}
