import { useMemo, useRef, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { formatDistanceToNow } from 'date-fns'
import { Ellipsis, LayoutGrid, Plus, Star } from 'lucide-react'
import { db } from '../db/db'
import { createBoard, createWorkspace, deleteBoard } from '../db/repo'
import type { Board } from '../db/types'
import { Page, PageHeader } from '../components/Page'
import { EmptyState, GlassButton, GlassDialog, GlassPanel, GlassPopover, Field, confirmDialog, toast } from '../components/glass'
import { BlobImage } from '../components/BlobImage'
import { paperStyle } from '../canvas/paper'
import { useIsDark } from '../stores/settings'
import { PROJECT_COLORS, cx, nowIso } from '../lib/util'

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

  const create = async () => {
    const b = await createBoard({ workspaceId: filter.kind === 'workspace' ? filter.id : undefined, name: 'Untitled board' })
    nav(`/board/${b.id}`)
  }

  const chip = (f: Filter, label: string, color?: string) => {
    const active = JSON.stringify(f) === JSON.stringify(filter)
    return (
      <button
        key={label + (f.kind === 'workspace' ? f.id : '')}
        onClick={() => setFilter(f)}
        aria-pressed={active}
        className={cx(
          'glass-control flex h-9 shrink-0 items-center gap-2 rounded-full border px-3.5 text-[13px] font-medium',
          active ? 'border-transparent bg-[var(--accent)] text-[var(--on-accent)] hover:bg-[var(--accent)]' : 'hairline bg-[var(--glass-fill)]',
        )}
      >
        {color && <span className="h-2.5 w-2.5 rounded-full" style={{ background: color }} />}
        {label}
      </button>
    )
  }

  return (
    <Page wide>
      <PageHeader
        title="My Workspace"
        subtitle="Infinite boards for thinking freely."
        actions={
          <GlassButton variant="primary" icon={<Plus size={18} />} onClick={create}>
            New board
          </GlassButton>
        }
      />
      <div className="no-scrollbar mb-4 flex items-center gap-2 overflow-x-auto pb-1">
        {chip({ kind: 'all' }, 'All boards')}
        {chip({ kind: 'favorites' }, 'Favourites')}
        {chip({ kind: 'planner' }, 'Daily planner boards')}
        {workspaces.map((w) => chip({ kind: 'workspace', id: w.id }, w.name, w.color))}
        <button onClick={() => setNewWs(true)} className="glass-control flex h-9 shrink-0 items-center gap-1 rounded-full px-3 text-[13px] text-[var(--accent-text)]">
          <Plus size={15} /> Workspace
        </button>
        <input className="field ml-auto h-9 min-h-9 w-44 shrink-0 py-1 text-[14px]" placeholder="Search boards" value={q} onChange={(e) => setQ(e.target.value)} />
      </div>

      {!shown.length ? (
        <GlassPanel className="mt-2">
          <EmptyState
            icon={<LayoutGrid size={26} />}
            title={q ? 'No boards match your search' : 'No boards here yet'}
            body="A board is an infinite canvas for handwriting, sticky notes, tasks, PDFs and widgets."
            action={
              <GlassButton variant="primary" icon={<Plus size={18} />} onClick={create}>
                Create a board
              </GlassButton>
            }
          />
        </GlassPanel>
      ) : (
        <div className="grid grid-cols-[repeat(auto-fill,minmax(220px,1fr))] gap-4">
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
    </Page>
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
            if (await confirmDialog({ title: `Delete “${board.name}”?`, body: 'Everything on this board will be deleted. This cannot be undone.', confirmLabel: 'Delete', danger: true })) {
              await deleteBoard(board.id)
              await db.thumbs.delete(`board:${board.id}`)
              toast('Board deleted')
            }
          }}
        >
          Delete board
        </button>
      </GlassPopover>
    </div>
  )
}
