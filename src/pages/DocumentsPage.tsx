import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { Breadcrumb, FolderPickerDialog, LocationPicker, createFolder, currentLibraryFolder, descendants, folderPath } from '../features/folders/folders'
import { IconPickerDialog, IconView } from '../features/icons/customIcons'
import { DocDragGhost, consumeDragClick, startDocDrag, useDocDrag } from '../features/folders/docDrag'
import { useLiveQuery } from 'dexie-react-hooks'
import { formatDistanceToNow } from 'date-fns'
import { CheckSquare, Ellipsis, Flag, FileUp, FolderInput, FolderPlus, ListTodo, Lock, NotebookPen, Plus, Star, Trash2 } from 'lucide-react'
import { db } from '../db/db'
import { OrbitNative, isAndroidApp, isIosApp } from '../native'
import { useNativeDocDrag } from '../features/folders/nativeDocDrag'
import { duplicateDocument } from '../db/repo'
import { trashDocument, trashFolder } from '../db/trash'
import type { DocFolder, OrbitDocument, PageTemplate, PaperColor } from '../db/types'
import { Page, PageHeader } from '../components/Page'
import { EmptyState, Field, GlassButton, GlassDialog, GlassPanel, GlassPopover, GlassSegmentedControl, confirmDialog, toast } from '../components/glass'
import { ImportPdfDialog } from '../pdf/ImportDialog'
import { PageThumb } from '../pdf/PageThumb'
import { DocInfoDialog } from './DocumentPage'
import { NotesView } from '../features/notes/NotesView'
import { takeSharedFiles } from '../features/share/SharedPage'
import { PROJECT_COLORS, cx, formatBytes, newId, nowIso } from '../lib/util'
import { LinkToTaskDialog } from '../features/tasks/LinkToTask'
import { openWithZoom } from '../lib/motion'

const SIZES = {
  a4: { label: 'A4', w: 595.28, h: 841.89 },
  letter: { label: 'US Letter', w: 612, h: 792 },
  a5: { label: 'A5', w: 419.53, h: 595.28 },
  tablet: { label: 'Tablet (4:3)', w: 600, h: 800 },
}

export function DocumentsPage() {
  const [params, setParams] = useSearchParams()
  const tab = params.get('tab') === 'notes' ? 'notes' : 'docs'
  const [importOpen, setImportOpen] = useState(false)
  const [dropped, setDropped] = useState<File | null>(null)
  const [droppedMany, setDroppedMany] = useState<File[] | null>(null)
  const [newNb, setNewNb] = useState(false)
  // the iPad's native library: "Import" opens this dialog
  useEffect(() => {
    if (!params.get('import')) return
    setParams({}, { replace: true })
    setImportOpen(true)
  }, [params, setParams])
  // a PDF shared to Orbit from another app (Android): straight into the import dialog
  useEffect(() => {
    if (!params.get('shared')) return
    const fs = takeSharedFiles()
    setParams({}, { replace: true })
    if (fs.length === 1) setDropped(fs[0])
    else if (fs.length > 1) setDroppedMany(fs)
    if (fs.length) setImportOpen(true)
  }, [params, setParams])

  return (
    <Page wide>
      <div
        onDragOver={(e) => e.dataTransfer.types.includes('Files') && e.preventDefault()}
        onDrop={(e) => {
          const files = [...e.dataTransfer.files].filter((x) => /\.(pdf|note|goodnotes|png|jpe?g|heic|heif|gif|webp|docx?|pptx?|txt)$/i.test(x.name) || x.type === 'application/pdf' || x.type.startsWith('image/'))
          if (!files.length) return
          e.preventDefault()
          if (files.length === 1) setDropped(files[0])
          else setDroppedMany(files)
          setImportOpen(true)
        }}
      >
        <PageHeader
          title="Notebooks & Docs"
          subtitle="PDF planners, handwritten notebooks and typed notes."
          actions={
            tab === 'docs' ? (
              <>
                <GlassButton variant="glass" icon={<NotebookPen size={18} />} onClick={() => setNewNb(true)}>
                  New notebook
                </GlassButton>
                <GlassButton variant="primary" icon={<FileUp size={18} />} onClick={() => (setDropped(null), setDroppedMany(null), setImportOpen(true))} data-testid="import-pdf">
                  Import files
                </GlassButton>
              </>
            ) : undefined
          }
        />
        <GlassSegmentedControl
          className="mb-5"
          value={tab}
          onChange={(t) => setParams(t === 'notes' ? { tab: 'notes' } : {}, { replace: true })}
          options={[
            { value: 'docs', label: 'Notebooks & PDFs' },
            { value: 'notes', label: 'Notes' },
          ]}
        />
        {tab === 'docs' ? <DocLibrary onImport={() => setImportOpen(true)} /> : <NotesView />}
      </div>
      <ImportPdfDialog open={importOpen} onClose={() => (setImportOpen(false), setDropped(null), setDroppedMany(null))} initialFile={dropped} initialFiles={droppedMany} />
      <NewNotebookDialog open={newNb} onClose={() => setNewNb(false)} />
    </Page>
  )
}

