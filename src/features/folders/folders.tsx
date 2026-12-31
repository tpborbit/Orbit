import { useEffect, useMemo, useState } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { Check, ChevronLeft, ChevronRight, Folder, FolderPlus, LayoutGrid } from 'lucide-react'
import { db } from '../../db/db'
import type { DocFolder } from '../../db/types'
import { GlassButton, GlassDialog, Field } from '../../components/glass'
import { cx, newId, nowIso, PROJECT_COLORS } from '../../lib/util'
import { useDocDrag } from './docDrag'

export async function createFolder(name: string, parentId?: string, color = PROJECT_COLORS[0]) {
  const now = nowIso()
  const f: DocFolder = { id: newId(), name: name.trim() || 'New folder', parentId, color, createdAt: now, updatedAt: now }
  await db.folders.add(f)
  return f
}

/** Delete a folder; its documents and sub-folders move up to the parent (nothing is deleted). */
export async function deleteFolder(f: DocFolder) {
  await db.transaction('rw', db.folders, db.documents, async () => {
    await db.documents.where('folderId').equals(f.id).modify((d) => {
      d.folderId = f.parentId
    })
    await db.folders.where('parentId').equals(f.id).modify((c) => {
      c.parentId = f.parentId
    })
    await db.folders.delete(f.id)
  })
}

/** All descendant folder ids (to prevent moving a folder into itself). */
export function descendants(folders: DocFolder[], id: string): Set<string> {
  const out = new Set<string>([id])
  let grew = true
  while (grew) {
    grew = false
    for (const f of folders) if (f.parentId && out.has(f.parentId) && !out.has(f.id)) (out.add(f.id), (grew = true))
  }
  return out
}

export function folderPath(folders: DocFolder[], id?: string): DocFolder[] {
  const path: DocFolder[] = []
  const map = new Map(folders.map((f) => [f.id, f]))
  let cur = id ? map.get(id) : undefined
  while (cur && path.length < 50) {
    path.unshift(cur)
    cur = cur.parentId ? map.get(cur.parentId) : undefined
  }
  return path
}

/** a folder's colour, softened like the library's folders */
function soft(c: string) {
  const h = c.replace('#', '')
  const n = [0, 2, 4].map((i) => parseInt(h.slice(i, i + 2), 16) || 0)
  return '#' + n.map((v) => Math.round(v + (255 - v) * 0.42).toString(16).padStart(2, '0')).join('')
}

/**
 * "Select a Location" (like GoodNotes): the folder tree to browse, one level at a time. Tap a folder to choose
 * it (and see what's inside), ‹ to go back up, + for a new folder here. '' = Documents (top level).
 */
