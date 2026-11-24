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
import { FolderSelect, currentLibraryFolder } from '../folders/folders'
import { addToDocument, isPdfFile, notebookFromPicture, useCurrentPage, useIncoming, type Where } from './incoming'

export function ImportTargetDialog() {
  const file = useIncoming((s) => s.file)
  const clear = useIncoming((s) => s.clear)
  const cur = useCurrentPage()
  const doc = useLiveQuery(() => (cur.docId ? db.documents.get(cur.docId) : undefined), [cur.docId])
  const nav = useNavigate()
  const pdf = !!file && isPdfFile(file)
  const [mode, setMode] = useState<'here' | 'new'>('here')
  const [where, setWhere] = useState<Where>('after')
  const [title, setTitle] = useState('')
  const [folderId, setFolderId] = useState('')
  const [busy, setBusy] = useState(false)
  useEffect(() => {
    if (!file) return
    setTitle(file.name.replace(/\.[^.]+$/, ''))
    setFolderId(currentLibraryFolder())
    setWhere('after')
  }, [file])
  const canAddHere = !!doc && !doc.isPlanner
  const m = canAddHere ? mode : 'new'
  const pageNo = doc ? doc.pages.findIndex((p) => p.id === cur.pageId) + 1 : 0

  const go = async () => {
    if (!file) return
    setBusy(true)
    try {
      if (m === 'here' && doc) {
        const first = await addToDocument(doc, file, where, cur.pageId)
        toast(pdf ? 'PDF pages added' : 'Picture added as a page', 'success')
        clear()
        nav(`/doc/${doc.id}?page=${first}`)
      } else if (pdf) {
        // the usual import dialog (title, folder, where it goes) with this file
        const { setSharedPdf } = await import('./SharedPage')
        setSharedPdf(file)
        clear()
        nav('/documents?shared=1')
      } else {
        const d = await notebookFromPicture(file, title, folderId)
        toast('New notebook created', 'success')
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
      title={pdf ? 'Add PDF' : 'Add picture'}
      width={480}
      footer={
        <>
          {!pdf && (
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
        <div className="flex items-center gap-2 text-[14px] text-[var(--text-2)]">
          {pdf ? <FileText size={18} /> : <ImageIcon size={18} />}
          <span className="truncate">{file?.name}</span>
        </div>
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
          <p className="text-[13px] text-[var(--text-2)]">Next you’ll choose its title and folder.</p>
        ) : (
          <>
            <Field label="Notebook title">
              <input className="field" value={title} onChange={(e) => setTitle(e.target.value)} data-testid="incoming-title" />
            </Field>
            <Field label="Folder">
              <FolderSelect value={folderId} onChange={setFolderId} />
            </Field>
          </>
        )}
      </div>
    </GlassDialog>
  )
}