function DocLibrary({ onImport }: { onImport: () => void }) {
  const docs = useLiveQuery(() => db.documents.toArray(), []) ?? []
  const folders = useLiveQuery(() => db.folders.toArray(), []) ?? []
  const [params, setParams] = useSearchParams()
  const current = params.get('folder') ?? undefined
  const [filter, setFilter] = useState<string>('all')
  const [q, setQ] = useState('')
  const [newFolder, setNewFolder] = useState(false)
  const [folderName, setFolderName] = useState('')
  // multi-select
  const [selecting, setSelecting] = useState(false)
  const [picked, setPicked] = useState<string[]>([])
  const [moveMany, setMoveMany] = useState(false)
  const [linkMany, setLinkMany] = useState(false)
  const togglePick = (id: string) => setPicked((p) => (p.includes(id) ? p.filter((x) => x !== id) : [...p, id]))
  const endSelect = () => {
    setSelecting(false)
    setPicked([])
  }
  const moveDocs = async (ids: string[], target: string) => {
    const moving = docs.filter((d) => ids.includes(d.id) && (d.folderId ?? '') !== target)
    if (!moving.length) return
    await db.documents.where('id').anyOf(moving.map((d) => d.id)).modify({ folderId: target || undefined, updatedAt: nowIso() })
    const name = target ? folderPath(folders, target).map((f) => f.name).join(' / ') : 'All documents'
    toast(`${moving.length === 1 ? `“${moving[0].title}”` : `${moving.length} documents`} moved to ${name}`, 'success')
    if (selecting) endSelect()
  }
  // iPad: the iPad's own drag and drop for one notebook (either side of the screen → a new window there)
  const dropOne = useCallback((id: string, folder: string) => void moveDocs([id], folder), [])
  useNativeDocDrag(!selecting, dropOne)
  const openFolder = (id?: string) => {
    const p = new URLSearchParams(params)
    if (id) p.set('folder', id)
    else p.delete('folder')
    setParams(p, { replace: false })
    setFilter('all')
  }
  // Browsing a folder = "All" with no search; filters and search look everywhere.
  const browsing = filter === 'all' && !q.trim()
  const shownFolders = browsing ? folders.filter((f) => f.parentId === current).sort((a, b) => a.name.localeCompare(b.name)) : []
  const shown = useMemo(() => {
    const s = q.trim().toLowerCase()
    return docs
      .filter((d) => (browsing ? (d.folderId ?? undefined) === current : true))
      .filter((d) => (filter === 'all' ? true : filter === 'fav' ? d.favorite : filter === 'planners' ? d.isPlanner : filter === 'pdf' ? d.kind === 'pdf' : d.kind === 'notebook'))
      .filter((d) => !s || d.title.toLowerCase().includes(s))
      .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt))
  }, [docs, filter, q, browsing, current])
  // a big library is drawn a screenful first and the rest a moment later (600 cards at once held up the first paint)
  const [drawn, setDrawn] = useState(48)
  useEffect(() => {
    if (drawn >= shown.length) return
    const t = setTimeout(() => setDrawn((n) => n + 120), 30)
    return () => clearTimeout(t)
  }, [drawn, shown.length])

  const chip = (v: string, label: string) => (
    <button
      key={v}
      onClick={() => setFilter(v)}
      aria-pressed={filter === v}
      className={cx('glass-control flex h-9 shrink-0 items-center rounded-full border px-3.5 text-[13px] font-medium', filter === v ? 'border-transparent bg-[var(--accent)] text-[var(--on-accent)] hover:bg-[var(--accent)]' : 'hairline bg-[var(--glass-fill)]')}
    >
      {label}
    </button>
  )

  return (
    <>
      <div className="no-scrollbar mb-3 flex items-center gap-2 overflow-x-auto pb-1">
        {chip('all', 'All')}
        {chip('fav', 'Favourites')}
        {chip('planners', 'Planners')}
        {chip('pdf', 'PDFs')}
        {chip('notebooks', 'Notebooks')}
        {chip('flagged', '⚑ Flagged pages')}
        <input className="field ml-auto h-9 min-h-9 w-44 shrink-0 py-1 text-[14px]" placeholder="Search all" value={q} onChange={(e) => setQ(e.target.value)} />
      </div>
      {browsing && (
        <div className="mb-4 flex flex-wrap items-center justify-between gap-2">
          <Breadcrumb folders={folders} current={current} onOpen={openFolder} />
          <div className="flex gap-2">
            <GlassButton size="sm" variant="glass" icon={<FolderPlus size={16} />} onClick={() => setNewFolder(true)} data-testid="new-folder">
              New folder
            </GlassButton>
            <GlassButton size="sm" variant={selecting ? 'primary' : 'glass'} icon={<CheckSquare size={16} />} onClick={() => (selecting ? endSelect() : setSelecting(true))} data-testid="select-docs">
              {selecting ? 'Done' : 'Select'}
            </GlassButton>
          </div>
        </div>
      )}
      {filter === 'flagged' ? (
        <FlaggedPages docs={docs} q={q} />
      ) : !shown.length && !shownFolders.length ? (
        <GlassPanel>
          <EmptyState
            icon={<FileUp size={26} />}
            title={current && browsing ? 'This folder is empty' : docs.length ? 'Nothing matches' : 'Import your first planner'}
            body={current && browsing ? 'Move documents here from their ••• menu, or import a PDF.' : 'Bring in any PDF planner from the Files app and write on it with Apple Pencil. Your original file is kept unchanged.'}
            action={
              <GlassButton variant="primary" icon={<FileUp size={18} />} onClick={onImport}>
                Import files
              </GlassButton>
            }
          />
        </GlassPanel>
      ) : (
        <div className="grid grid-cols-2 gap-x-3 gap-y-5 sm:grid-cols-[repeat(auto-fill,minmax(170px,1fr))] sm:gap-5" data-testid="doc-grid">
          {shownFolders.map((f) => (
            <FolderCard
              key={f.id}
              folder={f}
              folders={folders}
              count={docs.filter((d) => d.folderId === f.id).length + folders.filter((x) => x.parentId === f.id).length}
              previews={docs.filter((d) => d.folderId === f.id).sort((a, b) => b.updatedAt.localeCompare(a.updatedAt)).slice(0, 3)}
              onOpen={() => openFolder(f.id)}
            />
          ))}
          {shown.slice(0, drawn).map((d) => (
            <DocCard
              key={d.id}
              doc={d}
              selecting={selecting}
              picked={picked.includes(d.id)}
              onToggle={() => togglePick(d.id)}
              onHold={(e) => {
                // in Select mode, dragging a picked card moves every picked document
                const ids = selecting && picked.includes(d.id) ? picked : [d.id]
                const label = ids.length > 1 ? `${ids.length} documents` : d.title
                // (iPad app: one notebook is dragged with the iPad's own drag and drop instead — see useNativeDocDrag —
                // which also opens it in a new window on whichever side of the screen it's dropped)
                startDocDrag(e, label, (target) => void moveDocs(ids, target))
              }}
            />
          ))}
        </div>
      )}
      <DocDragGhost />
      {selecting && (
        <div className="fixed inset-x-0 bottom-4 z-40 flex justify-center px-3">
          <div className="glass glass-strong glass-lg anim-pop flex max-w-full flex-wrap items-center justify-center gap-1 rounded-[20px] p-1.5" data-testid="doc-select-bar">
            <span className="px-2 text-[13px] font-semibold tabular-nums">{picked.length} selected</span>
            <GlassButton size="sm" variant="glass" onClick={() => setPicked(picked.length === shown.length ? [] : shown.map((d) => d.id))}>
              {picked.length === shown.length && shown.length ? 'Select none' : 'Select all'}
            </GlassButton>
            <GlassButton size="sm" variant="glass" icon={<FolderInput size={16} />} disabled={!picked.length} onClick={() => setMoveMany(true)}>
              Move
            </GlassButton>
            <GlassButton
              size="sm"
              variant="glass"
              icon={<Star size={16} />}
              disabled={!picked.length}
              onClick={async () => {
                const allFav = picked.every((id) => docs.find((d) => d.id === id)?.favorite)
                await db.documents.where('id').anyOf(picked).modify({ favorite: !allFav })
                toast(allFav ? 'Removed from favourites' : 'Added to favourites', 'success')
              }}
            >
              Favourite
            </GlassButton>
            <GlassButton size="sm" variant="glass" icon={<ListTodo size={16} />} disabled={!picked.length} onClick={() => setLinkMany(true)}>
              Link to task
            </GlassButton>
            <GlassButton
              size="sm"
              variant="glass"
              className="text-[var(--danger)]"
              icon={<Trash2 size={16} />}
              disabled={!picked.length}
              onClick={async () => {
                const list = docs.filter((d) => picked.includes(d.id))
                if (!(await confirmDialog({ title: `Delete ${list.length} document${list.length === 1 ? '' : 's'}?`, body: 'They move to the Recycle Bin, where you can restore them for 30 days.', confirmLabel: 'Delete', danger: true }))) return
                for (const d of list) await trashDocument(d)
                toast(`${list.length} moved to the Recycle Bin`)
                endSelect()
              }}
            >
              Delete
            </GlassButton>
          </div>
        </div>
      )}
      <FolderPickerDialog
        open={moveMany}
        title={`Move ${picked.length} document${picked.length === 1 ? '' : 's'} to…`}
        current={undefined}
        onClose={() => setMoveMany(false)}
        onPick={async (id) => {
          setMoveMany(false)
          await db.documents.where('id').anyOf(picked).modify({ folderId: id, updatedAt: nowIso() })
          toast(id ? 'Moved to folder' : 'Moved to top level', 'success')
          endSelect()
        }}
      />
      <LinkToTaskDialog open={linkMany} links={picked.map((documentId) => ({ documentId }))} onClose={() => setLinkMany(false)} onDone={endSelect} />
      <GlassDialog
        open={newFolder}
        onClose={() => setNewFolder(false)}
        title="New folder"
        width={400}
        footer={
          <>
            <GlassButton onClick={() => setNewFolder(false)}>Cancel</GlassButton>
            <GlassButton
              variant="primary"
              data-testid="create-folder"
              onClick={async () => {
                const n = folderName.trim()
                if (!n) return
                setFolderName('')
                setNewFolder(false)
                await createFolder(n, current, PROJECT_COLORS[folders.length % PROJECT_COLORS.length])
              }}
            >
              Create
            </GlassButton>
          </>
        }
      >
        <Field label="Name">
          <input className="field" value={folderName} onChange={(e) => setFolderName(e.target.value)} placeholder="e.g. Semester 1" data-autofocus aria-label="Folder name" />
        </Field>
      </GlassDialog>
    </>
  )
}