export function LocationPicker({ value, onChange }: { value: string; onChange: (id: string) => void }) {
  const folders = useLiveQuery(() => db.folders.toArray(), []) ?? []
  const byId = useMemo(() => new Map(folders.map((f) => [f.id, f])), [folders])
  // start inside the chosen folder's parent, so the chosen one shows with its tick
  const [browse, setBrowse] = useState<string>('')
  const [started, setStarted] = useState(false)
  useEffect(() => {
    if (started || (value && !byId.has(value))) return
    setBrowse(value ? (byId.get(value)?.parentId ?? '') : '')
    setStarted(true)
  }, [value, byId, started])
  const [naming, setNaming] = useState<string | null>(null)
  const here = folders.filter((f) => (f.parentId ?? '') === browse).sort((a, b) => a.name.localeCompare(b.name))
  const hasKids = (id: string) => folders.some((f) => f.parentId === id)
  const cur = browse ? byId.get(browse) : undefined
  const path = folderPath(folders, value)
  const add = async () => {
    const name = (naming ?? '').trim()
    setNaming(null)
    if (!name) return
    const f = await createFolder(name, browse || undefined, PROJECT_COLORS[folders.length % PROJECT_COLORS.length])
    onChange(f.id)
  }
  return (
    <div className="overflow-hidden rounded-2xl border border-[var(--separator)] bg-[var(--hover)]" data-testid="location-picker">
      <div className="flex h-11 items-center gap-1 border-b border-[var(--separator)] px-2">
        {browse ? (
          <button type="button" className="flex h-8 items-center gap-0.5 rounded-lg px-1.5 text-[14px] text-[var(--accent)]" onClick={() => setBrowse(cur?.parentId ?? '')} aria-label="Back" data-testid="location-back">
            <ChevronLeft size={18} />
            {cur?.parentId ? (byId.get(cur.parentId)?.name ?? 'Back') : 'Documents'}
          </button>
        ) : (
          <span className="w-2" />
        )}
        <span className="flex-1 truncate text-center text-[14px] font-semibold">{cur ? cur.name : 'Select a Location'}</span>
        <button type="button" className="flex h-8 w-8 items-center justify-center rounded-lg text-[var(--accent)]" onClick={() => setNaming('')} aria-label="New folder here" data-testid="location-new">
          <FolderPlus size={18} />
        </button>
      </div>
      <ul className="max-h-[232px] overflow-y-auto">
        {!browse && (
          <li>
            <button type="button" onClick={() => onChange('')} className={cx('flex h-11 w-full items-center gap-3 px-3 text-left text-[14px]', value === '' && 'bg-[var(--accent-soft,rgba(10,132,255,0.12))]')} data-testid="location-top">
              <LayoutGrid size={18} className="text-[var(--accent)]" />
              <span className="flex-1 font-medium">Documents</span>
              {value === '' && <Check size={17} className="text-[var(--accent)]" />}
            </button>
          </li>
        )}
        {here.map((f) => (
          <li key={f.id} className="border-t border-[var(--separator)]">
            <button
              type="button"
              onClick={() => {
                onChange(f.id)
                if (hasKids(f.id)) setBrowse(f.id)
              }}
              className={cx('flex h-11 w-full items-center gap-3 px-3 text-left text-[14px]', value === f.id && 'bg-[var(--accent-soft,rgba(10,132,255,0.12))]')}
              aria-label={`Folder ${f.name}`}
              data-testid="location-folder"
            >
              <Folder size={18} fill={soft(f.color)} color={soft(f.color)} />
              <span className="flex-1 truncate">{f.name}</span>
              {value === f.id && <Check size={17} className="text-[var(--accent)]" />}
              {hasKids(f.id) && <ChevronRight size={16} className="text-[var(--text-3,var(--text-2))]" />}
            </button>
          </li>
        ))}
        {naming !== null && (
          <li className="flex items-center gap-2 border-t border-[var(--separator)] px-3 py-2">
            <Folder size={18} className="text-[var(--text-2)]" />
            <input
              autoFocus
              className="field h-9 flex-1"
              placeholder="New folder"
              value={naming}
              onChange={(e) => setNaming(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter') void add()
                if (e.key === 'Escape') setNaming(null)
              }}
              onBlur={() => void add()}
              data-testid="location-new-name"
            />
          </li>
        )}
        {!here.length && browse && naming === null && <li className="border-t border-[var(--separator)] px-3 py-3 text-[13px] text-[var(--text-2)]">No folders inside. Imports go into “{cur?.name}”.</li>}
      </ul>
      <div className="border-t border-[var(--separator)] px-3 py-2 text-[12px] text-[var(--text-2)]" data-testid="location-path">
        Saving to: {['Documents', ...path.map((x) => x.name)].join(' › ')}
      </div>
    </div>
  )
}

/** Folder dropdown with full paths ("Year 1 / Physics"); '' = top level. */
export function FolderSelect({ value, onChange }: { value: string; onChange: (id: string) => void }) {
  const folders = useLiveQuery(() => db.folders.toArray(), []) ?? []
  const options = folders
    .map((f) => ({ id: f.id, label: folderPath(folders, f.id).map((x) => x.name).join(' / ') }))
    .sort((a, b) => a.label.localeCompare(b.label))
  return (
    <select className="field" value={value} onChange={(e) => onChange(e.target.value)} aria-label="Destination folder" data-testid="folder-select">
      <option value="">All documents (top level)</option>
      {options.map((o) => (
        <option key={o.id} value={o.id}>
          {o.label}
        </option>
      ))}
      {/* the folder may still be loading: keep the chosen value valid */}
      {value && !options.some((o) => o.id === value) && <option value={value}>…</option>}
    </select>
  )
}

/** The folder open in the Documents library right now ('' = top level). */
export const currentLibraryFolder = () => new URLSearchParams(location.hash.split('?')[1] ?? '').get('folder') ?? ''

