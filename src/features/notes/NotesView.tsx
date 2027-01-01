import { useEffect, useMemo, useState } from 'react'
import { isAndroidApp } from '../../native'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { useLiveQuery } from 'dexie-react-hooks'
import { differenceInCalendarDays, format, isThisYear } from 'date-fns'
import { ChevronLeft, Layers, LayoutGrid, NotebookText, Pin, Plus, Trash2, X } from 'lucide-react'
import { db } from '../../db/db'
import { trashNote } from '../../db/trash'
import type { Note } from '../../db/types'
import { EmptyState, GlassButton, GlassPanel, Badge, confirmDialog, toast } from '../../components/glass'
import { RichNoteEditor, type NotePatch } from './RichNoteEditor'
import { PickerDialog } from '../../components/Picker'
import { makeObject } from '../../canvas/store'
import { DEFAULT_SIZES } from '../../canvas/nodes'
import { cx, debounceMerge, newId, nowIso } from '../../lib/util'
import { useLayoutSize } from '../../lib/useMedia'

export async function createNote(partial: Partial<Note> = {}) {
  const now = nowIso()
  const n: Note = { id: newId(), title: '', body: '', tags: [], taskIds: [], boardIds: [], documentIds: [], favorite: false, createdAt: now, updatedAt: now, ...partial }
  await db.notes.add(n)
  return n
}

/** Put a note card onto a board (below existing content). */
export async function placeNoteOnBoard(noteId: string, boardId: string) {
  const objs = await db.canvasObjects.where('ownerId').equals(boardId).toArray()
  const z = objs.reduce((m, o) => Math.max(m, o.z), 0) + 1
  const y = objs.length ? objs.reduce((m, o) => Math.max(m, o.y + o.height), -Infinity) + 60 : 0
  await db.canvasObjects.add(makeObject('note', boardId, z, { x: 0, y, ...DEFAULT_SIZES.note! }, { refId: noteId }))
  const n = await db.notes.get(noteId)
  if (n && !n.boardIds.includes(boardId)) await db.notes.update(noteId, { boardIds: [...n.boardIds, boardId] })
}

