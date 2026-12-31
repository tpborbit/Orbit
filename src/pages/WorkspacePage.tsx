import { useMemo, useRef, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { formatDistanceToNow } from 'date-fns'
import { Ellipsis, LayoutGrid, PencilLine, Plus, Star } from 'lucide-react'
import { db } from '../db/db'
import { createBoard, createWorkspace } from '../db/repo'
import { trashBoard } from '../db/trash'
import type { Board } from '../db/types'
import { askText, PaperButton, PaperChip, PaperChips, PaperEmpty, PaperField, PaperHeader, PaperPage } from '../app/paper'
import { GlassButton, GlassDialog, GlassPopover, Field, confirmDialog, toast } from '../components/glass'
import { getDayNotebook } from '../features/nativeShell/nativeShell'
import { isAndroidApp } from '../native'
import { BlobImage } from '../components/BlobImage'
import { paperStyle } from '../canvas/paper'
import { useIsDark } from '../stores/settings'
import { PROJECT_COLORS, nowIso, toDateKey } from '../lib/util'

type Filter = { kind: 'all' } | { kind: 'favorites' } | { kind: 'planner' } | { kind: 'workspace'; id: string }

export function WorkspacePage() {
  const nav = useNavigate()
  const boards = useLiveQuery(() => db.boards.toArray(), []) ?? []
  const workspaces = useLiveQuery(() => db.workspaces.toArray(), []) ?? []
  const [filter, setFilter] = useState<Filter>({ kind: 'all' })
  const [q, setQ] = useState('')
  const [newWs, setNewWs] = useState(false)
  const [wsName, setWsName] = useState('')

  const shown = useMemo(() => {
    let b = boards
    if (filter.kind === 'favorites') b = b.filter((x) => x.favorite)
    else if (filter.kind === 'planner') b = b.filter((x) => x.plannerDate)
    else if (filter.kind === 'workspace') b = b.filter((x) => x.workspaceId === filter.id)
    else b = b.filter((x) => !x.plannerDate)
    const s = q.trim().toLowerCase()
    if (s) b = b.filter((x) => x.name.toLowerCase().includes(s))
    return [...b].sort((a, b2) => b2.updatedAt.localeCompare(a.updatedAt))
  }, [boards, filter, q])

  const create = async (name: string) => {
    const b = await createBoard({ workspaceId: filter.kind === 'workspace' ? filter.id : undefined, name })
    nav(`/board/${b.id}`)
  }

  const chip = (f: Filter, label: string, color?: string) => (
    <PaperChip key={label + (f.kind === 'workspace' ? f.id : '')} on={JSON.stringify(f) === JSON.stringify(filter)} onClick={() => setFilter(f)}>
      {color && <span className="h-2.5 w-2.5 rounded-full" style={{ background: color }} />}
      {label}
    </PaperChip>
  )

  // the iPad asks for the name first
  const add = () =>
    isAndroidApp ? askText({ title: 'New board', placeholder: 'Board name', button: 'Create', done: (name) => name.trim() && void create(name.trim()) }) : void create('Untitled board')

  return (
    <PaperPage>
      <PaperHeader
        title="My Workspace"
        eyebrow="Boards: infinite canvases"
        actions={
          <>
            <PaperButton icon={<PencilLine size={16} />} onClick={() => void getDayNotebook(toDateKey()).then((d) => nav(`/doc/${d.id}`))}>
              Today canvas
            </PaperButton>
            <PaperButton variant="primary" icon={<Plus size={17} />} onClick={add}>
              New board
            </PaperButton>
          </>
        }
      />
      {boards.length > 0 && (
        <>
          <PaperChips label="Which boards">
            {chip({ kind: 'all' }, 'All boards')}
            {chip({ kind: 'favorites' }, 'Favourites')}
            {boards.some((b) => b.plannerDate) && chip({ kind: 'planner' }, 'Daily planner boards')}
            {workspaces.map((w) => chip({ kind: 'workspace', id: w.id }, w.name, w.color))}
            <PaperChip onClick={() => setNewWs(true)}>
              <Plus size={14} /> Workspace
            </PaperChip>
          </PaperChips>
          {boards.length > 6 && <PaperField aria-label="Search boards" placeholder="Search boards" value={q} onChange={(e) => setQ(e.target.value)} />}
        </>
      )}

      {!shown.length ? (
        <PaperEmpty
          icon={<LayoutGrid size={28} />}
          title={q ? 'No boards match your search' : 'No boards yet'}
          body="A board is an infinite canvas for notes, pictures and ideas."
          action={
            <PaperButton variant="primary" icon={<Plus size={17} />} onClick={add}>
              New board
            </PaperButton>
          }
        />
      ) : (
        <div className="grid grid-cols-[repeat(auto-fill,minmax(160px,1fr))] gap-4">
          {shown.map((b) => (
            <BoardCard key={b.id} board={b} workspaces={workspaces} />
          ))}
        </div>
      )}

      <GlassDialog
        open={newWs}
        onClose={() => setNewWs(false)}
        title="New workspace"
        width={400}
        footer={
          <>
            <GlassButton onClick={() => setNewWs(false)}>Cancel</GlassButton>
            <GlassButton
              variant="primary"
              onClick={async () => {
                if (!wsName.trim()) return
                const w = await createWorkspace(wsName.trim(), PROJECT_COLORS[workspaces.length % PROJECT_COLORS.length])
                setWsName('')
                setNewWs(false)
                setFilter({ kind: 'workspace', id: w.id })
              }}
            >
              Create
            </GlassButton>
          </>
        }
      >
        <Field label="Name">
          <input className="field" value={wsName} onChange={(e) => setWsName(e.target.value)} placeholder="e.g. SAT prep" data-autofocus />
        </Field>
      </GlassDialog>
    </PaperPage>
  )
}

function BoardCard({ board, workspaces }: { board: Board; workspaces: Array<{ id: string; name: string }> }) {
  const nav = useNavigate()
  const thumb = useLiveQuery(() => db.thumbs.get(`board:${board.id}`), [board.id])
  const dark = useIsDark()
  const paper = paperStyle(board.background.color, dark)
  const count = useLiveQuery(() => db.canvasObjects.where('ownerId').equals(board.id).count(), [board.id])
  const menuRef = useRef<HTMLButtonElement>(null)
  const [menu, setMenu] = useState(false)
  return (
    <div className="group relative">
      <button
        onClick={() => nav(`/board/${board.id}`)}
        className="glass glass-control block w-full overflow-hidden rounded-[22px] text-left transition-transform hover:-translate-y-0.5"
      >
        <div className="relative aspect-[4/3] overflow-hidden" style={{ background: paper.bg === 'transparent' ? 'var(--glass-fill)' : paper.bg }}>
          {thumb?.blob ? (
            <BlobImage blob={thumb.blob} alt="" className="h-full w-full object-cover" />
          ) : (
            <div className="flex h-full items-center justify-center text-[13px]" style={{ color: paper.cardText2 }}>
              {count ? `${count} objects` : 'Empty board'}
            </div>
          )}
        </div>
        <div className="px-4 py-3">
          <div className="truncate pr-8 text-[15px] font-semibold">{board.name}</div>
          <div className="text-[12px] text-[var(--text-2)]">Edited {formatDistanceToNow(new Date(board.updatedAt), { addSuffix: true })}</div>
        </div>
      </button>
      {board.favorite && <Star size={16} className="absolute top-3 left-3" fill="#ffcc00" color="#ffb800" />}
      <GlassButton
        ref={menuRef}
        variant="glass"
        iconOnly
        size="sm"
        aria-label="Board options"
        icon={<Ellipsis size={18} />}
        className="absolute right-2 bottom-3"
        onClick={() => setMenu((m) => !m)}
      />
      <GlassPopover anchor={menuRef.current} open={menu} onClose={() => setMenu(false)} className="w-56">
        <button className="glass-control flex h-10 w-full items-center rounded-[10px] px-3 text-[14px]" onClick={() => (setMenu(false), void db.boards.update(board.id, { favorite: !board.favorite }))}>
          {board.favorite ? 'Remove from favourites' : 'Add to favourites'}
        </button>
        <div className="px-3 pt-2 pb-1 text-[11px] font-semibold text-[var(--text-3)] uppercase">Move to workspace</div>
        <button className="glass-control flex h-9 w-full items-center rounded-[10px] px-3 text-[14px]" onClick={() => (setMenu(false), void db.boards.update(board.id, { workspaceId: undefined, updatedAt: nowIso() }))}>
          {!board.workspaceId ? '✓ ' : ''}None
        </button>
        {workspaces.map((w) => (
          <button key={w.id} className="glass-control flex h-9 w-full items-center rounded-[10px] px-3 text-[14px]" onClick={() => (setMenu(false), void db.boards.update(board.id, { workspaceId: w.id, updatedAt: nowIso() }))}>
            {board.workspaceId === w.id ? '✓ ' : ''}
            {w.name}
          </button>
        ))}
        <div className="my-1 h-px bg-[var(--separator)]" />
        <button
          className="glass-control flex h-10 w-full items-center rounded-[10px] px-3 text-[14px] text-[var(--danger)]"
          onClick={async () => {
            setMenu(false)
            if (await confirmDialog({ title: `Delete “${board.name}”?`, body: 'You can restore it from the Recycle Bin for 30 days.', confirmLabel: 'Delete', danger: true })) {
              await trashBoard(board.id)
              toast('Moved to the Recycle Bin')
            }
          }}
        >
          Delete board
        </button>
      </GlassPopover>
    </div>
  )
}
