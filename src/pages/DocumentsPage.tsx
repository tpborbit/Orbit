/* Notebooks, as on the iPhone and iPad (Shell/ShellNotebooks.swift): the folder path and favourites, continue
 * where you left off, folders, notebooks, select several, search (inside the notebooks too), and in the Paper
 * theme on a wide screen the folder list with a note to yourself. */
import { canConvertOffice } from '../import/office'
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { BookOpen, BookText, ChevronRight, CircleCheck, Copy, Download, Ellipsis, FileText, Flag, Folder, FolderInput, FolderPlus, History, ImagePlus, Info, Link, ListTodo, Lock, LockOpen, Palette, Pencil, Plus, Share, Star, StarOff, Trash2, ListChecks } from 'lucide-react'
import { db } from '../db/db'
import { duplicateDocument } from '../db/repo'
import { trashDocument } from '../db/trash'
import type { DocFolder, OrbitDocument } from '../db/types'
import { askText, openMenu, PaperButton, PaperChip, PaperBack, PaperChips, PaperEmpty, PaperHeader, PaperPage, PaperSection, useBackClose, type MenuItem } from '../app/paper'
import { useMedia } from '../lib/useMedia'
import { useSettings } from '../stores/settings'
import { confirmDialog, toast } from '../components/glass'
import { ImportPdfDialog } from '../pdf/ImportDialog'
import { PageThumb } from '../pdf/PageThumb'
import { DocInfoDialog } from './DocumentPage'
import { NotesView } from '../features/notes/NotesView'
import { takeSharedFiles } from '../features/share/SharedPage'
import { FolderPickerDialog, createFolder, deleteFolder, descendants, folderPath } from '../features/folders/folders'
import { DocDragGhost, useDocDrag } from '../features/folders/docDrag'
import { useNativeDocDrag } from '../features/folders/nativeDocDrag'
import { exportFolder } from '../features/folders/exportFolder'
import { IconPickerDialog } from '../features/icons/customIcons'
import { LinkToTaskDialog } from '../features/tasks/LinkToTask'
import { NewNotebook } from '../features/notebooks/NewNotebook'
import { DocTile, FOLDER_COLOURS, FolderTile, Recent } from '../features/notebooks/tiles'
import { choosePassword, hasLockPassword, unlockNotebook } from '../features/notebooks/lock'
import { getDayNotebook } from '../features/nativeShell/nativeShell'
import type { AllHit } from '../pdf/searchAll'
import { openWithZoom } from '../lib/motion'
import { isIosApp, isNativeApp, OrbitNative } from '../native'
import { cx, nowIso, toDateKey } from '../lib/util'
import { pickFile } from '../lib/files'

const count = (n: number, one: string) => `${n} ${one}${n === 1 ? '' : 's'}`
const IMPORTS = '.orbit,.zip,application/pdf,.pdf,.note,.goodnotes,image/*,.doc,.docx,.ppt,.pptx,.txt,text/plain'

