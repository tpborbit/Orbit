/* Recycle Bin: deleted notebooks, PDFs, folders, typed notes, boards and recordings, kept for 30 days. */
import { useLiveQuery } from 'dexie-react-hooks'
import { formatDistanceToNow } from 'date-fns'
import { FileText, Folder, LayoutGrid, Mic, NotebookPen, NotebookText, RotateCcw, Signature, Trash2 } from 'lucide-react'
import { db } from '../db/db'
import type { TrashItem } from '../db/types'
import { TRASH_DAYS, daysLeft, emptyTrash, purgeTrash, restoreTrash } from '../db/trash'
import { Page, PageHeader } from '../components/Page'
import { EmptyState, GlassButton, GlassPanel, confirmDialog, toast } from '../components/glass'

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
    <Page>
      <PageHeader
        title="Recycle Bin"
        subtitle={`Deleted items stay here for ${TRASH_DAYS} days, then are removed for good.`}
        actions={
          items.length > 0 && (
            <GlassButton
              variant="glass"
              className="text-[var(--danger)]"
              icon={<Trash2 size={16} />}
              data-testid="trash-empty"
              onClick={async () => {
                if (!(await confirmDialog({ title: 'Empty the Recycle Bin?', body: `${items.length} item${items.length === 1 ? '' : 's'} will be deleted for good on all your devices. This can’t be undone.`, confirmLabel: 'Empty Bin', danger: true }))) return
                await emptyTrash()
                toast('Recycle Bin emptied')
              }}
            >
              Empty Bin
            </GlassButton>
          )
        }
      />
      {items.length === 0 ? (
        <EmptyState icon={<Trash2 size={30} />} title="The Recycle Bin is empty" body="Notebooks, PDFs, folders, notes and boards you delete appear here for 30 days." />
      ) : (
        <GlassPanel>
          <ul className="divide-y divide-[var(--separator)]" data-testid="trash-list">
            {items.map((t) => {
              const left = daysLeft(t)
              return (
                <li key={t.id} className="flex flex-wrap items-center gap-3 px-4 py-3" data-testid="trash-item">
                  <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-[10px] bg-[var(--hover)] text-[var(--text-2)]">{icon(t)}</span>
                  <div className="min-w-0 flex-1">
                    <div className="truncate text-[15px] font-medium">{t.name}</div>
                    <div className="text-[12px] text-[var(--text-2)]">
                      {detail(t)} · deleted {formatDistanceToNow(new Date(t.deletedAt), { addSuffix: true })} ·{' '}
                      <span className={left <= 3 ? 'text-[var(--danger)]' : ''}>{left <= 1 ? 'removed within a day' : `${left} days left`}</span>
                    </div>
                  </div>
                  <div className="flex gap-1.5">
                    <GlassButton
                      size="sm"
                      variant="glass"
                      icon={<RotateCcw size={15} />}
                      aria-label={`Restore ${t.name}`}
                      onClick={async () => {
                        await restoreTrash(t)
                        toast(`“${t.name}” restored`)
                      }}
                    >
                      Restore
                    </GlassButton>
                    <GlassButton
                      size="sm"
                      variant="ghost"
                      className="text-[var(--danger)]"
                      aria-label={`Delete ${t.name} for good`}
                      onClick={async () => {
                        if (!(await confirmDialog({ title: `Delete “${t.name}” for good?`, body: 'It will be removed from all your devices. This can’t be undone.', confirmLabel: 'Delete', danger: true }))) return
                        await purgeTrash(t)
                        toast('Deleted for good')
                      }}
                    >
                      Delete
                    </GlassButton>
                  </div>
                </li>
              )
            })}
          </ul>
        </GlassPanel>
      )}
    </Page>
  )
}
