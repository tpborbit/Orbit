/* Screenshot of a lassoed / boxed area: copy, save or share, paste into the page, or add to a typed note. */
import { useEffect, useMemo, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { ClipboardCopy, FilePlus2, NotebookText, Share2 } from 'lucide-react'
import { GlassButton, GlassDialog, toast } from '../components/glass'
import { PickerDialog } from '../components/Picker'
import { db } from '../db/db'
import { storeImage } from '../lib/files'
import { nowIso } from '../lib/util'
import { setImageClipboard } from './actions'

export interface Shot {
  blob: Blob
  bounds: { x: number; y: number; width: number; height: number }
}

const fileName = () => `Samut screenshot ${new Date().toISOString().slice(0, 16).replace('T', ' ').replace(':', '.')}.png`

/** copy a picture to the system clipboard; false when the browser won't allow it */
export async function copyImage(blob: Blob): Promise<boolean> {
  try {
    if (!('ClipboardItem' in window) || !navigator.clipboard?.write) return false
    await navigator.clipboard.write([new ClipboardItem({ 'image/png': blob })])
    return true
  } catch {
    return false
  }
}

/** share sheet (iPad / phones: Save Image, Files, LINE…); computers: download */
export async function shareImage(blob: Blob): Promise<'shared' | 'saved' | 'cancelled'> {
  const file = new File([blob], fileName(), { type: 'image/png' })
  if (navigator.canShare?.({ files: [file] })) {
    try {
      await navigator.share({ files: [file] })
      return 'shared'
    } catch (e) {
      if ((e as Error).name === 'AbortError') return 'cancelled'
    }
  }
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = file.name
  document.body.appendChild(a)
  a.click()
  a.remove()
  setTimeout(() => URL.revokeObjectURL(url), 5000)
  return 'saved'
}

/** add the picture to a note (new or existing); returns the note id */
export async function addShotToNote(blob: Blob, noteId: string | null): Promise<string> {
  // notes code loads only when needed (keeps notebooks quick to open)
  const [{ createNote }, { noteHtml }, { appendImageHtml }] = await Promise.all([import('../features/notes/NotesView'), import('../features/notes/RichNoteEditor'), import('../features/notes/noteNodes')])
  const img = await storeImage(new File([blob], fileName(), { type: 'image/png' }))
  if (!noteId) {
    const n = await createNote({ title: 'Screenshot', html: appendImageHtml('<h1>Screenshot</h1>', img.id) })
    return n.id
  }
  const n = await db.notes.get(noteId)
  if (!n) throw new Error('That note was deleted.')
  await db.notes.update(noteId, { html: appendImageHtml(noteHtml(n), img.id), updatedAt: nowIso() })
  return noteId
}

export function ScreenshotDialog({ shot, onClose, onPaste }: { shot: Shot | null; onClose: () => void; onPaste: (shot: Shot) => void }) {
  const nav = useNavigate()
  const [pickNote, setPickNote] = useState(false)
  const [busy, setBusy] = useState(false)
  const url = useMemo(() => (shot ? URL.createObjectURL(shot.blob) : ''), [shot])
  useEffect(() => () => void (url && URL.revokeObjectURL(url)), [url])
  const notes = useLiveQuery(() => (pickNote ? db.notes.toArray() : []), [pickNote]) ?? []
  if (!shot) return null
  const act = async (fn: () => Promise<void>) => {
    setBusy(true)
    try {
      await fn()
    } catch (e) {
      toast((e as Error).message, 'error')
    } finally {
      setBusy(false)
    }
  }
  const toNote = (id: string | null) =>
    act(async () => {
      setPickNote(false)
      const nid = await addShotToNote(shot.blob, id)
      onClose()
      toast(id ? 'Added to the note' : 'Saved as a new note', 'success', { action: { label: 'Open', run: () => nav(`/documents?tab=notes&note=${nid}`) } })
    })
  const btn = 'flex min-h-[64px] flex-1 flex-col items-center justify-center gap-1 rounded-[14px] bg-[var(--hover)] px-2 text-[12px] font-medium hover:bg-[var(--pressed)] disabled:opacity-50'
  return (
    <>
      <GlassDialog open={!pickNote} onClose={onClose} title="Screenshot" width={480}>
        <div className="mb-4 flex max-h-[46vh] items-center justify-center overflow-hidden rounded-[12px] bg-[repeating-conic-gradient(#0000000d_0_25%,transparent_0_50%)] bg-[length:16px_16px] p-2">
          <img src={url} alt="Screenshot preview" className="max-h-[44vh] max-w-full object-contain shadow-sm" data-testid="screenshot-preview" />
        </div>
        <div className="grid grid-cols-2 gap-2 sm:grid-cols-4" data-testid="screenshot-actions">
          <button
            className={btn}
            disabled={busy}
            onClick={() =>
              act(async () => {
                setImageClipboard(shot.blob) // long-press → Paste on any Samut page
                if (await copyImage(shot.blob)) {
                  toast('Screenshot copied', 'success')
                  onClose()
                  return
                }
                // iPad Safari may refuse: the share sheet has Copy too
                toast('Copy isn’t allowed here — use Share → Copy.', 'info')
                const r = await shareImage(shot.blob)
                if (r !== 'cancelled') onClose()
              })
            }
          >
            <ClipboardCopy size={20} />
            Copy
          </button>
          <button
            className={btn}
            disabled={busy}
            onClick={() =>
              act(async () => {
                const r = await shareImage(shot.blob)
                if (r === 'saved') toast('Screenshot saved to Downloads', 'success')
                if (r !== 'cancelled') onClose()
              })
            }
          >
            <Share2 size={20} />
            Save / Share
          </button>
          <button
            className={btn}
            disabled={busy}
            onClick={() => {
              onPaste(shot)
              onClose()
            }}
          >
            <FilePlus2 size={20} />
            Paste into page
          </button>
          <button className={btn} disabled={busy} onClick={() => setPickNote(true)}>
            <NotebookText size={20} />
            Add to typed note
          </button>
        </div>
        <div className="mt-3 flex justify-end">
          <GlassButton onClick={onClose}>Close</GlassButton>
        </div>
      </GlassDialog>
      <PickerDialog
        open={pickNote}
        title="Add screenshot to which note?"
        items={[...notes].sort((a, b) => b.updatedAt.localeCompare(a.updatedAt)).map((n) => ({ id: n.id, title: n.title || 'New Note', subtitle: n.body.slice(0, 60) }))}
        createLabel="New note"
        onCreate={() => void toNote(null)}
        onPick={(id) => void toNote(id)}
        onClose={() => setPickNote(false)}
        emptyText="No notes yet — make a new one."
      />
    </>
  )
}