export function DocumentsPage() {
  const nav = useNavigate()
  const [params, setParams] = useSearchParams()
  const [importing, setImporting] = useState<{ files?: File[] } | null>(null)
  const [newNb, setNewNb] = useState(false)
  const current = params.get('folder') ?? ''
  const docs = useLiveQuery(() => db.documents.toArray(), [])
  const folderList = useLiveQuery(() => db.folders.toArray(), [])
  const all = useMemo(() => docs ?? [], [docs])
  const folders = useMemo(() => folderList ?? [], [folderList])
  const notes = useLiveQuery(() => db.notes.count(), []) ?? 0
  const [view, setView] = useState<'library' | 'favourites' | 'flagged'>('library')
  const [q, setQ] = useState('')
  const search = useRef<HTMLInputElement>(null)
  // multi-select
  const [selecting, setSelecting] = useState(false)
  const [picked, setPicked] = useState<string[]>([])
  const [pickedFolders, setPickedFolders] = useState<string[]>([])
  // dialogs about one item
  const [moving, setMoving] = useState<{ docs: string[]; folders: string[] } | null>(null)
  const [info, setInfo] = useState<OrbitDocument | null>(null)
  const [cover, setCover] = useState<OrbitDocument | null>(null)
  const [icon, setIcon] = useState<DocFolder | null>(null)
  const [linking, setLinking] = useState<string[] | null>(null)
  const phone = useMedia('(max-width: 519px)')
  const wide = useMedia('(min-width: 760px)')
  const paper = useSettings().uiStyle === 'paper'

  const endSelect = () => {
    setSelecting(false)
    setPicked([])
    setPickedFolders([])
  }
  useBackClose(selecting, endSelect)

  // "Import" from a link elsewhere (?import=1), files shared into Samut (?shared=1), search from the top bar
  useEffect(() => {
    if (!params.get('import') && !params.get('shared') && !params.get('search')) return
    const p = new URLSearchParams(params)
    if (p.get('import')) setImporting({})
    if (p.get('shared')) {
      const files = takeSharedFiles()
      if (files.length) setImporting({ files })
    }
    if (p.get('search')) setTimeout(() => search.current?.focus(), 60)
    for (const k of ['import', 'shared', 'search']) p.delete(k)
    setParams(p, { replace: true })
  }, [params, setParams])

  const openFolder = (id: string) => {
    setView('library')
    setQ('')
    setParams(id ? { folder: id } : {})
  }
  const here = folders.find((f) => f.id === current)
  const path = folderPath(folders, current || undefined)
  const known = new Set(folders.map((f) => f.id))
  const s = q.trim().toLowerCase()
  const atHome = view === 'library' && !current && !s
  const byName = (a: DocFolder, b: DocFolder) => a.name.localeCompare(b.name)
  const shownFolders = (s ? folders.filter((f) => f.name.toLowerCase().includes(s)) : view === 'library' ? folders.filter((f) => (current ? f.parentId === current : !f.parentId || !known.has(f.parentId))) : []).sort(byName)
  const shown = (s ? all.filter((d) => d.title.toLowerCase().includes(s)) : view === 'favourites' ? all.filter((d) => d.favorite) : all.filter((d) => (current ? d.folderId === current : !d.folderId || !known.has(d.folderId)))).sort((a, b) => b.updatedAt.localeCompare(a.updatedAt))
  const recent = [...all].sort((a, b) => b.updatedAt.localeCompare(a.updatedAt)).slice(0, 15)
  // a big library is drawn a screenful first and the rest a moment later
  const [drawn, setDrawn] = useState(48)
  useEffect(() => {
    if (drawn >= shown.length) return
    const t = setTimeout(() => setDrawn((n) => n + 120), 30)
    return () => clearTimeout(t)
  }, [drawn, shown.length])

  // words inside the notebooks: PDF text, typed text, handwriting and pictures
  const [inside, setInside] = useState<{ hits: AllHit[]; busy: boolean }>({ hits: [], busy: false })
  useEffect(() => {
    setInside({ hits: [], busy: s.length > 1 })
    if (s.length < 2) return
    let stop = false
    const t = setTimeout(() => {
      void import('../pdf/searchAll')
        .then((m) => m.searchEverything(q.trim(), (hits) => !stop && setInside({ hits: [...hits], busy: true }), () => stop))
        .then((hits) => !stop && setInside((now) => ({ hits: hits ?? now.hits, busy: false })))
        .catch(() => !stop && setInside((now) => ({ ...now, busy: false })))
    }, 350)
    return () => {
      stop = true
      clearTimeout(t)
    }
  }, [s, q])
  const locked = new Set(all.filter((d) => d.locked).map((d) => d.id))
  const hits = inside.hits.filter((h) => !locked.has(h.docId)).slice(0, 80)

  // ---- moving
  const nameOf = (id: string) => folders.find((f) => f.id === id)?.name ?? 'Notebooks'
  const move = useCallback(
    async (docIds: string[], folderIds: string[], target: string) => {
      const all = await db.folders.toArray()
      const to = target || undefined
      const docsToMove = (await db.documents.bulkGet(docIds)).filter((d) => d && (d.folderId ?? '') !== target)
      // a folder can't go inside itself (or a folder inside it)
      const foldersToMove = all.filter((f) => folderIds.includes(f.id) && (f.parentId ?? '') !== target && !(to && descendants(all, f.id).has(to)))
      if (!docsToMove.length && !foldersToMove.length) return
      await db.documents.where('id').anyOf(docsToMove.map((d) => d!.id)).modify({ folderId: to, updatedAt: nowIso() })
      for (const f of foldersToMove) await db.folders.update(f.id, { parentId: to, updatedAt: nowIso() })
      toast(`Moved to ${all.find((f) => f.id === target)?.name ?? 'Notebooks'}`, 'success')
    },
    [],
  )
  const dropOne = useCallback((id: string, folder: string) => void move([id], [], folder), [move])
  useNativeDocDrag(isIosApp && !selecting, dropOne)

  // ---- opening and the menus
  const open = (d: OrbitDocument, from?: HTMLElement | null) => openWithZoom((from?.firstElementChild as HTMLElement | null) ?? from ?? null, () => nav(`/doc/${d.id}`))
  const toggle = (id: string) => setPicked((p) => (p.includes(id) ? p.filter((x) => x !== id) : [...p, id]))
  const toggleFolder = (id: string) => setPickedFolders((p) => (p.includes(id) ? p.filter((x) => x !== id) : [...p, id]))

  const lock = async (d: OrbitDocument) => {
    if (d.locked) {
      if (!(await unlockNotebook(d.id, d.title))) return
      await db.documents.update(d.id, { locked: false })
      return
    }
    if (!hasLockPassword() && !(await choosePassword())) return
    await db.documents.update(d.id, { locked: true })
    toast(`“${d.title}” locked`)
  }
  const bin = async (d: OrbitDocument) => {
    await trashDocument(d)
    toast(`“${d.title}” moved to the Recycle Bin`)
  }
  const docMenu = (d: OrbitDocument, el: HTMLElement) =>
    openMenu(
      el,
      [
        { label: 'Open', icon: <BookOpen size={18} />, onClick: () => open(d) },
        isIosApp && { label: 'Open in new window', onClick: () => void import('../native').then((m) => m.openInNewWindow(d.id)).catch((e) => toast(String(e), 'error')) },
        {
          label: 'Select',
          icon: <CircleCheck size={18} />,
          separator: true,
          onClick: () => {
            setSelecting(true)
            setPicked([d.id])
          },
        },
        { label: 'Rename…', icon: <Pencil size={18} />, onClick: () => askText({ title: 'Rename notebook', value: d.title, button: 'Rename', done: (title) => void db.documents.update(d.id, { title, updatedAt: nowIso() }) }) },
        { label: d.favorite ? 'Remove from favourites' : 'Add to favourites', icon: d.favorite ? <StarOff size={18} /> : <Star size={18} />, onClick: () => void db.documents.update(d.id, { favorite: !d.favorite, updatedAt: nowIso() }) },
        { label: 'Move to…', icon: <Folder size={18} />, onClick: () => setMoving({ docs: [d.id], folders: [] }) },
        { label: 'Duplicate', icon: <Copy size={18} />, onClick: () => void duplicateDocument(d).catch((e) => toast(`The notebook couldn’t be copied: ${e instanceof Error ? e.message : e}`, 'error')) },
        { label: d.locked ? 'Remove lock…' : 'Lock…', icon: d.locked ? <LockOpen size={18} /> : <Lock size={18} />, onClick: () => void lock(d) },
        {
          label: 'Version history…',
          icon: <History size={18} />,
          onClick: () =>
            void (async () => {
              // a copy shows what's in it: a locked notebook is opened first
              if (d.locked && !(await unlockNotebook(d.id, d.title))) return
              await (await import('../features/versions/versions')).snapshotDoc(d.id).catch(() => false)
              nav(`/versions?doc=${d.id}`)
            })(),
        },
        {
          label: 'More',
          icon: <Ellipsis size={18} />,
          items: [
            { label: d.cover ? 'Change cover…' : 'Set cover…', icon: <ImagePlus size={18} />, onClick: () => setCover(d) },
            { label: 'Details & links…', icon: <Info size={18} />, onClick: () => setInfo(d) },
            { label: 'Link to task…', icon: <ListTodo size={18} />, onClick: () => setLinking([d.id]) },
          ],
        },
        { label: 'Move to Recycle Bin', icon: <Trash2 size={18} />, danger: true, separator: true, onClick: () => void bin(d) },
      ],
      d.title,
    )

  const newFolder = (parent = current) =>
    askText({
      title: 'New folder',
      message: parent ? `Inside “${nameOf(parent)}”` : undefined,
      placeholder: 'Folder name',
      button: 'Create',
      done: (name) => void createFolder(name, parent || undefined, FOLDER_COLOURS[0][0]),
    })

  const colours = (ids: string[], current?: string): MenuItem[] =>
    FOLDER_COLOURS.map(([c, label]) => ({
      label,
      icon: <span className="inline-block h-4 w-4 rounded-full" style={{ background: c }} />,
      checked: current === c,
      onClick: () => {
        for (const id of ids) void db.folders.update(id, { color: c, updatedAt: nowIso() })
        if (selecting) endSelect()
      },
    }))

  const folderMenu = (f: DocFolder, el: HTMLElement) =>
    openMenu(
      el,
      [
        { label: 'Rename…', icon: <Pencil size={18} />, onClick: () => askText({ title: 'Rename folder', value: f.name, button: 'Rename', done: (name) => void db.folders.update(f.id, { name, updatedAt: nowIso() }) }) },
        { label: 'Open', icon: <Folder size={18} />, onClick: () => openFolder(f.id) },
        {
          label: 'New folder inside',
          icon: <FolderPlus size={18} />,
          onClick: () => {
            openFolder(f.id)
            newFolder(f.id)
          },
        },
        { label: 'Move to…', icon: <FolderInput size={18} />, onClick: () => setMoving({ docs: [], folders: [f.id] }) },
        { label: 'Export all notebooks', icon: <Share size={18} />, onClick: () => void exportFolder(f) },
        {
          label: 'Select',
          icon: <CircleCheck size={18} />,
          onClick: () => {
            setSelecting(true)
            setPickedFolders([f.id])
          },
        },
        { label: 'Colour', icon: <Palette size={18} />, items: colours([f.id], f.color?.toLowerCase()) },
        { label: 'Icon…', icon: <ImagePlus size={18} />, onClick: () => setIcon(f) },
        {
          label: 'Delete folder',
          icon: <Trash2 size={18} />,
          danger: true,
          separator: true,
          onClick: async () => {
            if (!(await confirmDialog({ title: `Delete “${f.name}”?`, body: 'Its notebooks stay in your library.', confirmLabel: 'Delete', danger: true }))) return
            await deleteFolder(f)
            if (path.some((x) => x.id === f.id)) openFolder(f.parentId ?? '')
          },
        },
      ],
      f.name,
    )

  // ---- import
  const fromFiles = async () => {
    const files = await pickFile(IMPORTS, true)
    if (files.length) setImporting({ files })
  }
  const fromLink = () =>
    askText({
      title: 'Import from a link',
      message: 'A PDF or document address',
      placeholder: 'https://…',
      button: 'Import',
      done: (url) => {
        if (!/^https?:\/\//i.test(url)) return toast('That isn’t a web link.', 'error')
        void OrbitNative.openWebImport({ url })
          .then(({ data, name, mime }) => {
            if (!data) return
            const bytes = Uint8Array.from(atob(data), (x) => x.charCodeAt(0))
            setImporting({ files: [new File([bytes], name || 'Download.pdf', { type: mime || 'application/pdf' })] })
          })
          .catch((e) => toast(e instanceof Error ? e.message : String(e), 'error'))
      },
    })
  const importFiles = (el: HTMLElement | null) => {
    // the website has one way in: the dialog's own file picker
    if (!isNativeApp) return setImporting({})
    openMenu(
      el,
      [
        { label: 'From Files…', icon: <FileText size={18} />, onClick: () => void fromFiles() },
        { label: 'From a link…', icon: <Link size={18} />, onClick: fromLink },
      ],
      'Import',
    )
  }

  // ---- select several
  const n = picked.length + pickedFolders.length
  const summary = [pickedFolders.length && count(pickedFolders.length, 'folder'), picked.length && count(picked.length, 'notebook')].filter(Boolean).join(' and ')
  const selectAll = () => {
    setPicked(shown.map((d) => d.id))
    setPickedFolders(shownFolders.map((f) => f.id))
  }
  const favouritePicked = async () => {
    const on = !picked.every((id) => all.find((d) => d.id === id)?.favorite)
    await db.documents.where('id').anyOf(picked).modify({ favorite: on, updatedAt: nowIso() })
    endSelect()
  }
  const deletePicked = async () => {
    const title = !pickedFolders.length ? `Move ${count(picked.length, 'notebook')} to the Recycle Bin?` : `Delete ${summary}?`
    const body = !pickedFolders.length
      ? 'You can put them back from the Recycle Bin.'
      : !picked.length
        ? 'The notebooks inside the folders stay in your library.'
        : 'The notebooks inside the folders stay in your library. The picked notebooks go to the Recycle Bin.'
    if (!(await confirmDialog({ title, body, confirmLabel: pickedFolders.length ? 'Delete' : 'Move to Recycle Bin', danger: true }))) return
    for (const f of folders.filter((f) => pickedFolders.includes(f.id))) await deleteFolder(f)
    for (const d of all.filter((d) => picked.includes(d.id))) await trashDocument(d)
    endSelect()
  }

  const title = selecting ? (n ? `${n} selected` : 'Select') : view === 'favourites' ? 'Favourites' : view === 'flagged' ? 'Flagged pages' : (here?.name ?? 'Notebooks')
  const done = (
    <PaperButton variant="primary" onClick={endSelect} data-testid="shell-select-done">
      Done
    </PaperButton>
  )
  const actions = phone ? (
    <>
      <PaperButton
        square
        aria-label="More"
        data-testid="shell-more"
        icon={<Ellipsis size={18} />}
        onClick={(e) => {
          const el = e.currentTarget
          openMenu(
            el,
            selecting
              ? [
                  { label: 'Select all', icon: <ListChecks size={18} />, onClick: selectAll },
                  { label: 'Move', icon: <Folder size={18} />, disabled: !n, onClick: () => setMoving({ docs: picked, folders: pickedFolders }) },
                  { label: 'Favourite', icon: <Star size={18} />, disabled: !picked.length, onClick: () => void favouritePicked() },
                  { label: 'Link to task', icon: <ListTodo size={18} />, disabled: !picked.length, onClick: () => setLinking(picked) },
                  !!pickedFolders.length && { label: 'Colour', icon: <Palette size={18} />, items: colours(pickedFolders) },
                  { label: 'Move to Recycle Bin', icon: <Trash2 size={18} />, danger: true, disabled: !n, onClick: () => void deletePicked() },
                ]
              : [
                  { label: 'Select', icon: <CircleCheck size={18} />, onClick: () => setSelecting(true), testid: 'select-docs' },
                  { label: 'New folder', icon: <FolderPlus size={18} />, onClick: () => newFolder(), testid: 'new-folder' },
                  { label: 'Import', icon: <Download size={18} />, onClick: () => importFiles(el), testid: 'import-pdf' },
                ],
          )
        }}
      />
      {selecting ? done : <PaperButton variant="primary" square aria-label="New notebook" data-testid="shell-new-notebook" icon={<Plus size={20} />} onClick={() => setNewNb(true)} />}
    </>
  ) : selecting ? (
    <>
      <PaperButton icon={<ListChecks size={16} />} aria-label="Select all" onClick={selectAll}>
        All
      </PaperButton>
      <PaperButton icon={<Folder size={16} />} disabled={!n} onClick={() => setMoving({ docs: picked, folders: pickedFolders })} data-testid="shell-select-move">
        Move
      </PaperButton>
      {!!pickedFolders.length && (
        <PaperButton icon={<Palette size={16} />} aria-label="Folder colour" onClick={(e) => openMenu(e.currentTarget, colours(pickedFolders), 'Colour')}>
          Colour
        </PaperButton>
      )}
      <PaperButton square icon={<Star size={16} />} aria-label="Favourite" disabled={!picked.length} onClick={() => void favouritePicked()} />
      <PaperButton square icon={<ListTodo size={16} />} aria-label="Link to task" disabled={!picked.length} onClick={() => setLinking(picked)} />
      <PaperButton square variant="danger" icon={<Trash2 size={16} />} aria-label="Move to Recycle Bin" disabled={!n} onClick={() => void deletePicked()} />
      {done}
    </>
  ) : (
    <>
      <PaperButton icon={<CircleCheck size={16} />} onClick={() => setSelecting(true)} data-testid="select-docs">
        Select
      </PaperButton>
      <PaperButton icon={<FolderPlus size={16} />} onClick={() => newFolder()} data-testid="new-folder">
        New folder
      </PaperButton>
      <PaperButton icon={<Download size={16} />} onClick={(e) => importFiles(e.currentTarget)} data-testid="import-pdf">
        Import
      </PaperButton>
      <PaperButton variant="primary" icon={<Plus size={16} />} onClick={() => setNewNb(true)} data-testid="shell-new-notebook">
        New notebook
      </PaperButton>
    </>
  )

  if (params.get('tab') === 'notes')
    return (
      <PaperPage>
        <PaperHeader title="Notes" eyebrow="Typed notes" back={<PaperBack label="Notebooks" onClick={() => setParams({})} />} />
        <NotesView />
      </PaperPage>
    )

  const grid = 'grid grid-cols-2 gap-x-4 gap-y-5 min-[500px]:grid-cols-[repeat(auto-fill,minmax(134px,1fr))]'
  const empty = !shown.length && !shownFolders.length && !s && !selecting && view !== 'flagged' && docs !== undefined
  const newButton = (
    <PaperButton variant="primary" icon={<Plus size={16} />} onClick={() => setNewNb(true)}>
      New notebook
    </PaperButton>
  )
  return (
    <PaperPage max={1200}>
      <div
        className="[&>.pp-header]:mb-3"
        onDragOver={(e) => e.dataTransfer.types.includes('Files') && e.preventDefault()}
        onDrop={(e) => {
          const files = [...e.dataTransfer.files]
          if (!files.length) return
          e.preventDefault()
          setImporting({ files })
        }}
      >
        <PaperHeader title={title} back={current && view === 'library' && !selecting ? <PaperBack label={here?.parentId ? nameOf(here.parentId) : 'Notebooks'} onClick={() => openFolder(here?.parentId ?? '')} /> : undefined} actions={actions} />
        <input
          ref={search}
          type="search"
          value={q}
          onChange={(e) => setQ(e.target.value)}
          placeholder="Search notebooks and folders"
          aria-label="Search notebooks and folders"
          enterKeyHint="search"
          className="pp-field mb-3 w-full"
          data-testid="library-search"
        />
        <PaperChips>
          <nav aria-label="Folder path" className="contents">
            <PaperChip on={view === 'library' && !current} onClick={() => openFolder('')} data-drop-folder="">
              <span className="flex items-center gap-1.5">
                <BookText size={14} /> Notebooks
              </span>
            </PaperChip>
            {path.map((f) => (
              <span key={f.id} className="flex items-center gap-1.5">
                <ChevronRight size={13} className="text-[var(--text-3)]" />
                <PaperChip on={f.id === current && view === 'library'} onClick={() => openFolder(f.id)} data-drop-folder={f.id}>
                  <span className="flex items-center gap-1.5" aria-label={`Folder ${f.name}`}>
                    <Folder size={14} fill={f.color} color={f.color} /> {f.name}
                  </span>
                </PaperChip>
              </span>
            ))}
          </nav>
          <span className="w-2" />
          <PaperChip on={view === 'favourites'} onClick={() => setView(view === 'favourites' ? 'library' : 'favourites')}>
            <span className="flex items-center gap-1.5">
              <Star size={13} fill="#ffcc00" color="#ffb800" /> Favourites
            </span>
          </PaperChip>
          {all.some((d) => d.pages.some((p) => p.flagged)) && (
            <PaperChip on={view === 'flagged'} onClick={() => setView(view === 'flagged' ? 'library' : 'flagged')}>
              <span className="flex items-center gap-1.5">
                <Flag size={13} /> Flagged pages
              </span>
            </PaperChip>
          )}
          {notes > 0 && <PaperChip onClick={() => setParams({ tab: 'notes' })}>Typed notes</PaperChip>}
        </PaperChips>

        <div className={cx(paper && wide && 'grid grid-cols-[200px_minmax(0,1fr)] gap-7')}>
          {paper && wide && <FolderColumn folders={folders} docs={all} inPath={new Set(path.map((f) => f.id))} onOpen={openFolder} />}
          <div className="min-w-0" data-testid="doc-grid">
            {view === 'flagged' ? (
              <FlaggedPages docs={all} q={q} />
            ) : (
              <>
                {atHome && !selecting && !!all.length && (
                  <PaperSection title="Continue where you left off">
                    <Recent docs={recent} onToday={() => void getDayNotebook(toDateKey()).then((d) => nav(`/doc/${d.id}`))} onOpen={(d) => open(d)} onMenu={docMenu} />
                  </PaperSection>
                )}
                {(!!shownFolders.length || (atHome && !selecting && !!all.length)) && (
                  <PaperSection title="Folders">
                    <div className={grid}>
                      {shownFolders.map((f) => {
                        const sub = folders.filter((x) => x.parentId === f.id).length
                        const inside = all.filter((d) => d.folderId === f.id).length
                        return (
                          <FolderTile
                            key={f.id}
                            folder={f}
                            counts={[sub ? count(sub, 'folder') : '', count(inside, 'notebook')].filter(Boolean).join(' · ')}
                            selecting={selecting}
                            picked={pickedFolders.includes(f.id)}
                            onOpen={() => (selecting ? toggleFolder(f.id) : openFolder(f.id))}
                            onMenu={(el) => folderMenu(f, el)}
                            onDrop={(to) => to !== f.id && void move([], [f.id], to)}
                          />
                        )
                      })}
                      {atHome && !selecting && (
                        <button type="button" onClick={() => newFolder()} className="flex aspect-[1.28] flex-col items-center justify-center gap-1 self-start rounded-[12px] border-[1.5px] border-dashed border-[var(--separator)] text-[13px] text-[var(--text-2)]">
                          <Plus size={22} /> New folder
                        </button>
                      )}
                    </div>
                  </PaperSection>
                )}
                {!!shown.length && (
                  <PaperSection title={s ? 'Notebooks found' : view === 'favourites' ? 'Favourites' : current ? 'In this folder' : 'Notebooks'}>
                    <div className={grid}>
                      {shown.slice(0, drawn).map((d) => (
                        <DocTile
                          key={d.id}
                          doc={d}
                          folder={view === 'favourites' || s ? folders.find((f) => f.id === d.folderId) : undefined}
                          selecting={selecting}
                          picked={picked.includes(d.id)}
                          onOpen={(el) => (selecting ? toggle(d.id) : open(d, el))}
                          onMenu={(el) => docMenu(d, el)}
                          onDrop={(to) => (selecting ? void move(picked, pickedFolders, to).then(endSelect) : void move([d.id], [], to))}
                          dragLabel={selecting && picked.length > 1 ? `${picked.length} documents` : undefined}
                        />
                      ))}
                    </div>
                  </PaperSection>
                )}
                {s.length > 1 && (
                  <PaperSection title="Inside your notebooks: text, handwriting and pictures">
                    {hits.map((h, i) => {
                      const d = all.find((x) => x.id === h.docId)
                      return (
                        <button key={`${h.docId}-${h.pageId}-${i}`} type="button" className="flex min-h-12 w-full items-center gap-3 py-1 text-left" onClick={() => nav(`/doc/${h.docId}${h.pageId ? `?pageId=${h.pageId}` : ''}`)} data-testid="search-hit">
                          <span className="flex h-14 w-11 shrink-0 items-center justify-center overflow-hidden rounded-[4px] bg-[var(--hover)]">
                            {d && h.pageId && d.pages.find((p) => p.id === h.pageId) ? <PageThumb doc={d} page={d.pages.find((p) => p.id === h.pageId)!} className="w-full" /> : <FileText size={18} />}
                          </span>
                          <span className="min-w-0 flex-1">
                            <span className="block truncate text-[14px] font-semibold">
                              {h.title}
                              {h.page ? ` · Page ${h.page}` : ''}
                            </span>
                            <span className="line-clamp-2 text-[12px] text-[var(--text-2)]">{h.snippet}</span>
                          </span>
                        </button>
                      )
                    })}
                    {!hits.length && <p className="pp-hint">{inside.busy ? 'Searching inside your notebooks…' : 'Nothing inside your notebooks matches'}</p>}
                  </PaperSection>
                )}
                {empty &&
                  (view === 'favourites' ? (
                    <PaperEmpty icon={<Star size={26} />} title="No favourites yet" body="Tap the arrow by a notebook’s name, then Add to favourites." />
                  ) : current ? (
                    <PaperEmpty icon={<Folder size={26} />} title="This folder is empty" body="Start a notebook in it, or hold and drag one here from your library." action={newButton} />
                  ) : (
                    !all.length && <PaperEmpty icon={<BookText size={26} />} title="Your notebooks live here" body={canConvertOffice ? "Start a new one, or bring in a PDF, Word or PowerPoint file with Import." : "Start a new one, or bring in a PDF or pictures with Import."} action={newButton} />
                  ))}
              </>
            )}
          </div>
        </div>
      </div>
      <DocDragGhost />
      <ImportPdfDialog open={!!importing} onClose={() => setImporting(null)} initialFiles={importing?.files ?? null} />
      <NewNotebook open={newNb} folder={current} onClose={() => setNewNb(false)} />
      <FolderPickerDialog
        open={!!moving}
        title="Move to"
        current={undefined}
        exclude={new Set((moving?.folders ?? []).flatMap((id) => [...descendants(folders, id)]))}
        onClose={() => setMoving(null)}
        onPick={(id) => {
          if (moving) void move(moving.docs, moving.folders, id ?? '')
          setMoving(null)
          if (selecting) endSelect()
        }}
      />
      {info && <DocInfoDialog open onClose={() => setInfo(null)} doc={info} />}
      <IconPickerDialog
        open={!!cover}
        title={`Cover for “${cover?.title ?? ''}”`}
        shapes={false}
        current={cover?.cover}
        resetLabel="Show first page"
        onPick={(c) => cover && void db.documents.update(cover.id, { cover: c, updatedAt: nowIso() })}
        onClose={() => setCover(null)}
      />
      <IconPickerDialog
        open={!!icon}
        title={`Icon for “${icon?.name ?? ''}”`}
        current={icon?.icon}
        resetLabel="No icon"
        onPick={(c) => icon && void db.folders.update(icon.id, { icon: c, updatedAt: nowIso() })}
        onClose={() => setIcon(null)}
      />
      <LinkToTaskDialog open={!!linking} links={(linking ?? []).map((documentId) => ({ documentId }))} onClose={() => setLinking(null)} onDone={() => (setLinking(null), selecting && endSelect())} />
    </PaperPage>
  )
}

/** Paper, wide screens: the folders in a column, and a note to yourself (kept on this device) */
function FolderColumn({ folders, docs, inPath, onOpen }: { folders: DocFolder[]; docs: OrbitDocument[]; inPath: Set<string>; onOpen: (id: string) => void }) {
  const [note, setNote] = useState(() => localStorage.getItem('orbit-paper-note') ?? 'one page at a time')
  const over = useDocDrag((x) => (x.active ? x.over : null))
  const ids = new Set(folders.map((f) => f.id))
  const tops = folders.filter((f) => !f.parentId || !ids.has(f.parentId)).sort((a, b) => a.name.localeCompare(b.name, undefined, { sensitivity: 'base' }))
  return (
    <aside className="min-w-0 pt-3" data-testid="paper-folders">
      <div className="pp-caps mb-2">Folders</div>
      {tops.map((f) => (
        <button key={f.id} type="button" data-drop-folder={f.id} onClick={() => onOpen(f.id)} aria-label={`Folder ${f.name}`} className={cx('flex min-h-11 w-full items-center gap-2.5 border-b border-dotted border-[var(--separator)] text-left text-[14px]', inPath.has(f.id) && 'font-semibold', over === f.id && 'bg-[var(--accent-soft)]')}>
          <span className="h-3.5 w-3.5 shrink-0 rounded-[3px]" style={{ background: f.color }} />
          <span className="min-w-0 flex-1 truncate">{f.name}</span>
          <span className="text-[12px] text-[var(--text-3)]">{docs.filter((d) => d.folderId === f.id).length + folders.filter((x) => x.parentId === f.id).length}</span>
        </button>
      ))}
      {!tops.length && <div className="text-[13px] text-[var(--text-3)]">No folders yet</div>}
      <div className="pp-caps mt-6 mb-2">A note to myself</div>
      <textarea
        value={note}
        onChange={(e) => {
          setNote(e.target.value)
          localStorage.setItem('orbit-paper-note', e.target.value)
        }}
        aria-label="A note to myself"
        rows={6}
        className="pp-note w-full resize-none"
      />
    </aside>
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
      <PaperEmpty icon={<Flag size={26} />} title="No flagged pages" body="Flag a page from its ••• menu in the page sidebar (or select several pages and tap the flag)." />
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
            <PaperButton
              square
              variant="quiet"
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
