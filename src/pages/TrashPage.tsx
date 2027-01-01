/* Recycle Bin: deleted notebooks, PDFs, folders, typed notes, boards and recordings, kept for 30 days. */
import { useLiveQuery } from 'dexie-react-hooks'
import { FileText, Folder, LayoutGrid, Mic, NotebookPen, NotebookText, RotateCcw, Signature, Trash2 } from 'lucide-react'
import { db } from '../db/db'
import type { TrashItem } from '../db/types'
import { TRASH_DAYS, daysLeft, emptyTrash, purgeTrash, restoreTrash } from '../db/trash'
import { PaperButton, PaperCard, PaperEmpty, PaperHeader, PaperPage } from '../app/paper'
import { confirmDialog, toast } from '../components/glass'

const KIND: Record<TrashItem['kind'], string> = { document: 'Document', folder: 'Folder', note: 'Note', board: 'Board', recording: 'Recording', handwriting: 'My handwriting' }

function icon(t: TrashItem) {
  if (t.kind === 'folder') return <Folder size={20} />
  if (t.kind === 'note') return <NotebookText size={20} />
  if (t.kind === 'board') return <LayoutGrid size={20} />
  if (t.kind === 'recording') return <Mic size={20} />
  if (t.kind === 'handwriting') return <Signature size={20} />
  return t.payload.document?.kind === 'pdf' ? <FileText size={20} /> : <NotebookPen size={20} />
}

function detail(t: TrashItem) {
  if (t.kind === 'folder') {
    const n = t.payload.documents?.length ?? 0
    return `Folder · ${n} document${n === 1 ? '' : 's'}`
  }
  if (t.kind === 'document') return t.payload.document?.kind === 'pdf' ? 'PDF' : 'Notebook'
  return KIND[t.kind]
}

export function TrashPage() {
  const items = useLiveQuery(() => db.trash.orderBy('deletedAt').reverse().toArray(), []) ?? []

  return (
    <PaperPage>
      <PaperHeader
        title="Recycle Bin"
        eyebrow={`Removed for good after ${TRASH_DAYS} days`}
        actions={
          items.length > 0 && (
            <PaperButton
              icon={<Trash2 size={16} />}
              data-testid="trash-empty"
              onClick={async () => {
                if (!(await confirmDialog({ title: 'Empty the Recycle Bin?', body: 'Everything in it is removed for good.', confirmLabel: 'Empty', danger: true }))) return
                await emptyTrash()
                toast('Recycle Bin emptied')
              }}
            >
              Empty bin
            </PaperButton>
          )
        }
      />
      {items.length === 0 ? (
        <PaperEmpty icon={<Trash2 size={30} />} title="The Recycle Bin is empty" body="Notebooks, PDFs, folders, notes and boards you delete wait here for 30 days." />
      ) : (
        <PaperCard>
          <ul className="divide-y divide-[var(--separator)]" data-testid="trash-list">
            {items.map((t) => {
              const left = daysLeft(t)
              return (
                <li key={t.id} className="flex items-center gap-2.5 py-2.5 first:pt-0 last:pb-0" data-testid="trash-item">
                  <span className="shrink-0 text-[var(--text-2)]">{icon(t)}</span>
                  <div className="min-w-0 flex-1">
                    <div className="line-clamp-2 text-[15px] font-medium break-words">{t.name}</div>
                    <div className={left < 5 ? 'text-[12px] text-[var(--danger)]' : 'text-[12px] text-[var(--text-2)]'}>
                      {detail(t)} · {left} day{left === 1 ? '' : 's'} left
                    </div>
                  </div>
                  {/* only the symbols in a narrow window, so the name keeps its room */}
                  <PaperButton
                    icon={<RotateCcw size={16} />}
                    aria-label={`Restore ${t.name}`}
                    onClick={async () => {
                      await restoreTrash(t)
                      toast(`“${t.name}” restored`)
                    }}
                  >
                    <span className="hidden min-[520px]:inline">Restore</span>
                  </PaperButton>
                  <PaperButton
                    variant="danger"
                    icon={<Trash2 size={16} />}
                    aria-label={`Delete ${t.name} for good`}
                    onClick={async () => {
                      if (!(await confirmDialog({ title: `Delete “${t.name}” for good?`, body: 'This can’t be undone.', confirmLabel: 'Delete', danger: true }))) return
                      await purgeTrash(t)
                      toast('Deleted for good')
                    }}
                  >
                    <span className="hidden min-[520px]:inline">Delete</span>
                  </PaperButton>
                </li>
              )
            })}
          </ul>
        </PaperCard>
      )}
    </PaperPage>
  )
}