export function NotesView() {
  const [params, setParams] = useSearchParams()
  const notes = useLiveQuery(() => db.notes.toArray(), []) ?? []
  const [q, setQ] = useState('')
  const [fav, setFav] = useState(false)
  const [tag, setTag] = useState<string | null>(null)
  const selectedId = params.get('note')
  const size = useLayoutSize()
  const select = (id: string | null) => {
    const p = new URLSearchParams(params)
    if (id) p.set('note', id)
    else p.delete('note')
    setParams(p, { replace: true })
  }
  const tags = useMemo(() => [...new Set(notes.flatMap((n) => n.tags))].sort(), [notes])
  const list = useMemo(() => {
    const s = q.trim().toLowerCase()
    return notes
      .filter((n) => (!fav || n.favorite) && (!tag || n.tags.includes(tag)) && (!s || (n.title + ' ' + n.body + ' ' + n.tags.join(' ')).toLowerCase().includes(s)))
      .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt))
  }, [notes, q, fav, tag])
  const selected = notes.find((n) => n.id === selectedId) ?? null
  const showList = size !== 'phone' || !selected
  const showEditor = size !== 'phone' || !!selected

  return (
    <div className="grid gap-4 md:grid-cols-[300px_1fr]">
      {showList && (
        <GlassPanel className="flex max-h-[calc(100dvh-220px)] min-h-[420px] flex-col p-3">
          <div className="mb-2 flex gap-2">
            <input className="field h-9 min-h-9 flex-1 py-1 text-[14px]" placeholder="Search notes" value={q} onChange={(e) => setQ(e.target.value)} />
            <GlassButton
              variant="primary"
              size="sm"
              iconOnly
              aria-label="New note"
              icon={<Plus size={18} />}
              onClick={async () => {
                const n = await createNote({ tags: tag ? [tag] : [] })
                select(n.id)
              }}
            />
          </div>
          <div className="no-scrollbar mb-2 flex gap-1.5 overflow-x-auto">
            <button onClick={() => setFav((f) => !f)} aria-pressed={fav} className={cx('h-7 shrink-0 rounded-full px-2.5 text-[12px] font-medium', fav ? 'bg-[var(--accent)] text-[var(--on-accent)]' : 'bg-[var(--hover)]')}>
              📌 Pinned
            </button>
            {tags.map((t) => (
              <button key={t} onClick={() => setTag(tag === t ? null : t)} aria-pressed={tag === t} className={cx('h-7 shrink-0 rounded-full px-2.5 text-[12px] font-medium', tag === t ? 'bg-[var(--accent)] text-[var(--on-accent)]' : 'bg-[var(--hover)]')}>
                #{t}
              </button>
            ))}
          </div>
          <div className="scroll-y -mx-1 flex-1 px-1">
            {!list.length && <div className="py-10 text-center text-[13px] text-[var(--text-2)]">{notes.length ? 'No matching notes' : 'No notes yet'}</div>}
            {groupNotes(list).map(([label, items]) => (
              <section key={label} data-testid="note-group">
                <h3 className="sticky top-0 z-[1] bg-[var(--glass-bg,transparent)] px-1 pt-2 pb-1 text-[12px] font-bold text-[var(--text-2)] backdrop-blur">{label}</h3>
                {items.map((n) => (
                  <button
                    key={n.id}
                    onClick={() => select(n.id)}
                    className={cx('glass-control mb-1 flex w-full flex-col items-start rounded-[12px] px-3 py-2 text-left', n.id === selectedId && 'bg-[var(--accent-soft)]')}
                  >
                    <span className="flex w-full items-center gap-1.5 text-[14px] font-semibold">
                      <span className="truncate">{n.title || (n.ink?.length ? 'Handwritten note' : 'New Note')}</span>
                    </span>
                    <span className="flex w-full gap-1.5 text-[12px] text-[var(--text-2)]">
                      <span className="shrink-0 text-[var(--text-3)]">{when(n.updatedAt)}</span>
                      <span className="truncate">{previewText(n) || 'No additional text'}</span>
                    </span>
                  </button>
                ))}
              </section>
            ))}
          </div>
        </GlassPanel>
      )}
      {showEditor &&
        (selected ? (
          <NoteEditor key={selected.id} note={selected} onClose={() => select(null)} showBack={size === 'phone'} />
        ) : (
          <GlassPanel className="hidden md:block">
            <EmptyState icon={<NotebookText size={26} />} title="Select or create a note" body={isAndroidApp ? 'Type — or tap Markup and write with your S Pen.' : 'Type like the Notes app — or tap Markup and write with your Pencil.'} />
          </GlassPanel>
        ))}
    </div>
  )
}