/** Folder tree for choosing a destination. */
export function FolderPickerDialog({
  open,
  title,
  current,
  exclude,
  onPick,
  onClose,
}: {
  open: boolean
  title: string
  current?: string
  exclude?: Set<string>
  onPick: (folderId: string | undefined) => void
  onClose: () => void
}) {
  const folders = useLiveQuery(() => db.folders.toArray(), []) ?? []
  const [newName, setNewName] = useState('')
  const [parentForNew, setParentForNew] = useState<string | undefined>(undefined)
  const tree = useMemo(() => {
    const out: Array<{ f: DocFolder; depth: number }> = []
    const walk = (parent: string | undefined, depth: number) => {
      folders
        .filter((f) => f.parentId === parent)
        .sort((a, b) => a.name.localeCompare(b.name))
        .forEach((f) => {
          out.push({ f, depth })
          walk(f.id, depth + 1)
        })
    }
    walk(undefined, 0)
    return out
  }, [folders])
  const row = (id: string | undefined, label: string, depth: number) => {
    const disabled = !!id && exclude?.has(id)
    return (
      <button
        key={id ?? 'root'}
        disabled={disabled}
        onClick={() => onPick(id)}
        className={cx('glass-control flex h-11 w-full items-center gap-2 rounded-[12px] pr-3 text-left text-[14px] disabled:opacity-35', current === id && 'bg-[var(--accent-soft)]')}
        style={{ paddingLeft: 12 + depth * 20 }}
        data-testid="folder-option"
      >
        <Folder size={17} className="shrink-0 text-[var(--accent-text)]" />
        <span className="truncate">{label}</span>
        {current === id && <span className="ml-auto text-[12px] text-[var(--text-2)]">current</span>}
      </button>
    )
  }
  return (
    <GlassDialog open={open} onClose={onClose} title={title} width={440}>
      <div className="flex flex-col gap-0.5">
        {row(undefined, 'Notebooks', 0)}
        {tree.map(({ f, depth }) => row(f.id, f.name, depth + 1))}
      </div>
      <form
        className="mt-3 flex items-end gap-2 border-t hairline pt-3"
        onSubmit={async (e) => {
          e.preventDefault()
          if (!newName.trim()) return
          const f = await createFolder(newName, parentForNew)
          setNewName('')
          onPick(f.id)
        }}
      >
        <div className="min-w-0 flex-1">
        <Field label="New folder">
          <input className="field w-full" value={newName} onChange={(e) => setNewName(e.target.value)} placeholder="Folder name" />
        </Field>
        </div>
        <select className="field max-w-[34%] min-w-0 shrink" value={parentForNew ?? ''} onChange={(e) => setParentForNew(e.target.value || undefined)} aria-label="Inside">
          <option value="">Top level</option>
          {tree.map(({ f, depth }) => (
            <option key={f.id} value={f.id}>
              {'  '.repeat(depth)}
              {f.name}
            </option>
          ))}
        </select>
        <GlassButton type="submit" variant="primary" iconOnly aria-label="Create folder and move here" icon={<FolderPlus size={18} />} />
      </form>
    </GlassDialog>
  )
}

export function Breadcrumb({ folders, current, onOpen }: { folders: DocFolder[]; current?: string; onOpen: (id?: string) => void }) {
  const path = folderPath(folders, current)
  const over = useDocDrag((x) => (x.active ? x.over : null))
  return (
    <nav aria-label="Folder path" className="flex min-w-0 flex-wrap items-center gap-1 text-[15px]">
      <button data-drop-folder="" className={cx('rounded-lg px-2 py-1 hover:bg-[var(--hover)]', !current && 'font-semibold', over === '' && 'bg-[var(--accent-soft)] ring-2 ring-[var(--accent)]')} onClick={() => onOpen(undefined)}>
        All documents
      </button>
      {path.map((f, i) => (
        <span key={f.id} className="flex items-center gap-1">
          <ChevronRight size={15} className="text-[var(--text-3)]" />
          <button data-drop-folder={f.id} className={cx('max-w-48 truncate rounded-lg px-2 py-1 hover:bg-[var(--hover)]', i === path.length - 1 && 'font-semibold', over === f.id && 'bg-[var(--accent-soft)] ring-2 ring-[var(--accent)]')} onClick={() => onOpen(f.id)}>
            {f.name}
          </button>
        </span>
      ))}
    </nav>
  )
}
