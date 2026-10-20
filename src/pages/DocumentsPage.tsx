import { useMemo, useRef, useState } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { Breadcrumb, FolderPickerDialog, createFolder, deleteFolder, descendants } from '../features/folders/folders'
import { useLiveQuery } from 'dexie-react-hooks'
import { formatDistanceToNow } from 'date-fns'
import { Ellipsis, FileUp, FolderPlus, NotebookPen, Plus, Star } from 'lucide-react'
import { db } from '../db/db'
import { deleteDocument, duplicateDocument } from '../db/repo'
import type { DocFolder, OrbitDocument, PageTemplate, PaperColor } from '../db/types'
import { Page, PageHeader } from '../components/Page'
import { EmptyState, Field, GlassButton, GlassDialog, GlassPanel, GlassPopover, GlassSegmentedControl, confirmDialog, toast } from '../components/glass'
import { ImportPdfDialog } from '../pdf/ImportDialog'
import { PageThumb } from '../pdf/PageThumb'
import { DocInfoDialog } from './DocumentPage'
import { NotesView } from '../features/notes/NotesView'
import { PROJECT_COLORS, cx, formatBytes, newId, nowIso } from '../lib/util'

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
  const [newNb, setNewNb] = useState(false)

  return (
    <Page wide>
      <div
        onDragOver={(e) => e.dataTransfer.types.includes('Files') && e.preventDefault()}
        onDrop={(e) => {
          const f = [...e.dataTransfer.files].find((x) => /\.pdf$/i.test(x.name) || x.type === 'application/pdf')
          if (!f) return
          e.preventDefault()
          setDropped(f)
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
                <GlassButton variant="primary" icon={<FileUp size={18} />} onClick={() => (setDropped(null), setImportOpen(true))} data-testid="import-pdf">
                  Import PDF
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
      <ImportPdfDialog open={importOpen} onClose={() => (setImportOpen(false), setDropped(null))} initialFile={dropped} />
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
        <input className="field ml-auto h-9 min-h-9 w-44 shrink-0 py-1 text-[14px]" placeholder="Search all" value={q} onChange={(e) => setQ(e.target.value)} />
      </div>
      {browsing && (
        <div className="mb-4 flex flex-wrap items-center justify-between gap-2">
          <Breadcrumb folders={folders} current={current} onOpen={openFolder} />
          <GlassButton size="sm" variant="glass" icon={<FolderPlus size={16} />} onClick={() => setNewFolder(true)} data-testid="new-folder">
            New folder
          </GlassButton>
        </div>
      )}
      {!shown.length && !shownFolders.length ? (
        <GlassPanel>
          <EmptyState
            icon={<FileUp size={26} />}
            title={current && browsing ? 'This folder is empty' : docs.length ? 'Nothing matches' : 'Import your first planner'}
            body={current && browsing ? 'Move documents here from their ••• menu, or import a PDF.' : 'Bring in any PDF planner from the Files app and write on it with Apple Pencil. Your original file is kept unchanged.'}
            action={
              <GlassButton variant="primary" icon={<FileUp size={18} />} onClick={onImport}>
                Import PDF
              </GlassButton>
            }
          />
        </GlassPanel>
      ) : (
        <div className="grid grid-cols-[repeat(auto-fill,minmax(170px,1fr))] gap-5">
          {shownFolders.map((f) => (
            <FolderCard key={f.id} folder={f} folders={folders} count={docs.filter((d) => d.folderId === f.id).length + folders.filter((x) => x.parentId === f.id).length} onOpen={() => openFolder(f.id)} />
          ))}
          {shown.map((d) => (
            <DocCard key={d.id} doc={d} />
          ))}
        </div>
      )}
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

function FolderCard({ folder, folders, count, onOpen }: { folder: DocFolder; folders: DocFolder[]; count: number; onOpen: () => void }) {
  const ref = useRef<HTMLButtonElement>(null)
  const [menu, setMenu] = useState(false)
  const [renaming, setRenaming] = useState(false)
  const [moving, setMoving] = useState(false)
  return (
    <div className="relative" data-testid="folder-card">
      <button onClick={onOpen} className="group block w-full text-left" aria-label={`Open folder ${folder.name}`}>
        <div className="flex aspect-[3/4] items-center justify-center rounded-[18px] p-3 transition-transform group-hover:-translate-y-1">
          <div className="relative h-[70%] w-full">
            <div className="absolute top-0 left-0 h-[18%] w-[45%] rounded-t-[12px]" style={{ background: folder.color, opacity: 0.85 }} />
            <div className="absolute inset-x-0 top-[12%] bottom-0 rounded-[14px] shadow-[0_10px_24px_rgba(0,0,0,0.16)]" style={{ background: `linear-gradient(160deg, ${folder.color}, ${folder.color}cc)` }} />
            <div className="absolute inset-x-[10%] bottom-[12%] text-center text-[12px] font-semibold text-white/90">{count} item{count === 1 ? '' : 's'}</div>
          </div>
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
          <div className="text-[12px] text-[var(--text-2)]">Folder</div>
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
        <div className="flex gap-1.5 px-3 py-2">
          {PROJECT_COLORS.map((c) => (
            <button key={c} aria-label={`Folder colour ${c}`} onClick={() => void db.folders.update(folder.id, { color: c })} className={cx('h-6 w-6 rounded-full', folder.color === c && 'ring-2 ring-[var(--accent)] ring-offset-2')} style={{ background: c }} />
          ))}
        </div>
        <div className="my-1 h-px bg-[var(--separator)]" />
        <button
          className="glass-control flex h-10 w-full items-center rounded-[10px] px-3 text-[14px] text-[var(--danger)]"
          onClick={async () => {
            setMenu(false)
            if (await confirmDialog({ title: `Delete folder “${folder.name}”?`, body: 'Documents and folders inside it are kept and moved up one level.', confirmLabel: 'Delete folder', danger: true })) await deleteFolder(folder)
          }}
        >
          Delete folder
        </button>
      </GlassPopover>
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

function DocCard({ doc }: { doc: OrbitDocument }) {
  const nav = useNavigate()
  const ref = useRef<HTMLButtonElement>(null)
  const [menu, setMenu] = useState(false)
  const [info, setInfo] = useState(false)
  const [renaming, setRenaming] = useState(false)
  const [moving, setMoving] = useState(false)
  const first = doc.pages[0]
  return (
    <div className="relative">
      <button onClick={() => nav(`/doc/${doc.id}`)} className="group block w-full text-left" data-testid="doc-card">
        <div className="flex aspect-[3/4] items-end justify-center rounded-[14px] p-2 transition-transform group-hover:-translate-y-1">
          {first ? (
            <PageThumb doc={doc} page={first} className="max-h-full w-full overflow-hidden rounded-[6px] border border-black/10 shadow-[0_8px_24px_rgba(0,0,0,0.14)]" />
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
          ['Rename', () => setRenaming(true)],
          [doc.favorite ? 'Remove from favourites' : 'Add to favourites', () => void db.documents.update(doc.id, { favorite: !doc.favorite })],
          ['Move to folder…', () => setMoving(true)],
          ['Details & links…', () => setInfo(true)],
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
            if (await confirmDialog({ title: `Delete “${doc.title}”?`, body: 'The original file and all annotations will be removed from this device.', confirmLabel: 'Delete', danger: true })) {
              await deleteDocument(doc)
              toast('Document deleted')
            }
          }}
        >
          Delete
        </button>
      </GlassPopover>
      <DocInfoDialog open={info} onClose={() => setInfo(false)} doc={doc} />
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
      folderId: new URLSearchParams(location.hash.split('?')[1] ?? '').get('folder') ?? undefined,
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
          <GlassSegmentedControl value={template} onChange={setTemplate} options={(['blank', 'lined', 'dotted', 'grid'] as const).map((t) => ({ value: t, label: t[0].toUpperCase() + t.slice(1) }))} />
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
      </div>
    </GlassDialog>
  )
}