function NoteEditor({ note, onClose, showBack }: { note: Note; onClose: () => void; showBack: boolean }) {
  const nav = useNavigate()
  const [tagText, setTagText] = useState(note.tags.join(', '))
  const [picker, setPicker] = useState<null | 'task' | 'board' | 'document' | 'place'>(null)
  const projects = useLiveQuery(() => db.projects.toArray(), []) ?? []
  const tasks = useLiveQuery(() => db.tasks.toArray(), []) ?? []
  const boards = useLiveQuery(() => db.boards.toArray(), []) ?? []
  const docs = useLiveQuery(() => db.documents.toArray(), []) ?? []
  const save = useMemo(() => debounceMerge((patch: NotePatch) => void db.notes.update(note.id, { ...patch, updatedAt: nowIso() }), 400), [note.id])
  useEffect(() => () => save.flush(), [save])

  const link = (kind: 'task' | 'board' | 'document', id: string) => {
    const key = kind === 'task' ? 'taskIds' : kind === 'board' ? 'boardIds' : 'documentIds'
    if (!note[key].includes(id)) void db.notes.update(note.id, { [key]: [...note[key], id], updatedAt: nowIso() } as Partial<Note>)
  }
  const unlink = (key: 'taskIds' | 'boardIds' | 'documentIds', id: string) => void db.notes.update(note.id, { [key]: note[key].filter((x) => x !== id), updatedAt: nowIso() } as Partial<Note>)

  const chips = [
    ...note.taskIds.map((id) => ({ key: 'taskIds' as const, id, label: tasks.find((t) => t.id === id)?.title ?? 'Deleted task', open: () => nav('/tasks') })),
    ...note.boardIds.map((id) => ({ key: 'boardIds' as const, id, label: boards.find((b) => b.id === id)?.name ?? 'Deleted board', open: () => nav(`/board/${id}`) })),
    ...note.documentIds.map((id) => ({ key: 'documentIds' as const, id, label: docs.find((d) => d.id === id)?.title ?? 'Deleted document', open: () => nav(`/doc/${id}`) })),
  ]

  return (
    <GlassPanel className="flex min-h-[420px] flex-col p-4">
      <div className="mb-3 flex items-center gap-2">
        {showBack && <GlassButton iconOnly size="sm" aria-label="Back to notes" icon={<ChevronLeft size={20} />} onClick={onClose} />}
        <span className="min-w-0 flex-1 truncate text-[12px] text-[var(--text-3)]">{format(new Date(note.updatedAt), 'd MMMM yyyy \'at\' HH:mm')}</span>
        <GlassButton
          iconOnly
          size="sm"
          aria-label={note.favorite ? 'Unpin note' : 'Pin note'}
          active={note.favorite}
          icon={<Pin size={18} fill={note.favorite ? 'currentColor' : 'none'} />}
          onClick={() => void db.notes.update(note.id, { favorite: !note.favorite })}
        />
        <GlassButton iconOnly size="sm" aria-label="Place on a board" title="Place on a board" icon={<LayoutGrid size={18} />} onClick={() => setPicker('place')} />
        <GlassButton
          iconOnly
          size="sm"
          aria-label="Make flashcards"
          title="Make flashcards from lines like “term :: meaning”"
          icon={<Layers size={18} />}
          onClick={async () => {
            const cur = (await db.notes.get(note.id)) ?? note
            const m = await import('../cards/cards')
            const list = m.parseCards(cur.body ?? '')
            if (!list.length) return void toast('Write lines like “Atropine :: muscarinic antagonist” in the note, then make flashcards')
            const n = await m.addCards(cur.title || 'Note cards', list)
            toast(n ? `${n} flashcard${n === 1 ? '' : 's'} in “${cur.title || 'Note cards'}” · study them on Today` : 'These cards are already in the deck')
          }}
        />
        <GlassButton
          iconOnly
          size="sm"
          aria-label="Delete note"
          icon={<Trash2 size={18} className="text-[var(--danger)]" />}
          onClick={async () => {
            if (await confirmDialog({ title: 'Delete this note?', body: 'You can restore it from the Recycle Bin for 30 days.', confirmLabel: 'Delete', danger: true })) {
              save.cancel()
              await trashNote((await db.notes.get(note.id)) ?? note)
              onClose()
            }
          }}
        />
      </div>
      <div className="mb-3 flex flex-wrap items-center gap-2">
        <select
          className="field h-8 min-h-8 py-0 text-[13px]"
          value={note.projectId ?? ''}
          onChange={(e) => void db.notes.update(note.id, { projectId: e.target.value || undefined, updatedAt: nowIso() })}
          aria-label="Project"
        >
          <option value="">No project</option>
          {projects.map((p) => (
            <option key={p.id} value={p.id}>
              {p.icon} {p.name}
            </option>
          ))}
        </select>
        <input
          className="field h-8 min-h-8 min-w-40 flex-1 py-0 text-[13px]"
          placeholder="Tags, comma separated"
          value={tagText}
          onChange={(e) => setTagText(e.target.value)}
          onBlur={() =>
            void db.notes.update(note.id, {
              tags: [
                ...new Set(
                  tagText
                    .split(',')
                    .map((t) => t.trim().replace(/^#/, ''))
                    .filter(Boolean),
                ),
              ],
              updatedAt: nowIso(),
            })
          }
          aria-label="Tags"
        />
      </div>
      <RichNoteEditor note={note} onChange={save} />
      <div className="mt-4 flex flex-wrap items-center gap-2">
        <span className="text-[12px] font-semibold text-[var(--text-2)]">Links</span>
        {chips.map((c) => (
          <span key={c.key + c.id} className="flex items-center gap-1 rounded-full bg-[var(--hover)] py-0.5 pr-1 pl-2.5 text-[12px]">
            <button onClick={c.open} className="max-w-48 truncate hover:underline">
              {c.label}
            </button>
            <button aria-label="Remove link" onClick={() => unlink(c.key, c.id)} className="rounded-full p-0.5 hover:bg-[var(--pressed)]">
              <X size={12} />
            </button>
          </span>
        ))}
        <GlassButton size="sm" variant="ghost" onClick={() => setPicker('task')}>
          + Task
        </GlassButton>
        <GlassButton size="sm" variant="ghost" onClick={() => setPicker('board')}>
          + Board
        </GlassButton>
        <GlassButton size="sm" variant="ghost" onClick={() => setPicker('document')}>
          + Document
        </GlassButton>
        {note.tags.map((t) => (
          <Badge key={t}>#{t}</Badge>
        ))}
      </div>
      <PickerDialog
        open={!!picker}
        title={picker === 'place' ? 'Place note on which board?' : `Link a ${picker}`}
        items={
          picker === 'task'
            ? tasks.map((t) => ({ id: t.id, title: t.title, subtitle: t.status }))
            : picker === 'document'
              ? docs.map((d) => ({ id: d.id, title: d.title }))
              : boards.map((b) => ({ id: b.id, title: b.name }))
        }
        onClose={() => setPicker(null)}
        onPick={async (id) => {
          const p = picker
          setPicker(null)
          if (p === 'place') {
            await placeNoteOnBoard(note.id, id)
            toast('Note placed on the board', 'success', { action: { label: 'Open', run: () => nav(`/board/${id}`) } })
          } else if (p) link(p, id)
        }}
      />
    </GlassPanel>
  )
}

/** Apple Notes-style sections: Pinned, Today, Yesterday, Previous 7 Days, Previous 30 Days, then months */
function groupNotes(list: Note[]): Array<[string, Note[]]> {
  const groups = new Map<string, Note[]>()
  const add = (k: string, n: Note) => (groups.get(k) ?? groups.set(k, []).get(k)!).push(n)
  const now = new Date()
  for (const n of list) {
    if (n.favorite) {
      add('Pinned', n)
      continue
    }
    const d = new Date(n.updatedAt)
    const days = differenceInCalendarDays(now, d)
    add(days <= 0 ? 'Today' : days === 1 ? 'Yesterday' : days <= 7 ? 'Previous 7 Days' : days <= 30 ? 'Previous 30 Days' : format(d, isThisYear(d) ? 'MMMM' : 'MMMM yyyy'), n)
  }
  return [...groups.entries()].sort(([a], [b]) => (a === 'Pinned' ? -1 : b === 'Pinned' ? 1 : 0))
}

function when(iso: string) {
  const d = new Date(iso)
  const days = differenceInCalendarDays(new Date(), d)
  return days <= 0 ? format(d, 'HH:mm') : days < 7 ? format(d, 'EEEE') : format(d, 'd/M/yy')
}

function previewText(n: Note) {
  return n.body.replace(/[#*_`>]/g, '').replace(/\s+/g, ' ').trim().slice(0, 120)
}