function mixHex(a: string, b: string, t: number): string {
  const p = (h: string) => {
    const x = h.replace('#', '')
    const f = x.length === 3 ? x.split('').map((ch) => ch + ch).join('') : x.slice(0, 6)
    return [0, 2, 4].map((i) => parseInt(f.slice(i, i + 2), 16) || 0)
  }
  const A = p(a)
  const B = p(b)
  return '#' + A.map((v, i) => Math.round(v + (B[i] - v) * t).toString(16).padStart(2, '0')).join('')
}

/** a pocket folder: the back with its tab, the newest files peeking out, the front pocket over them */
function FolderPocket({ folder, count, previews }: { folder: DocFolder; count: number; previews: OrbitDocument[] }) {
  // softened: the stored colour mixed with white, so folders read calm instead of vibrant
  const c = mixHex(folder.color, '#ffffff', 0.42)
  const ink = mixHex(folder.color, '#000000', 0.35)
  const tilt = previews.length === 1 ? [0] : previews.length === 2 ? [-5, 5] : [-7, 0, 7]
  const left = previews.length === 1 ? [33] : previews.length === 2 ? [20, 46] : [12, 33, 54]
  return (
    <div className="relative aspect-[4/3] w-full" data-testid="folder-pocket">
      {/* back panel with the tab */}
      <svg viewBox="0 0 160 120" preserveAspectRatio="none" className="absolute inset-0 h-full w-full" aria-hidden>
        <path d="M4 14 Q4 6 12 6 L54 6 Q60 6 64 12 L68 18 L148 18 Q156 18 156 26 L156 110 Q156 118 148 118 L12 118 Q4 118 4 110 Z" fill={c} />
        <path d="M4 14 Q4 6 12 6 L54 6 Q60 6 64 12 L68 18 L148 18 Q156 18 156 26 L156 110 Q156 118 148 118 L12 118 Q4 118 4 110 Z" fill="black" opacity="0.1" />
      </svg>
      {/* the newest files inside, peeking out of the pocket */}
      {previews.map((d, i) => {
        const page = d.pages[0]
        return (
          <div key={d.id} className="absolute top-[14%] w-[34%] overflow-hidden rounded-[4px] bg-white shadow-[0_2px_6px_rgba(0,0,0,0.18)]" style={{ left: `${left[i]}%`, transform: `rotate(${tilt[i]}deg)`, height: '58%' }}>
            {page ? <PageThumb doc={d} page={page} className="w-full" /> : null}
          </div>
        )
      })}
      {/* front pocket */}
      <div className="absolute inset-x-[2.5%] top-[36%] bottom-[1.5%] rounded-[12px] shadow-[0_-2px_8px_rgba(0,0,0,0.12)]" style={{ background: c }}>
        <div className="absolute inset-x-0 top-0 h-px rounded-t-[12px] bg-white/35" />
        {folder.icon && (
          <div className="absolute inset-0 flex items-center justify-center" data-testid="folder-icon">
            <IconView choice={folder.icon} size="46%" fit="cover" className="drop-shadow-[0_3px_6px_rgba(0,0,0,0.18)]" />
          </div>
        )}
        <span className="absolute right-2.5 bottom-1.5 text-[12px] font-semibold" style={{ color: ink }}>{count}</span>
      </div>
    </div>
  )
}

