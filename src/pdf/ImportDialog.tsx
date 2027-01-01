import { useEffect, useRef, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { FileUp, LayoutGrid, NotebookPen, FolderOpen, CircleAlert, Image as ImageIcon } from 'lucide-react'
import { db } from '../db/db'
import { createBoard } from '../db/repo'
import type { DocPage, OrbitDocument } from '../db/types'
import { GlassButton, GlassDialog, Field, ProgressBar, textDialog, toast } from '../components/glass'
import { openPdfBlob, pdfTitle, readPageInfo, PdfError, MAX_PDF_BYTES, type PDFDocumentProxy } from './pdf'
import { makeObject } from '../canvas/store'
import { cx, formatBytes, newId, nowIso } from '../lib/util'
import { pickFile } from '../lib/files'
import { LocationPicker, currentLibraryFolder } from '../features/folders/folders'
import { importForeignNotebook, isForeignNotebook } from '../import/notebookImport'
import { isImageFile, notebookFromPictures } from '../features/share/incoming'
import { isOfficeFile, officeToPdf } from '../import/office'
import { importOrbitBundle, mayBeOrbitFile, readOrbitBundle } from '../import/orbitFile'
import { isLockedError, unlockPdf } from '../import/locked'
import { OrbitNative, isAndroidApp, isIosApp } from '../native'
import { uniqueDocTitle } from '../db/uniqueTitle'

type Mode = 'planner' | 'document' | 'board'
type Step = 'pick' | 'reading' | 'review' | 'importing' | 'error' | 'batch' | 'batchDone'

export const isPdfFile = (f: File) => /\.pdf$/i.test(f.name) || f.type === 'application/pdf'
const isOrbitName = (f: File) => /\.orbit(\.zip)?$/i.test(f.name)
const supported = (f: File) => isOrbitName(f) || isPdfFile(f) || isForeignNotebook(f) || isImageFile(f) || isOfficeFile(f)

/** one file of any kind into the library (the iPad's native Import): PDF, Word / PowerPoint, picture, .note, .goodnotes, .orbit PDF */
export async function importAnyFile(f: File, folderId?: string, opts: { as?: 'notebook' | 'planner' | 'board'; projectId?: string; onProgress?: (words: string, part?: number) => void } = {}) {
  if (isOfficeFile(f)) opts.onProgress?.('Turning it into pages…')
  if (isOfficeFile(f)) f = await officeToPdf(f)
  const bundle = (await mayBeOrbitFile(f)) ? await readOrbitBundle(f).catch(() => null) : null
  if (isOrbitName(f) && !bundle) throw new Error('This Samut file can’t be read (it may not have finished downloading)')
  let doc: OrbitDocument
  if (bundle) doc = await importOrbitBundle(bundle, folderId)
  else if (isImageFile(f)) doc = await notebookFromPictures([f], f.name.replace(/\.[^.]+$/, ''), folderId)
  else if (isForeignNotebook(f)) doc = await importForeignNotebook(f, folderId)
  else doc = await importPdfQuick(f, { planner: opts.as === 'planner', folderId, projectId: opts.projectId || undefined, onProgress: opts.onProgress })
  if (opts.as === 'board') return { doc, board: await placeOnNewBoard(doc) }
  return { doc, board: null }
}

/** a file's pages added into a notebook you have open: before or after a page, or at the end */
export async function importIntoDoc(f: File, docId: string, pageId: string, where: 'before' | 'after' | 'end') {
  const target = await db.documents.get(docId)
  if (!target) throw new Error('That notebook is gone')
  const { doc: tmp } = await importAnyFile(f)
  // the new pages keep pointing at the imported file; anything on them (pictures) moves along
  const pages = tmp.pages.map((p) => (p.source.kind === 'pdf' ? { ...p, source: { ...p.source, fileId: p.source.fileId ?? tmp.fileId } } : p))
  const objs = await db.canvasObjects.where('ownerId').startsWith(`${tmp.id}:`).toArray()
  // all or nothing, into the pages as they are now (a big file takes a while: pages may have been added meanwhile)
  await db.transaction('rw', db.documents, db.canvasObjects, db.recordings, async () => {
    const now = await db.documents.get(docId)
    if (!now) throw new Error('That notebook is gone. The file was imported as a new one.')
    for (const o of objs) await db.canvasObjects.update(o.id, { ownerId: `${docId}:${o.ownerId.slice(tmp.id.length + 1)}` })
    // its voice recordings too (they stayed with the notebook that goes, where nothing could play them)
    await db.recordings.where('ownerKey').equals(tmp.id).modify({ ownerKey: docId })
    const all = [...now.pages]
    const i = all.findIndex((p) => p.id === pageId)
    const at = where === 'end' || i < 0 ? all.length : where === 'before' ? i : i + 1
    all.splice(at, 0, ...pages)
    await db.documents.update(docId, { pages: all, updatedAt: nowIso() })
    await db.documents.delete(tmp.id)
  })
  return { doc: target, firstPageId: pages[0]?.id }
}

/** every page of a notebook on a new infinite board (four across) */
export async function placeOnNewBoard(doc: OrbitDocument) {
  const board = await createBoard({ name: doc.title })
  const width = 420, gap = 40, cols = 4
  let rowH = 0, y = 0, z = 0
  const objs = doc.pages.map((p, i) => {
    const h = (p.height / p.width) * width
    if (i % cols === 0 && i) {
      y += rowH + gap
      rowH = 0
    }
    rowH = Math.max(rowH, h)
    return makeObject('pdfPage', board.id, ++z, { x: (i % cols) * (width + gap), y, width, height: h }, { documentId: doc.id, pageId: p.id })
  })
  await db.canvasObjects.bulkAdd(objs)
  await db.boards.update(board.id, { updatedAt: nowIso(), viewport: { x: 0, y: 0, scale: 1 } })
  return board
}

/** one PDF straight into the library (no review step): used when several files are imported together */
export async function importPdfQuick(f: File, opts: { planner: boolean; folderId?: string; workspaceId?: string; projectId?: string; onProgress?: (words: string, part?: number) => void }) {
  if (f.size > MAX_PDF_BYTES) throw new Error(`${formatBytes(f.size)} — the limit is ${formatBytes(MAX_PDF_BYTES)}`)
  let pdf: PDFDocumentProxy
  try {
    pdf = await openPdfBlob(f)
  } catch (e) {
    if (!isLockedError(e)) throw e
    const open = await unlockPdf(f)
    if (!open) throw new Error('Locked — skipped')
    f = open
    pdf = await openPdfBlob(open)
  }
  try {
    if (pdf.numPages < 1) throw new PdfError('empty', 'This PDF has no pages.')
    const title = await pdfTitle(pdf, f.name)
    const total = pdf.numPages
    const info = await readPageInfo(pdf, (n) => opts.onProgress?.(`Page ${n} of ${total}`, (n / total) * 0.9))
    const pages: DocPage[] = info.map((pi, index) => ({ id: newId(), source: { kind: 'pdf', index }, width: pi.width, height: pi.height, rotation: pi.rotation }))
    const fileId = newId()
    const now = nowIso()
    const doc: OrbitDocument = {
      id: newId(),
      title: title.trim() || f.name.replace(/\.pdf$/i, ''),
      kind: 'pdf',
      fileId,
      fileName: f.name,
      fileSize: f.size,
      pages,
      workspaceId: opts.workspaceId || undefined,
      projectId: opts.projectId || undefined,
      favorite: false,
      paper: 'white',
      isPlanner: opts.planner,
      folderId: opts.folderId || undefined,
      createdAt: now,
      updatedAt: now,
    }
    await db.transaction('rw', db.files, db.documents, async () => {
      await db.files.add({ id: fileId, name: f.name, type: 'application/pdf', size: f.size, blob: f, createdAt: now })
      doc.title = await uniqueDocTitle(doc.title, doc.folderId)
      await db.documents.add(doc)
    })
    return doc
  } finally {
    void pdf.loadingTask.destroy()
  }
}

type BatchItem = { file: File; state: 'waiting' | 'working' | 'done' | 'failed' | 'skipped'; message?: string; docId?: string }

function Preview({ pdf, index }: { pdf: PDFDocumentProxy; index: number }) {
  const ref = useRef<HTMLCanvasElement>(null)
  const [ratio, setRatio] = useState(1.3)
  useEffect(() => {
    let alive = true
    let task: { cancel: () => void } | null = null
    ;(async () => {
      try {
        const page = await pdf.getPage(index + 1)
        const vp1 = page.getViewport({ scale: 1 })
        if (!alive) return
        setRatio(vp1.height / vp1.width)
        const vp = page.getViewport({ scale: 180 / vp1.width })
        const c = ref.current
        if (!c) return
        c.width = vp.width
        c.height = vp.height
        const t = page.render({ canvas: c, canvasContext: c.getContext('2d')!, viewport: vp })
        task = t
        await t.promise
      } catch {
        /* cancelled */
      }
    })()
    return () => {
      alive = false
      task?.cancel()
    }
  }, [pdf, index])
  return (
    <div className="flex flex-col items-center gap-1">
      <canvas ref={ref} className="w-full rounded-md border border-black/10 bg-white shadow-sm" style={{ aspectRatio: `1 / ${ratio}` }} />
      <span className="text-[11px] text-[var(--text-2)]">{index + 1}</span>
    </div>
  )
}

export function ImportPdfDialog({ open, onClose, initialFile, initialFiles, defaultBoardId }: { open: boolean; onClose: () => void; initialFile?: File | null; initialFiles?: File[] | null; defaultBoardId?: string }) {
  const nav = useNavigate()
  const [step, setStep] = useState<Step>('pick')
  const [file, setFile] = useState<File | null>(null)
  const [pdf, setPdf] = useState<PDFDocumentProxy | null>(null)
  const [title, setTitle] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [mode, setMode] = useState<Mode>(isAndroidApp ? 'document' : 'planner')
  const [workspaceId, setWorkspaceId] = useState('')
  const [projectId, setProjectId] = useState('')
  // defaults to the folder that's open in the library each time the dialog opens; can be changed below
  const [folderId, setFolderId] = useState(currentLibraryFolder)
  useEffect(() => {
    if (open) setFolderId(currentLibraryFolder())
  }, [open])
  const [boardId, setBoardId] = useState(defaultBoardId ?? '__new')
  const [progress, setProgress] = useState(0)
  const [previewCount, setPreviewCount] = useState(12)
  const cancelled = useRef(false)
  const [batch, setBatch] = useState<BatchItem[]>([])
  /** pictures: one notebook with a page each (default), or a notebook per picture */
  const [picturesTogether, setPicturesTogether] = useState(true)
  const workspaces = useLiveQuery(() => db.workspaces.toArray(), []) ?? []
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const boards = useLiveQuery(() => db.boards.filter((b) => !b.plannerDate).toArray(), []) ?? []

  const reset = () => {
    void pdf?.loadingTask.destroy()
    setPdf(null)
    setFile(null)
    setStep('pick')
    setError(null)
    setProgress(0)
    setPreviewCount(12)
    setBatch([])
    cancelled.current = false
  }

  const close = () => {
    cancelled.current = true
    reset()
    onClose()
  }

  const load = async (f: File) => {
    setFile(f)
    setError(null)
    if (isForeignNotebook(f)) {
      // a Notability or GoodNotes notebook: pages, PDFs, pictures, text and handwriting come in as a new notebook
      setStep('importing')
      setProgress(0.3)
      try {
        const doc = await importForeignNotebook(f, folderId || undefined)
        toast(`Imported “${doc.title}” (${doc.pages.length} page${doc.pages.length === 1 ? '' : 's'})`, 'success')
        onClose()
        nav(`/doc/${doc.id}`)
      } catch (e) {
        setError(e instanceof Error ? e.message : String(e))
        setStep('error')
      }
      return
    }
    if (isOrbitName(f) || /\.pdf$/i.test(f.name) || f.type === 'application/pdf') {
      // an Orbit file (….orbit, or ….orbit.pdf): opens fully editable, exactly as it was saved
      const bundle = await readOrbitBundle(f).catch(() => null)
      if (bundle) {
        setStep('importing')
        setProgress(0.5)
        try {
          const doc = await importOrbitBundle(bundle, folderId || undefined)
          toast(`Opened “${doc.title}” from the Samut file — fully editable`, 'success')
          onClose()
          nav(`/doc/${doc.id}`)
        } catch (e) {
          setError(e instanceof Error ? e.message : String(e))
          setStep('error')
        }
        return
      }
    }
    if (!/\.pdf$/i.test(f.name) && f.type !== 'application/pdf') {
      setError('Please choose a PDF, Notability (.note) or GoodNotes (.goodnotes) file.')
      setStep('error')
      return
    }
    if (f.size > MAX_PDF_BYTES) {
      setError(`This PDF is ${formatBytes(f.size)}. The limit is ${formatBytes(MAX_PDF_BYTES)}.`)
      setStep('error')
      return
    }
    setStep('reading')
    try {
      let p: PDFDocumentProxy
      try {
        p = await openPdfBlob(f)
      } catch (e) {
        // a locked PDF: ask for its password, then go on with the unlocked copy
        if (!isLockedError(e)) throw e
        const open = await unlockPdf(f)
        if (!open) {
          setStep('pick')
          return
        }
        setFile(open)
        f = open
        p = await openPdfBlob(open)
      }
      if (p.numPages < 1) throw new PdfError('empty', 'This PDF has no pages.')
      setPdf(p)
      setTitle(await pdfTitle(p, f.name))
      setStep('review')
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
      setStep('error')
    }
  }

  /** one file: the usual review; several: a list, imported one after another */
  const take = async (files: File[]) => {
    if (files.length === 1 && isOfficeFile(files[0])) {
      // Word / PowerPoint: made into a PDF first, then the usual review
      setStep('reading')
      try {
        return await load(await officeToPdf(files[0]))
      } catch (e) {
        setError(e instanceof Error ? e.message : String(e))
        setStep('error')
        return
      }
    }
    if (files.length === 1 && !isImageFile(files[0])) return load(files[0])
    if (!files.length) return
    setBatch(files.map((file) => (supported(file) ? { file, state: 'waiting' } : { file, state: 'skipped', message: 'Not a Samut, PDF, Word, PowerPoint, picture, .note or .goodnotes file' })))
    setStep('batch')
  }

  useEffect(() => {
    if (open && initialFiles?.length) void take(initialFiles)
    else if (open && initialFile) void load(initialFile)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open, initialFile, initialFiles])

  /** a shared link (GoodNotes, Notability, Google Drive, any PDF link): opened in Orbit's own browser on iPad;
   * whatever you download there (e.g. GoodNotes' "Export as PDF") comes straight in here */
  const fromLink = async () => {
    const url = (await textDialog({ title: 'Import from a link', body: 'Paste a GoodNotes share link (or any link to a PDF). It opens here; use its Download / Export as PDF, and the file comes into Samut.', placeholder: 'https://web.goodnotes.com/s/…', confirmLabel: 'Open' }))?.trim()
    if (!url) return
    if (!/^https?:\/\//i.test(url)) return toast('That isn’t a web link.', 'error')
    try {
      const { data, name, mime } = await OrbitNative.openWebImport({ url })
      if (!data) return
      const bin = atob(data)
      const bytes = new Uint8Array(bin.length)
      for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i)
      await take([new File([bytes], name || 'Download.pdf', { type: mime || 'application/pdf' })])
    } catch (e) {
      toast(e instanceof Error ? e.message : String(e), 'error')
    }
  }

  const choose = async () => {
    const files = await pickFile('.orbit,.zip,application/pdf,.pdf,.note,.goodnotes,image/*,.doc,.docx,.ppt,.pptx,.txt,text/plain', true)
    if (files.length) await take(files)
  }

  const importAll = async () => {
    cancelled.current = false
    setStep('importing')
    setProgress(0)
    const items = batch.slice()
    const todo = items.filter((b) => b.state === 'waiting').length
    let n = 0
    const pics: number[] = []
    for (let i = 0; i < items.length; i++) {
      if (items[i].state !== 'waiting') continue
      // pictures together: gathered, made into one notebook after the loop
      if (picturesTogether && isImageFile(items[i].file)) {
        pics.push(i)
        continue
      }
      if (cancelled.current) break
      items[i] = { ...items[i], state: 'working' }
      setBatch(items.slice())
      setTitle(items[i].file.name)
      try {
        let f = items[i].file
        if (isOfficeFile(f)) f = await officeToPdf(f)
        const bundle = (await mayBeOrbitFile(f)) ? await readOrbitBundle(f).catch(() => null) : null
        if (isOrbitName(f) && !bundle) throw new Error('This Samut file can’t be read')
        const doc = bundle
          ? await importOrbitBundle(bundle, folderId || undefined)
          : isImageFile(f)
          ? await notebookFromPictures([f], f.name.replace(/\.[^.]+$/, ''), folderId || undefined)
          : isForeignNotebook(f)
          ? await importForeignNotebook(f, folderId || undefined)
          : await importPdfQuick(f, { planner: mode !== 'document', folderId, workspaceId: mode === 'document' ? workspaceId : undefined, projectId })
        items[i] = { ...items[i], state: 'done', docId: doc.id, message: `${doc.pages.length} page${doc.pages.length === 1 ? '' : 's'}` }
      } catch (e) {
        items[i] = { ...items[i], state: 'failed', message: e instanceof Error ? e.message : String(e) }
      }
      n++
      setProgress(n / Math.max(1, todo))
      setBatch(items.slice())
    }
    if (pics.length && !cancelled.current) {
      pics.forEach((i) => (items[i] = { ...items[i], state: 'working' }))
      setBatch(items.slice())
      try {
        const first = items[pics[0]].file.name.replace(/\.[^.]+$/, '')
        const doc = await notebookFromPictures(pics.map((i) => items[i].file), pics.length > 1 ? `${first} + ${pics.length - 1} more` : first, folderId || undefined)
        pics.forEach((i, k) => (items[i] = { ...items[i], state: 'done', docId: doc.id, message: `page ${k + 1} of “${doc.title}”` }))
      } catch (e) {
        pics.forEach((i) => (items[i] = { ...items[i], state: 'failed', message: e instanceof Error ? e.message : String(e) }))
      }
      n += pics.length
      setProgress(1)
      setBatch(items.slice())
    }
    const ok = items.filter((b) => b.state === 'done').length
    const bad = items.filter((b) => b.state === 'failed').length
    toast(`Imported ${ok} file${ok === 1 ? '' : 's'}${bad ? ` · ${bad} couldn't be imported` : ''}`, bad ? 'info' : 'success')
    setStep('batchDone')
  }

  const doImport = async () => {
    if (!pdf || !file) return
    cancelled.current = false
    setStep('importing')
    setProgress(0)
    try {
      const info = await readPageInfo(pdf, (n) => setProgress((n / pdf.numPages) * 0.8))
      if (cancelled.current) return
      const pages: DocPage[] = info.map((pi, index) => ({ id: newId(), source: { kind: 'pdf', index }, width: pi.width, height: pi.height, rotation: pi.rotation }))
      const fileId = newId()
      const now = nowIso()
      const doc: OrbitDocument = {
        id: newId(),
        title: title.trim() || file.name.replace(/\.pdf$/i, ''),
        kind: 'pdf',
        fileId,
        fileName: file.name,
        fileSize: file.size,
        pages,
        workspaceId: mode === 'document' && workspaceId ? workspaceId : undefined,
        projectId: projectId || undefined,
        favorite: false,
        paper: 'white',
        isPlanner: mode === 'planner',
        folderId: folderId || undefined,
        createdAt: now,
        updatedAt: now,
      }
      // The original file is stored once, as a Blob (never base64), and never modified.
      await db.transaction('rw', db.files, db.documents, async () => {
        await db.files.add({ id: fileId, name: file.name, type: 'application/pdf', size: file.size, blob: file, createdAt: now })
        doc.title = await uniqueDocTitle(doc.title, doc.folderId)
        await db.documents.add(doc)
      })
      setProgress(0.9)
      if (mode === 'board') {
        const board = boardId === '__new' ? await createBoard({ name: doc.title }) : await db.boards.get(boardId)
        if (!board) throw new Error('Board not found')
        const existing = await db.canvasObjects.where('ownerId').equals(board.id).toArray()
        let z = existing.reduce((m, o) => Math.max(m, o.z), 0)
        const maxY = existing.reduce((m, o) => Math.max(m, o.y + o.height), -Infinity)
        const y0 = existing.length ? maxY + 80 : 0
        const cols = 4
        const width = 420
        const gap = 40
        let rowH = 0
        let y = y0
        const objs = pages.map((p, i) => {
          const h = (p.height / p.width) * width
          if (i % cols === 0 && i) {
            y += rowH + gap
            rowH = 0
          }
          rowH = Math.max(rowH, h)
          return makeObject('pdfPage', board.id, ++z, { x: (i % cols) * (width + gap), y, width, height: h }, { documentId: doc.id, pageId: p.id })
        })
        await db.canvasObjects.bulkAdd(objs)
        await db.boards.update(board.id, { updatedAt: nowIso(), viewport: { x: 0, y: 0, scale: 1 } })
        toast(`Placed ${pages.length} page${pages.length === 1 ? '' : 's'} on “${board.name}”`, 'success')
        close()
        nav(`/board/${board.id}`)
        return
      }
      toast(`Imported “${doc.title}” (${pages.length} pages)`, 'success')
      close()
      nav(`/doc/${doc.id}`)
    } catch (e) {
      setError(`Import failed: ${e instanceof Error ? e.message : String(e)}`)
      setStep('error')
    }
  }

  const allModes: Array<{ m: Mode; title: string; body: string; icon: React.ReactNode }> = [
    { m: 'planner', title: 'Planner notebook', body: 'A standalone planner, shown in Planner and Notebooks.', icon: <NotebookPen size={20} /> },
    { m: 'document', title: 'Document in a workspace', body: 'Keep it with related boards and notes.', icon: <FolderOpen size={20} /> },
    { m: 'board', title: 'Pages on a board', body: 'Place every page on an infinite canvas.', icon: <LayoutGrid size={20} /> },
  ]
  // the Android app says it as the iPad does
  const modes = !isAndroidApp ? allModes : (['document', 'planner', 'board'] as const).map((m) => ({ ...allModes.find((x) => x.m === m)!, title: { document: 'Notebook', planner: 'Planner', board: 'On a board' }[m] }))

  return (
    <GlassDialog
      open={open}
      onClose={step === 'importing' ? () => (cancelled.current = true) : close}
      title={isAndroidApp && step === 'review' ? 'Where should this go?' : 'Import files'}
      width={720}
      dismissible={step !== 'importing'}
      footer={
        step === 'review' ? (
          <>
            <GlassButton variant="ghost" className="mr-auto" onClick={reset}>
              Choose another
            </GlassButton>
            <GlassButton onClick={close}>Cancel</GlassButton>
            <GlassButton variant="primary" onClick={doImport} data-testid="import-confirm">
              {isAndroidApp ? 'Import here' : 'Import'}
            </GlassButton>
          </>
        ) : step === 'batch' ? (
          <>
            <GlassButton variant="ghost" className="mr-auto" onClick={reset}>
              Choose others
            </GlassButton>
            <GlassButton onClick={close}>Cancel</GlassButton>
            <GlassButton variant="primary" onClick={importAll} disabled={!batch.some((b) => b.state === 'waiting')} data-testid="import-all">
              Import {((n) => `${n} file${n === 1 ? "" : "s"}`)(batch.filter((b) => b.state === "waiting").length)}
            </GlassButton>
          </>
        ) : step === 'batchDone' ? (
          <GlassButton variant="primary" onClick={close} data-testid="import-done">
            Done
          </GlassButton>
        ) : step === 'importing' ? (
          <GlassButton onClick={() => (cancelled.current = true)}>Cancel</GlassButton>
        ) : step === 'error' ? (
          <>
            <GlassButton onClick={close}>Close</GlassButton>
            <GlassButton variant="primary" onClick={() => (reset(), void choose())}>
              Choose another file
            </GlassButton>
          </>
        ) : undefined
      }
    >
      {step === 'pick' && (
        <div
          className="flex flex-col items-center gap-4 rounded-[22px] border-2 border-dashed border-[var(--separator)] px-6 py-12 text-center"
          onDragOver={(e) => e.preventDefault()}
          onDrop={(e) => {
            e.preventDefault()
            const files = [...e.dataTransfer.files]
            if (files.length) void take(files)
          }}
        >
          <div className="flex h-14 w-14 items-center justify-center rounded-2xl bg-[var(--accent-soft)] text-[var(--accent-text)]">
            <FileUp size={26} />
          </div>
          <div>
            <div className="text-[17px] font-semibold">Choose PDFs, Word, PowerPoint, pictures, Notability (.note) or GoodNotes (.goodnotes) files</div>
            <div className="mt-1 text-[14px] text-[var(--text-2)]">{isAndroidApp ? 'Pick one or several at once (touch and hold to choose several).' : 'Pick one or several at once. On iPad this opens the Files app (tap Select to choose several). On a computer you can also drop files here.'}</div>
          </div>
          <div className="flex flex-wrap items-center justify-center gap-2">
            <GlassButton variant="primary" onClick={choose} data-testid="choose-pdf">
              Choose files…
            </GlassButton>
            {isIosApp && (
              <GlassButton onClick={() => void fromLink()} data-testid="import-link">
                From a link (GoodNotes…)
              </GlassButton>
            )}
          </div>
          <div className="text-[12px] text-[var(--text-3)]">The file stays on this device. Up to {formatBytes(MAX_PDF_BYTES)}.</div>
        </div>
      )}
      {step === 'reading' && <div className="py-16 text-center text-[var(--text-2)]">Reading “{file?.name}”…</div>}
      {step === 'error' && (
        <div className="flex flex-col items-center gap-3 py-12 text-center" role="alert">
          <CircleAlert size={32} className="text-[var(--danger)]" />
          <div className="max-w-md text-[15px]">{error}</div>
          {file && <div className="text-[12px] text-[var(--text-3)]">{file.name}</div>}
        </div>
      )}
      {step === 'review' && pdf && file && (
        <div className="flex flex-col gap-5">
          <div className="grid gap-3 sm:grid-cols-[1fr_auto]">
            <Field label="Title">
              <input className="field" value={title} onChange={(e) => setTitle(e.target.value)} data-autofocus />
            </Field>
            <div className="flex items-end gap-4 pb-2 text-[13px] text-[var(--text-2)]">
              <span>
                <b className="text-[var(--text)]" data-testid="page-count">
                  {pdf.numPages}
                </b>{' '}
                pages
              </span>
              <span>{formatBytes(file.size)}</span>
            </div>
          </div>
          <div className="grid grid-cols-3 gap-3 sm:grid-cols-6">
            {Array.from({ length: Math.min(previewCount, pdf.numPages) }, (_, i) => (
              <Preview key={i} pdf={pdf} index={i} />
            ))}
          </div>
          {pdf.numPages > previewCount && (
            <GlassButton variant="glass" size="sm" className="self-center" onClick={() => setPreviewCount((c) => c + 24)}>
              Show more pages ({pdf.numPages - previewCount} more)
            </GlassButton>
          )}
          <div>
            <div className="mb-2 text-[13px] font-medium text-[var(--text-2)]">Import as</div>
            <div className="grid gap-2 sm:grid-cols-3">
              {modes.map((m) => (
                <button
                  key={m.m}
                  onClick={() => setMode(m.m)}
                  aria-pressed={mode === m.m}
                  className={cx(
                    'glass-control flex flex-col items-start gap-1.5 rounded-[16px] border p-3 text-left',
                    mode === m.m ? 'border-[var(--accent)] bg-[var(--accent-soft)]' : 'hairline',
                  )}
                >
                  <span className={mode === m.m ? 'text-[var(--accent-text)]' : 'text-[var(--text-2)]'}>{m.icon}</span>
                  <span className="text-[14px] font-semibold">{m.title}</span>
                  <span className="text-[12px] text-[var(--text-2)]">{m.body}</span>
                </button>
              ))}
            </div>
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            {mode === 'document' && (
              <Field label="Workspace">
                <select className="field" value={workspaceId} onChange={(e) => setWorkspaceId(e.target.value)}>
                  <option value="">No workspace</option>
                  {workspaces.map((w) => (
                    <option key={w.id} value={w.id}>
                      {w.name}
                    </option>
                  ))}
                </select>
              </Field>
            )}
            {mode === 'board' && (
              <Field label="Board">
                <select className="field" value={boardId} onChange={(e) => setBoardId(e.target.value)}>
                  <option value="__new">New board</option>
                  {boards.map((b) => (
                    <option key={b.id} value={b.id}>
                      {b.name}
                    </option>
                  ))}
                </select>
              </Field>
            )}
            {mode !== 'board' && (
              <div className="flex flex-col gap-1.5">
                <span className="text-[13px] font-medium text-[var(--text-2)]">Location</span>
                <LocationPicker value={folderId} onChange={setFolderId} />
              </div>
            )}
            <Field label="Project (optional)">
              <select className="field" value={projectId} onChange={(e) => setProjectId(e.target.value)}>
                <option value="">None</option>
                {projects.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.icon} {p.name}
                  </option>
                ))}
              </select>
            </Field>
          </div>
          {mode === 'board' && pdf.numPages > 40 && (
            <p className="text-[12px] text-[var(--text-2)]">Large documents work better as a planner notebook; you can still place individual pages on boards later.</p>
          )}
        </div>
      )}
      {(step === 'batch' || step === 'batchDone' || (step === 'importing' && batch.length > 0)) && (
        <div className="flex flex-col gap-4">
          <ul className="flex max-h-[44vh] flex-col gap-1.5 overflow-auto" data-testid="import-list">
            {batch.map((b, i) => (
              <li key={i} className="glass-control hairline flex items-center gap-3 rounded-[14px] border px-3 py-2">
                <span className="text-[var(--text-2)]">{isForeignNotebook(b.file) ? <NotebookPen size={18} /> : isImageFile(b.file) ? <ImageIcon size={18} /> : <FileUp size={18} />}</span>
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-[14px] font-medium">{b.file.name}</span>
                  <span className={cx('block text-[12px]', b.state === 'failed' || b.state === 'skipped' ? 'text-[var(--danger)]' : 'text-[var(--text-2)]')}>
                    {b.state === 'waiting' && formatBytes(b.file.size)}
                    {b.state === 'working' && 'Importing…'}
                    {b.state === 'done' && `Imported · ${b.message}`}
                    {(b.state === 'failed' || b.state === 'skipped') && b.message}
                  </span>
                </span>
                {b.state === 'done' && b.docId && step === 'batchDone' && (
                  <GlassButton size="sm" variant="glass" onClick={() => (close(), nav(`/doc/${b.docId}`))}>
                    Open
                  </GlassButton>
                )}
                {step === 'batch' && (
                  <button className="text-[12px] text-[var(--text-2)] underline" onClick={() => setBatch((all) => all.filter((_, j) => j !== i))} aria-label={`Remove ${b.file.name}`}>
                    Remove
                  </button>
                )}
              </li>
            ))}
          </ul>
          {step === 'batch' && (
            <div className="grid gap-3 sm:grid-cols-2">
              {batch.filter((b) => b.state === 'waiting' && isImageFile(b.file)).length > 1 && (
                <Field label="Pictures import as">
                  <select className="field" value={picturesTogether ? 'one' : 'each'} onChange={(e) => setPicturesTogether(e.target.value === 'one')} data-testid="pictures-as">
                    <option value="one">One notebook, a page per picture</option>
                    <option value="each">A notebook for each picture</option>
                  </select>
                </Field>
              )}
              <Field label="PDFs import as">
                <select className="field" value={mode === 'board' ? 'planner' : mode} onChange={(e) => setMode(e.target.value as Mode)}>
                  <option value="planner">Planner notebooks</option>
                  <option value="document">Documents</option>
                </select>
              </Field>
              <div className="flex flex-col gap-1.5">
                <span className="text-[13px] font-medium text-[var(--text-2)]">Location</span>
                <LocationPicker value={folderId} onChange={setFolderId} />
              </div>
              {mode === 'document' && (
                <Field label="Workspace">
                  <select className="field" value={workspaceId} onChange={(e) => setWorkspaceId(e.target.value)}>
                    <option value="">No workspace</option>
                    {workspaces.map((w) => (
                      <option key={w.id} value={w.id}>
                        {w.name}
                      </option>
                    ))}
                  </select>
                </Field>
              )}
            </div>
          )}
        </div>
      )}
      {step === 'importing' && (
        <div className="flex flex-col gap-3 py-12">
          <div className="text-center text-[15px]">Importing “{title}”…</div>
          <ProgressBar value={progress} />
          <div className="text-center text-[12px] text-[var(--text-2)]">{Math.round(progress * 100)}%</div>
        </div>
      )}
    </GlassDialog>
  )
}
