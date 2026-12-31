/* Import flashcards (design page 3): the four ways in, then a preview of the file (Anki or text) before importing. */
import { useEffect, useState } from 'react'
import { create } from 'zustand'
import { useLiveQuery } from 'dexie-react-hooks'
import { db } from '../../db/db'
import { GlassButton, GlassDialog, toast } from '../../components/glass'
import { GlassSwitch } from '../../components/glass/Switch'
import { pickFile } from '../../lib/files'
import type { CardsPreview } from './importFile'
import { StudyDialog } from './Study'

export const useCardsImport = create<{ open: boolean; file: File | null; show: (file?: File) => void; close: () => void }>((set) => ({
  open: false,
  file: null,
  show: (file) => set({ open: true, file: file ?? null }),
  close: () => set({ open: false, file: null }),
}))

const ACCEPT = '.apkg,.colpkg,.txt,.csv,.tsv,.pdf,.zip,text/plain,text/csv'

export function CardsImportDialog() {
  const { open, file, close } = useCardsImport()
  const [preview, setPreview] = useState<CardsPreview | null>(null)
  const [busy, setBusy] = useState(false)
  const [progress, setProgress] = useState<[number, number] | null>(null)
  const [keep, setKeep] = useState(true)
  const [into, setInto] = useState('')
  const [paste, setPaste] = useState(false)
  const [text, setText] = useState('')
  const [picking, setPicking] = useState(false)
  const [made, setMade] = useState<{ text: string; deck: string } | null>(null)
  const [learn, setLearn] = useState('')
  const books = useLiveQuery(async () => (await db.documents.toArray()).filter((d) => !d.locked).sort((a, b) => b.updatedAt.localeCompare(a.updatedAt)), [], [])
  const decks = useLiveQuery(async () => [...new Set((await db.cards.toArray()).map((c) => c.deck))].sort(), [], [] as string[])

  const look = async (f: File) => {
    setBusy(true)
    const p = await import('./importFile').then((m) => m.previewCardsFile(f))
    setBusy(false)
    setPreview(p)
    setInto('')
    setKeep(true)
  }
  useEffect(() => {
    if (open && file) void look(file)
    if (!open) {
      setPreview(null)
      setProgress(null)
      setPaste(false)
      setText('')
      setPicking(false)
      setMade(null)
    }
  }, [open, file])

  const choose = async () => {
    const [f] = await pickFile(ACCEPT)
    if (f) await look(f)
  }
  const doImport = async () => {
    if (!preview) return
    setBusy(true)
    try {
      const r = await import('./importFile').then((m) => m.confirmCardsImport(preview.importId, { keepProgress: keep, into }, (d, t) => setProgress([d, t])))
      setPreview(null)
      setMade({ text: `Imported ${r.added} card${r.added === 1 ? '' : 's'}${r.decks.length > 1 ? ` into ${r.decks.length} decks` : ` into “${r.decks[0]}”`}`, deck: r.decks.length > 1 ? '*' : r.decks[0] })
    } catch (e) {
      toast(e instanceof Error ? e.message : String(e), 'error')
    } finally {
      setBusy(false)
      setProgress(null)
    }
  }
  const makeFromText = async () => {
    const r = await import('./importFile').then((m) => m.makeDeckFromLines(text))
    if (!r.added) return toast('Write each card as “front :: back”', 'error')
    toast(`“${r.deck}”: ${r.added} card${r.added === 1 ? '' : 's'}`, 'success')
    close()
  }
  const fromHighlights = async (docId: string) => {
    setBusy(true)
    const r = await import('./fromHighlights').then((m) => m.cardsFromHighlights(docId)).catch(() => null)
    setBusy(false)
    if (r?.added) {
      setPicking(false)
      return setMade({ text: `Added ${r.added} card${r.added === 1 ? '' : 's'} to “${r.deck}”`, deck: r.deck })
    }
    toast(!r ? 'Couldn’t read that notebook' : r.found ? 'Those highlights are cards already' : 'No highlighted words in that notebook yet', 'info')
  }

  const opt = (icon: string, title: string, sub: string, act: () => void, id: string) => (
    <button key={id} data-testid={id} onClick={act} className="flex w-full items-center gap-3 border-b border-[var(--separator)] px-1 py-3 text-left last:border-0 hover:bg-[var(--hover)]">
      <span className="flex h-9 w-9 flex-none items-center justify-center rounded-[10px] bg-[var(--hover)] text-[17px]">{icon}</span>
      <span>
        <span className="block text-[15px] font-medium">{title}</span>
        <span className="block text-[12px] text-[var(--text-2)]">{sub}</span>
      </span>
    </button>
  )

  if (learn) return <StudyDialog deck={learn} onClose={() => setLearn('')} />
  return (
    <GlassDialog
      open={open}
      onClose={busy ? () => {} : close}
      title={preview ? preview.name : paste ? 'Paste cards' : 'Import flashcards'}
      width={460}
      footer={
        preview && !preview.error ? (
          <GlassButton variant="primary" onClick={doImport} disabled={busy} data-testid="cards-import-confirm">
            {progress ? `Importing ${progress[0]} of ${progress[1]}…` : `Import ${preview.total} card${preview.total === 1 ? '' : 's'}`}
          </GlassButton>
        ) : paste ? (
          <GlassButton variant="primary" onClick={makeFromText} disabled={!text.trim()}>
            Make deck
          </GlassButton>
        ) : undefined
      }
    >
      {busy && !preview && <div className="py-6 text-center text-[14px] text-[var(--text-2)]">Reading the file…</div>}
      {made && (
        <div className="flex flex-col items-center gap-3 py-4 text-center" data-testid="cards-imported">
          <div className="text-[16px] font-semibold">{made.text}</div>
          <GlassButton
            variant="primary"
            onClick={() => {
              setLearn(made.deck)
              close()
            }}
          >
            Start learning
          </GlassButton>
          <GlassButton onClick={close}>Done</GlassButton>
        </div>
      )}
      {picking && !made && (
        <div className="max-h-[55vh] overflow-y-auto" data-testid="cards-import-books">
          {books.map((d) => (
            <button key={d.id} onClick={() => void fromHighlights(d.id)} disabled={busy} className="block min-h-12 w-full border-b border-[var(--separator)] px-1 py-3 text-left text-[15px]">
              {d.title || 'Untitled'}
            </button>
          ))}
          {!books.length && <div className="py-4 text-[14px] text-[var(--text-2)]">No notebooks yet.</div>}
        </div>
      )}
      {!busy && !preview && !paste && !picking && !made && (
        <div data-testid="cards-import-options">
          {opt('🗂', 'Anki deck', '.apkg or .colpkg: AnkiWeb shared decks, Anki on a computer, AnkiMobile', choose, 'cards-import-anki')}
          {opt('📄', 'Text or spreadsheet', '.txt / .csv / .tsv: front and back separated by a tab, comma or “::” (Quizlet too)', choose, 'cards-import-text')}
          {opt('🗜', 'PDF or zip', 'a PDF with a table of words and meanings, or a zip of decks and PDFs', choose, 'cards-import-pdf')}
          {opt('🖍', 'From a notebook’s highlights', 'highlighted words become fill-in-the-blank cards', () => setPicking(true), 'cards-import-highlights')}
          {opt('📋', 'Paste', 'one card per line: “Atropine :: muscarinic antagonist”', () => setPaste(true), 'cards-import-paste')}
        </div>
      )}
      {paste && !preview && (
        <textarea
          autoFocus
          value={text}
          onChange={(e) => setText(e.target.value)}
          rows={7}
          placeholder={'Atropine :: muscarinic antagonist\nPilocarpine :: muscarinic agonist'}
          className="w-full rounded-[12px] bg-[var(--hover)] p-3 text-[14px] outline-none"
        />
      )}
      {preview?.error && (
        <div className="space-y-3">
          <div className="text-[14px] text-[var(--danger,#d33)]">{preview.error}</div>
          <GlassButton onClick={choose}>Choose another file</GlassButton>
        </div>
      )}
      {preview && !preview.error && (
        <div className="space-y-3" data-testid="cards-import-preview">
          <div className="text-[12px] text-[var(--text-2)]">
            {preview.total} card{preview.total === 1 ? '' : 's'}
            {preview.decks.length > 1 ? ` · ${preview.decks.length} decks inside` : ''}
            {preview.pictures ? ` · ${preview.pictures} picture${preview.pictures === 1 ? '' : 's'}` : ''}
            {preview.sounds ? ` · ${preview.sounds} sound${preview.sounds === 1 ? '' : 's'}` : ''}
            {preview.separator ? ` · separated by ${preview.separator}` : ''}
          </div>
          <div className="overflow-hidden rounded-[10px] border border-[var(--separator)] text-[12.5px]">
            {preview.rows.map(([f, b], i) => (
              <div key={i} className="flex gap-3 border-b border-[var(--separator)] px-3 py-1.5 last:border-0">
                <span className="w-[45%] font-semibold">{f}</span>
                <span className="flex-1 text-[var(--text-2)]">{b}</span>
              </div>
            ))}
          </div>
          {preview.kind === 'anki' && (
            <label className="flex items-center justify-between text-[14px]">
              <span>Keep Anki’s review progress</span>
              <GlassSwitch checked={keep} onChange={setKeep} label="Keep Anki’s review progress" />
            </label>
          )}
          <label className="flex items-center justify-between text-[14px]">
            <span>Into deck</span>
            <select value={into} onChange={(e) => setInto(e.target.value)} className="max-w-[60%] rounded-[8px] bg-[var(--hover)] px-2 py-1 text-[13px]" data-testid="cards-import-into">
              <option value="">{preview.decks.length > 1 ? 'The decks in the file' : `New “${preview.decks[0]?.name ?? 'deck'}”`}</option>
              {decks.map((d) => (
                <option key={d} value={d}>
                  {d}
                </option>
              ))}
            </select>
          </label>
        </div>
      )}
    </GlassDialog>
  )
}