function FolderCard({ folder, folders, count, previews, onOpen }: { folder: DocFolder; folders: DocFolder[]; count: number; previews: OrbitDocument[]; onOpen: () => void }) {
  const ref = useRef<HTMLButtonElement>(null)
  const [menu, setMenu] = useState(false)
  const [renaming, setRenaming] = useState(false)
  const [moving, setMoving] = useState(false)
  const [iconPick, setIconPick] = useState(false)
  const over = useDocDrag((x) => x.active && x.over === folder.id)
  return (
    <div className={cx('relative rounded-[16px] transition-transform', over && 'scale-[1.04] ring-2 ring-[var(--accent)] ring-offset-4 ring-offset-transparent')} data-testid="folder-card" data-drop-folder={folder.id}>
      <button onClick={onOpen} className="group block w-full text-left" aria-label={`Open folder ${folder.name}`}>
        <div className="flex aspect-[4/3] items-center justify-center rounded-[14px] p-1.5 transition-transform group-hover:-translate-y-1">
          <FolderPocket folder={folder} count={count} previews={previews} />
        </div>
      </button>
      <div className="mt-1.5 flex items-start gap-1 px-1">
        <div className="min-w-0 flex-1">
          {renaming ? (
            <input
              autoFocus
              className="field h-8 min-h-8 w-full py-0 text-[14px]"
              defaultValue={folder.name}
              onBlur={(e) => {
                setRenaming(false)
                void db.folders.update(folder.id, { name: e.target.value.trim() || folder.name, updatedAt: nowIso() })
              }}
              onKeyDown={(e) => e.key === 'Enter' && (e.target as HTMLInputElement).blur()}
            />
          ) : (
            <div className="truncate text-[14px] font-semibold">{folder.name}</div>
          )}
          <div className="text-[12px] text-[var(--text-2)]">
            {count} item{count === 1 ? '' : 's'}
          </div>
        </div>
        <GlassButton ref={ref} iconOnly size="sm" aria-label="Folder options" icon={<Ellipsis size={18} />} onClick={() => setMenu((m) => !m)} />
      </div>
      <GlassPopover anchor={ref.current} open={menu} onClose={() => setMenu(false)} className="w-56">
        <button className="glass-control flex h-10 w-full items-center rounded-[10px] px-3 text-[14px]" onClick={() => (setMenu(false), setRenaming(true))}>
          Rename
        </button>
        <button className="glass-control flex h-10 w-full items-center rounded-[10px] px-3 text-[14px]" onClick={() => (setMenu(false), setMoving(true))}>
          Move to…
        </button>
        <button className="glass-control flex h-10 w-full items-center rounded-[10px] px-3 text-[14px]" onClick={() => (setMenu(false), setIconPick(true))}>
          Change icon…
        </button>
        <div className="flex gap-1.5 px-3 py-2">
          {PROJECT_COLORS.map((c) => (
            <button key={c} aria-label={`Folder colour ${c}`} onClick={() => void db.folders.update(folder.id, { color: c })} className={cx('h-6 w-6 rounded-full', folder.color === c && 'ring-2 ring-[var(--accent)] ring-offset-2')} style={{ background: mixHex(c, '#ffffff', 0.42) }} />
          ))}
        </div>
        <div className="my-1 h-px bg-[var(--separator)]" />
        <button
          className="glass-control flex h-10 w-full items-center rounded-[10px] px-3 text-[14px] text-[var(--danger)]"
          onClick={async () => {
            setMenu(false)
            if (await confirmDialog({ title: `Delete folder “${folder.name}”?`, body: 'The folder and everything in it move to the Recycle Bin, where you can restore them for 30 days.', confirmLabel: 'Delete folder', danger: true })) {
              await trashFolder(folder)
              toast('Folder moved to the Recycle Bin')
            }
          }}
        >
          Delete folder
        </button>
      </GlassPopover>
      <IconPickerDialog
        open={iconPick}
        title={`Icon for “${folder.name}”`}
        current={folder.icon}
        resetLabel="No icon"
        onPick={(icon) => void db.folders.update(folder.id, { icon, updatedAt: nowIso() })}
        onClose={() => setIconPick(false)}
      />
      <FolderPickerDialog
        open={moving}
        title={`Move “${folder.name}” to…`}
        current={folder.parentId}
        exclude={descendants(folders, folder.id)}
        onClose={() => setMoving(false)}
        onPick={async (id) => {
          setMoving(false)
          await db.folders.update(folder.id, { parentId: id, updatedAt: nowIso() })
        }}
      />
    </div>
  )
}

