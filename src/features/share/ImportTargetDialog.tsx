/* Where should a shared / opened file go? Shown when a PDF or picture arrives from another app.
 *  - into the notebook you have open: before or after the page you're on, or at the end
 *  - as a new document, in a folder you pick
 *  - (pictures) as a typed note, like before */
import { useEffect, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { FileText, Image as ImageIcon } from 'lucide-react'
import { db } from '../../db/db'
import { Field, GlassButton, GlassDialog, GlassSegmentedControl, toast } from '../../components/glass'
import { LocationPicker, currentLibraryFolder } from '../folders/folders'
import { addManyToDocument, isPdfFile, notebookFromPictures, useCurrentPage, useIncoming, type Where } from './incoming'

export function ImportTargetDialog() {
  const files = useIncoming((s) => s.files)
  const file = files[0] ?? null
  const many = files.length > 1
  const clear = useIncoming((s) => s.clear)
  const cur = useCurrentPage()
  const doc = useLiveQuery(() => (cur.docId ? db.documents.get(cur.docId) : undefined), [cur.docId])
  const nav = useNavigate()
  // any PDF among them: a new document goes through the import dialog; only pictures: one notebook, a page each
  const pdf = files.some(isPdfFile)
  const allPdf = files.length > 0 && files.every(isPdfFile)
  const [mode, setMode] = useState<'here' | 'new'>('here')
  const [where, setWhere] = useState<Where>('after')
  const [title, setTitle] = useState('')
  const [folderId, setFolderId] = useState('')
  const [busy, setBusy] = useState(false)
  useEffect(() => {
    if (!file) return
    setTitle(file.name.replace(/\.[^.]+$/, ''))
    // (more files may still be arriving; the title stays the first one's)
    setFolderId(currentLibraryFolder())
    setWhere('after')
    if (useIncoming.getState().preferNew) setMode('new')
  }, [file])
  const preferNew = useIncoming((s) => s.preferNew)
  useEffect(() => {
    if (preferNew) setMode('new')
  }, [preferNew])
  const canAddHere = !!doc && !doc.isPlanner
  const m = canAddHere ? mode : 'new'
  const pageNo = doc ? doc.pages.findIndex((p) => p.id === cur.pageId) + 1 : 0

  const go = async () => {
    if (!file) return
    setBusy(true)
    try {
      if (m === 'here' && doc) {
        const first = await addManyToDocument(doc.id, files, where, cur.pageId)
        toast(many ? `${files.length} files added` : allPdf ? 'PDF pages added' : 'Picture added as a page', 'success')
        clear()
        nav(first ? `/doc/${doc.id}?page=${first}` : `/doc/${doc.id}`)
      } else if (pdf) {
        // the usual import dialog (title, folder, where it goes) with these files
        const { setSharedFiles } = await import('./SharedPage')
        setSharedFiles(files)
        clear()
        nav('/documents?shared=1')
      } else {
        const d = await notebookFromPictures(files, title, folderId)
        toast(many ? `New notebook with ${files.length} pages` : 'New notebook created', 'success')
        clear()
        nav(`/doc/${d.id}`)
      }
    } catch (e) {
      toast(e instanceof Error ? e.message : 'Couldn’t add that file.', 'error')
    } finally {
      setBusy(false)
    }
  }
  const asNote = async () => {
    if (!file) return
    clear()
    const { pictureToNote } = await import('./SharedPage')
    await pictureToNote(file)
  }

  return (
    <GlassDialog
      open={!!file}
      onClose={clear}
      title={many ? `Add ${files.length} files` : allPdf ? 'Add PDF' : 'Add picture'}
      width={480}
      footer={
        <>
          {!pdf && !many && (
            <GlassButton variant="ghost" className="mr-auto" onClick={() => void asNote()} data-testid="incoming-note">
              Save as typed note
            </GlassButton>
          )}
          <GlassButton onClick={clear}>Cancel</GlassButton>
          <GlassButton variant="primary" disabled={busy} onClick={() => void go()} data-testid="incoming-go">
            {m === 'here' ? 'Add' : pdf ? 'Continue' : 'Create'}
          </GlassButton>
        </>
      }
    >
      <div className="flex flex-col gap-4" data-testid="incoming-dialog">
        <ul className="flex max-h-40 flex-col gap-1 overflow-auto" data-testid="incoming-files">
          {files.map((f, i) => (
            <li key={i} className="flex items-center gap-2 text-[14px] text-[var(--text-2)]">
              {isPdfFile(f) ? <FileText size={18} /> : <ImageIcon size={18} />}
              <span className="truncate">{f.name}</span>
            </li>
          ))}
        </ul>
        {canAddHere && (
          <GlassSegmentedControl
            value={m}
            onChange={setMode}
            options={[
              { value: 'here', label: `Add to “${doc.title}”` },
              { value: 'new', label: 'New document' },
            ]}
          />
        )}
        {m === 'here' && doc ? (
          <Field label={pageNo ? `Where (you’re on page ${pageNo} of ${doc.pages.length})` : 'Where'}>
            <GlassSegmentedControl
              value={where}
              onChange={setWhere}
              options={[
                { value: 'before', label: 'Before this page' },
                { value: 'after', label: 'After this page' },
                { value: 'end', label: 'At the end' },
              ]}
            />
          </Field>
        ) : pdf ? (
          <p className="text-[13px] text-[var(--text-2)]">{many ? 'Next you’ll choose how they’re imported and the folder.' : 'Next you’ll choose its title and folder.'}</p>
        ) : (
          <>
            <Field label="Notebook title">
              <input className="field" value={title} onChange={(e) => setTitle(e.target.value)} data-testid="incoming-title" />
            </Field>
            <div className="flex flex-col gap-1.5">
              <span className="text-[13px] font-medium text-[var(--text-2)]">Location</span>
              <LocationPicker value={folderId} onChange={setFolderId} />
            </div>
          </>
        )}
      </div>
    </GlassDialog>
  )
}