/** Custom cover: a picture fills the cover; a built-in icon sits on a soft card. */
function DocCover({ doc }: { doc: OrbitDocument }) {
  const c = doc.cover!
  if (c.kind === 'image')
    return (
      <div className="h-full w-full overflow-hidden rounded-[10px] border border-black/10 shadow-[0_8px_24px_rgba(0,0,0,0.14)]" data-testid="doc-cover">
        <IconView choice={c} size="100%" fit="cover" className="!rounded-none" />
      </div>
    )
  return (
    <div className="flex h-full w-full items-center justify-center rounded-[10px] border border-black/10 bg-[var(--glass-solid)] shadow-[0_8px_24px_rgba(0,0,0,0.14)]" style={{ background: 'linear-gradient(160deg, var(--glass-solid), var(--accent-soft))' }} data-testid="doc-cover">
      <IconView choice={c} size="48%" />
    </div>
  )
}

function DocCard({ doc, selecting, picked, onToggle, onHold }: { doc: OrbitDocument; selecting?: boolean; picked?: boolean; onToggle?: () => void; onHold?: (e: React.PointerEvent) => void }) {
  const nav = useNavigate()
  const ref = useRef<HTMLButtonElement>(null)
  const coverRef = useRef<HTMLDivElement>(null)
  const [menu, setMenu] = useState(false)
  const [info, setInfo] = useState(false)
  const [renaming, setRenaming] = useState(false)
  const [moving, setMoving] = useState(false)
  const [coverPick, setCoverPick] = useState(false)
  const first = doc.pages[0]
  // Android: locking and unlocking both ask for the phone's own lock first (the iPad's Lock… / Remove lock…)
  const toggleLock = async () => {
    const r: { ok: boolean; reason?: string } = await OrbitNative.notebookUnlock({ id: doc.id, title: doc.title }).catch(() => ({ ok: false }))
    if (!r.ok) {
      if (r.reason) toast(r.reason, 'error')
      return
    }
    await db.documents.update(doc.id, { locked: !doc.locked })
    if (!doc.locked) toast(`“${doc.title}” locked`, 'success')
  }
  const hidden = isAndroidApp && !!doc.locked
  return (
    <div className="relative" data-doc-card data-doc-title={doc.title}>
      <button
        onPointerDown={onHold}
        onContextMenu={(e) => e.preventDefault()}
        onClick={() => {
          if (consumeDragClick()) return
          if (selecting) onToggle?.()
          else openWithZoom((coverRef.current?.firstElementChild as HTMLElement | null) ?? coverRef.current, () => nav(`/doc/${doc.id}`))
        }}
        title="Hold and drag onto a folder to move it"
        className={cx('group relative block w-full rounded-[16px] text-left select-none [-webkit-touch-callout:none]', selecting && picked && 'ring-2 ring-[var(--accent)]')}
        data-testid="doc-card"
        aria-label={selecting ? `Select ${doc.title}` : `Open ${doc.title}`}
        aria-pressed={selecting ? !!picked : undefined}
      >
        {selecting && (
          <span className={cx('absolute top-3 right-3 z-10 flex h-7 w-7 items-center justify-center rounded-full border-2 text-[14px] font-bold shadow', picked ? 'border-[var(--accent)] bg-[var(--accent)] text-[var(--on-accent)]' : 'border-white bg-black/20')} aria-hidden>
            {picked ? '✓' : ''}
          </span>
        )}
        <div ref={coverRef} data-doc-cover-of={doc.id} className="flex aspect-[4/3] items-center justify-center rounded-[14px] p-1.5 transition-transform group-hover:-translate-y-1">
          {hidden ? (
            <div className="flex h-full w-full items-center justify-center rounded-[6px] bg-[var(--text-2)]/15" data-testid="locked-cover">
              <Lock size={40} aria-label="Locked" />
            </div>
          ) : doc.cover ? (
            <DocCover doc={doc} />
          ) : first ? (
            <PageThumb
              doc={doc}
              page={first}
              className={cx('max-h-full max-w-full overflow-hidden rounded-[6px] border border-black/10 shadow-[0_6px_18px_rgba(0,0,0,0.14)]', first.width / Math.max(1, first.height) >= 4 / 3 ? 'w-full' : 'h-full')}
            />
          ) : (
            <div className="h-full w-full rounded-md bg-white" />
          )}
        </div>
      </button>
      <div className="mt-1.5 flex items-start gap-1 px-1">
        <div className="min-w-0 flex-1">
          {renaming ? (
            <input
              autoFocus
              className="field h-8 min-h-8 w-full py-0 text-[14px]"
              defaultValue={doc.title}
              onBlur={(e) => {
                setRenaming(false)
                void db.documents.update(doc.id, { title: e.target.value.trim() || doc.title, updatedAt: nowIso() })
              }}
              onKeyDown={(e) => e.key === 'Enter' && (e.target as HTMLInputElement).blur()}
            />
          ) : (
            <div className="flex items-center gap-1 truncate text-[14px] font-semibold">
              {doc.favorite && <Star size={12} fill="#ffcc00" color="#ffb800" className="shrink-0" />}
              <span className="truncate">{doc.title}</span>
            </div>
          )}
          <div className="truncate text-[12px] text-[var(--text-2)]">
            {doc.kind === 'pdf' ? 'PDF' : 'Notebook'} · {doc.pages.length}p{doc.fileSize ? ` · ${formatBytes(doc.fileSize)}` : ''} · {formatDistanceToNow(new Date(doc.updatedAt))}
          </div>
        </div>
        <GlassButton ref={ref} iconOnly size="sm" aria-label="Document options" icon={<Ellipsis size={18} />} onClick={() => setMenu((m) => !m)} />
      </div>
      <GlassPopover anchor={ref.current} open={menu} onClose={() => setMenu(false)} className="w-56">
        {[
          ['Open', () => nav(`/doc/${doc.id}`)],
          ...(isIosApp ? [['Open in New Window', () => void import('../native').then((m) => m.openInNewWindow(doc.id)).catch((e) => toast(e instanceof Error ? e.message : String(e), 'error'))]] : []),
          ['Rename', () => setRenaming(true)],
          [doc.favorite ? 'Remove from favourites' : 'Add to favourites', () => void db.documents.update(doc.id, { favorite: !doc.favorite })],
          ['Move to folder…', () => setMoving(true)],
          [doc.cover ? 'Change cover…' : 'Set cover…', () => setCoverPick(true)],
          ['Details & links…', () => setInfo(true)],
          ...(isAndroidApp ? [[doc.locked ? 'Remove lock…' : 'Lock…', () => void toggleLock()]] : []),
          [
            'Duplicate',
            async () => {
              await duplicateDocument(doc)
              toast('Duplicated', 'success')
            },
          ],
        ].map(([label, fn]) => (
          <button key={label as string} className="glass-control flex h-10 w-full items-center rounded-[10px] px-3 text-[14px]" onClick={() => (setMenu(false), (fn as () => void)())}>
            {label as string}
          </button>
        ))}
        <div className="my-1 h-px bg-[var(--separator)]" />
        <button
          className="glass-control flex h-10 w-full items-center rounded-[10px] px-3 text-[14px] text-[var(--danger)]"
          onClick={async () => {
            setMenu(false)
            if (await confirmDialog({ title: `Delete “${doc.title}”?`, body: 'You can restore it from the Recycle Bin for 30 days.', confirmLabel: 'Delete', danger: true })) {
              await trashDocument(doc)
              toast('Moved to the Recycle Bin')
            }
          }}
        >
          Delete
        </button>
      </GlassPopover>
      <DocInfoDialog open={info} onClose={() => setInfo(false)} doc={doc} />
      <IconPickerDialog
        open={coverPick}
        title={`Cover for “${doc.title}”`}
        shapes={false}
        current={doc.cover}
        resetLabel="Show first page"
        onPick={(cover) => void db.documents.update(doc.id, { cover, updatedAt: nowIso() })}
        onClose={() => setCoverPick(false)}
      />
      <FolderPickerDialog
        open={moving}
        title={`Move “${doc.title}” to…`}
        current={doc.folderId}
        onClose={() => setMoving(false)}
        onPick={async (id) => {
          setMoving(false)
          await db.documents.update(doc.id, { folderId: id, updatedAt: nowIso() })
          toast(id ? 'Moved to folder' : 'Moved to top level', 'success')
        }}
      />
    </div>
  )
}

function NewNotebookDialog({ open, onClose }: { open: boolean; onClose: () => void }) {
  const nav = useNavigate()
  const [title, setTitle] = useState('')
  const [template, setTemplate] = useState<PageTemplate>('lined')
  const [size, setSize] = useState<keyof typeof SIZES>('a4')
  const [paper, setPaper] = useState<PaperColor>('white')
  const [count, setCount] = useState(10)
  // starts in the folder you're browsing; can be changed before creating
  const [folderId, setFolderId] = useState(currentLibraryFolder)
  useEffect(() => {
    if (!open) return
    setFolderId(currentLibraryFolder())
    setTitle('')
  }, [open])
  const create = async () => {
    const s = SIZES[size]
    const now = nowIso()
    const doc: OrbitDocument = {
      id: newId(),
      title: title.trim() || 'Untitled notebook',
      kind: 'notebook',
      pages: Array.from({ length: Math.max(1, Math.min(200, count)) }, () => ({ id: newId(), source: { kind: 'template', template }, width: s.w, height: s.h, rotation: 0 })),
      favorite: false,
      paper,
      isPlanner: false,
      folderId: folderId || undefined,
      createdAt: now,
      updatedAt: now,
    }
    await db.documents.add(doc)
    onClose()
    nav(`/doc/${doc.id}`)
  }
  return (
    <GlassDialog
      open={open}
      onClose={onClose}
      title="New notebook"
      width={480}
      footer={
        <>
          <GlassButton onClick={onClose}>Cancel</GlassButton>
          <GlassButton variant="primary" icon={<Plus size={17} />} onClick={create}>
            Create
          </GlassButton>
        </>
      }
    >
      <div className="flex flex-col gap-4">
        <Field label="Title">
          <input className="field" value={title} onChange={(e) => setTitle(e.target.value)} placeholder="e.g. Physics notes" data-autofocus />
        </Field>
        <Field label="Page style">
          <GlassSegmentedControl value={template} onChange={setTemplate} options={(['blank', 'lined', 'dotted', 'grid', 'cornell'] as const).map((t) => ({ value: t, label: t[0].toUpperCase() + t.slice(1) }))} />
        </Field>
        <Field label="Paper">
          <GlassSegmentedControl value={paper} onChange={setPaper} options={[{ value: 'white', label: 'White' }, { value: 'cream', label: 'Cream' }, { value: 'dark', label: 'Dark' }]} />
        </Field>
        <div className="grid grid-cols-2 gap-3">
          <Field label="Page size">
            <select className="field" value={size} onChange={(e) => setSize(e.target.value as keyof typeof SIZES)}>
              {Object.entries(SIZES).map(([k, v]) => (
                <option key={k} value={k}>
                  {v.label}
                </option>
              ))}
            </select>
          </Field>
          <Field label="Pages">
            <input type="number" min={1} max={200} className="field" value={count} onChange={(e) => setCount(Number(e.target.value) || 1)} />
          </Field>
        </div>
        <div className="flex flex-col gap-1.5">
          <span className="text-[13px] font-medium text-[var(--text-2)]">Location</span>
          <LocationPicker value={folderId} onChange={setFolderId} />
        </div>
      </div>
    </GlassDialog>
  )
}

/** Every flagged page across documents (newest documents first). */
function FlaggedPages({ docs, q }: { docs: OrbitDocument[]; q: string }) {
  const nav = useNavigate()
  const s = q.trim().toLowerCase()
  const items = docs
    .filter((d) => !s || d.title.toLowerCase().includes(s))
    .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt))
    .flatMap((d) => d.pages.map((p, i) => ({ d, p, i })).filter((x) => x.p.flagged))
  if (!items.length)
    return (
      <GlassPanel>
        <EmptyState icon={<Flag size={26} />} title="No flagged pages" body="Flag a page from its ••• menu in the page sidebar (or select several pages and tap the flag)." />
      </GlassPanel>
    )
  return (
    <div className="grid grid-cols-[repeat(auto-fill,minmax(150px,1fr))] gap-5" data-testid="flagged-pages">
      {items.map(({ d, p, i }) => (
        <div key={d.id + p.id} className="relative">
          <button onClick={() => nav(`/doc/${d.id}?page=${p.id}`)} className="group block w-full text-left" aria-label={`Open ${d.title} page ${i + 1}`} data-testid="flagged-page">
            <div className="relative flex aspect-[3/4] items-end justify-center rounded-[14px] p-2 transition-transform group-hover:-translate-y-1">
              <PageThumb doc={d} page={p} className="max-h-full w-full overflow-hidden rounded-[6px] border border-black/10 shadow-[0_8px_24px_rgba(0,0,0,0.14)]" />
              <span className="absolute top-3 left-3 flex h-6 w-6 items-center justify-center rounded-full bg-[#ff9500] text-white shadow">
                <Flag size={13} fill="currentColor" />
              </span>
            </div>
          </button>
          <div className="mt-1.5 flex items-start gap-1 px-1">
            <div className="min-w-0 flex-1">
              <div className="truncate text-[14px] font-semibold">{d.title}</div>
              <div className="text-[12px] text-[var(--text-2)]">Page {i + 1}</div>
            </div>
            <GlassButton
              iconOnly
              size="sm"
              aria-label="Unflag page"
              icon={<Flag size={16} />}
              onClick={() => void db.documents.update(d.id, { pages: d.pages.map((x) => (x.id === p.id ? { ...x, flagged: undefined } : x)), updatedAt: nowIso() })}
            />
          </div>
        </div>
      ))}
    </div>
  )
}
