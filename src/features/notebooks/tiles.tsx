/* The library's tiles, as on the iPad (ShellNotebooks.swift): a notebook's first page with its name and ⌄, a
 * soft folder in its colour, and the "Continue where you left off" strip. */
import { useRef } from 'react'
import { BookText, Check, ChevronDown, FileText, Lock, SquarePen, Star } from 'lucide-react'
import { format, isSameYear, isToday, isYesterday } from 'date-fns'
import type { DocFolder, OrbitDocument } from '../../db/types'
import { PageThumb } from '../../pdf/PageThumb'
import { useHold } from '../../app/paper'
import { consumeDragClick, startDocDrag, useDocDrag } from '../folders/docDrag'
import { IconView } from '../icons/customIcons'
import { cx } from '../../lib/util'

export const FOLDER_COLOURS: Array<[string, string]> = [
  ['#5b7fae', 'Blue-grey'],
  ['#ff6b6b', 'Red'],
  ['#ff9f0a', 'Orange'],
  ['#ffd60a', 'Yellow'],
  ['#34c759', 'Green'],
  ['#30b0c7', 'Teal'],
  ['#0a84ff', 'Blue'],
  ['#5e5ce6', 'Indigo'],
  ['#af52de', 'Purple'],
  ['#8e8e93', 'Grey'],
]

export function updatedWhen(iso: string): string {
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return ''
  if (isToday(d)) return 'Today'
  if (isYesterday(d)) return 'Yesterday'
  return format(d, isSameYear(d, new Date()) ? 'd MMM' : 'd MMM yyyy')
}

export const pageOf = (d: OrbitDocument) => Math.max(0, d.pages.findIndex((p) => p.id === d.lastPageId)) + 1

/** a locked notebook shows no page and no writing */
export function Cover({ doc, className }: { doc: OrbitDocument; className?: string }) {
  const first = doc.pages[0]
  const box = cx('overflow-hidden rounded-[6px] border border-[var(--separator)] shadow-[0_4px_14px_rgba(0,0,0,0.10)]', className)
  if (doc.locked)
    return (
      <div className={cx(box, 'flex aspect-[3/4] h-full items-center justify-center bg-[#4d5766] text-white')}>
        <Lock size={28} />
      </div>
    )
  if (doc.cover)
    return (
      <div className={cx(box, 'flex aspect-[3/4] h-full items-center justify-center bg-[var(--hover)]')} data-testid="doc-cover">
        <IconView choice={doc.cover} size={doc.cover.kind === 'image' ? '100%' : '48%'} fit="cover" />
      </div>
    )
  if (!first) return <div className={cx(box, 'aspect-[3/4] h-full bg-white')} />
  return <PageThumb doc={doc} page={first} className={cx(box, 'max-h-full max-w-full', first.width / Math.max(1, first.height) >= 3 / 4 ? 'w-full' : 'h-full')} />
}

export function DocTile({
  doc,
  folder,
  selecting,
  picked,
  onOpen,
  onMenu,
  onDrop,
  dragLabel,
}: {
  doc: OrbitDocument
  folder?: DocFolder
  selecting: boolean
  picked: boolean
  onOpen: (cover: HTMLElement | null) => void
  onMenu: (el: HTMLElement) => void
  onDrop: (folderId: string) => void
  /** in Select mode, what a picked card carries when dragged (all the picked ones) */
  dragLabel?: string
}) {
  const cover = useRef<HTMLDivElement>(null)
  const card = useRef<HTMLDivElement>(null)
  return (
    <div ref={card} className="min-w-0" data-doc-card data-doc-title={doc.title}>
      <button
        type="button"
        // hold, then drag onto a folder; hold and let go: its menu (also the S Pen's button)
        onPointerDown={(e) => {
          if (e.button === 2 || (selecting && !picked)) return
          startDocDrag(e, dragLabel ?? doc.title, onDrop, undefined, selecting ? undefined : () => onMenu(card.current!))
        }}
        onContextMenu={(e) => {
          e.preventDefault()
          if ((e.nativeEvent as PointerEvent).pointerType !== 'touch' && !selecting) onMenu(card.current!)
        }}
        onClick={() => {
          if (!consumeDragClick()) onOpen(cover.current)
        }}
        className="relative block w-full select-none [-webkit-touch-callout:none]"
        data-testid="doc-card"
        aria-label={selecting ? `Select ${doc.title}` : `Open ${doc.title}`}
        aria-pressed={selecting ? picked : undefined}
      >
        <div ref={cover} data-doc-cover-of={doc.id} className={cx('flex aspect-[3/4] items-end justify-center', selecting && !picked && 'opacity-75')}>
          <Cover doc={doc} />
        </div>
        {doc.favorite && <Star size={16} fill="#ffcc00" color="#ffb800" className="absolute top-1.5 right-1.5" aria-label="Favourite" />}
        {selecting && (
          <span className={cx('absolute bottom-1.5 left-1.5 flex h-6 w-6 items-center justify-center rounded-full border-2 shadow', picked ? 'border-[var(--accent)] bg-[var(--accent)] text-[var(--on-accent)]' : 'border-white bg-black/25')}>
            {picked && <Check size={14} strokeWidth={3} />}
          </span>
        )}
      </button>
      <div className="mt-1 flex items-center">
        <span className="min-w-0 truncate text-[14px] font-semibold">{doc.title}</span>
        {!selecting && (
          <button type="button" className="-my-2 flex h-11 w-9 shrink-0 items-center justify-center text-[var(--accent)]" aria-label={`${doc.title} options`} onClick={(e) => onMenu(e.currentTarget)}>
            <ChevronDown size={15} strokeWidth={2.6} />
          </button>
        )}
      </div>
      <div className="truncate text-[12px] text-[var(--text-2)]">
        {folder ? `${folder.name} · ` : ''}
        {updatedWhen(doc.updatedAt)}
      </div>
    </div>
  )
}

export function FolderShape({ colour, icon }: { colour: string; icon?: DocFolder['icon'] }) {
  const back = `color-mix(in srgb, ${colour} 62%, #9a9a9a)`
  const front = `color-mix(in srgb, ${colour} 50%, #f2f2f2)`
  return (
    <div className="relative aspect-[1.28] w-full">
      <svg viewBox="0 0 160 125" preserveAspectRatio="none" className="absolute inset-0 h-full w-full" aria-hidden>
        <path d="M4 16 Q4 6 14 6 H56 Q62 6 66 12 L71 19 H146 Q156 19 156 29 V111 Q156 121 146 121 H14 Q4 121 4 111 Z" style={{ fill: back }} />
        <path d="M4 42 Q4 32 14 32 H146 Q156 32 156 42 V111 Q156 121 146 121 H14 Q4 121 4 111 Z" style={{ fill: front }} />
      </svg>
      {icon && (
        <div className="absolute inset-x-0 top-[24%] bottom-0 flex items-center justify-center" data-testid="folder-icon">
          <IconView choice={icon} size="42%" fit="cover" />
        </div>
      )}
    </div>
  )
}

export function FolderTile({
  folder,
  counts,
  selecting,
  picked,
  onOpen,
  onMenu,
  onDrop,
}: {
  folder: DocFolder
  counts: string
  selecting: boolean
  picked: boolean
  onOpen: () => void
  onMenu: (el: HTMLElement) => void
  onDrop: (folderId: string) => void
}) {
  const card = useRef<HTMLDivElement>(null)
  const over = useDocDrag((x) => x.active && x.over === folder.id)
  return (
    <div ref={card} className={cx('relative min-w-0 rounded-[12px]', over && 'scale-[1.04] ring-2 ring-[var(--accent)]')} data-testid="folder-card" data-drop-folder={folder.id}>
      <button
        type="button"
        onPointerDown={(e) => {
          if (e.button === 2 || selecting) return
          startDocDrag(e, folder.name, onDrop, undefined, () => onMenu(card.current!))
        }}
        onContextMenu={(e) => {
          e.preventDefault()
          if ((e.nativeEvent as PointerEvent).pointerType !== 'touch' && !selecting) onMenu(card.current!)
        }}
        onClick={() => {
          if (!consumeDragClick()) onOpen()
        }}
        className="block w-full select-none [-webkit-touch-callout:none]"
        aria-label={selecting ? `Select folder ${folder.name}` : `Open folder ${folder.name}`}
        aria-pressed={selecting ? picked : undefined}
      >
        <FolderShape colour={folder.color || FOLDER_COLOURS[0][0]} icon={folder.icon} />
      </button>
      {selecting && (
        <span className={cx('pointer-events-none absolute top-[58%] left-2 flex h-6 w-6 items-center justify-center rounded-full border-2 shadow', picked ? 'border-[var(--accent)] bg-[var(--accent)] text-[var(--on-accent)]' : 'border-white bg-black/25')}>
          {picked && <Check size={14} strokeWidth={3} />}
        </span>
      )}
      <div className="mt-1 flex items-center justify-center">
        <span className="min-w-0 truncate text-[14px] font-semibold">{folder.name}</span>
        {!selecting && (
          <button type="button" className="-my-2 flex h-11 w-9 shrink-0 items-center justify-center text-[var(--accent)]" aria-label={`${folder.name} options`} onClick={(e) => onMenu(e.currentTarget)}>
            <ChevronDown size={15} strokeWidth={2.6} />
          </button>
        )}
      </div>
      <div className="truncate text-center text-[12px] text-[var(--text-2)]">{counts}</div>
    </div>
  )
}

/** Today canvas, and the notebooks to continue (the page you were on) */
export function Recent({ docs, onToday, onOpen, onMenu }: { docs: OrbitDocument[]; onToday: () => void; onOpen: (d: OrbitDocument) => void; onMenu: (d: OrbitDocument, el: HTMLElement) => void }) {
  return (
    <div className="no-scrollbar flex gap-3 overflow-x-auto pb-1" data-testid="continue-strip">
      <button type="button" onClick={onToday} className="flex w-[230px] flex-none items-center gap-3 rounded-[14px] border-[1.5px] border-[color-mix(in_srgb,var(--accent)_60%,transparent)] p-2.5 text-left" data-testid="today-canvas">
        <span className="flex h-[70px] w-[52px] flex-none items-center justify-center rounded-[6px] bg-[var(--accent-soft)] text-[var(--accent-text)]">
          <SquarePen size={22} />
        </span>
        <span className="min-w-0">
          <span className="block text-[15px] font-semibold">Today canvas</span>
          <span className="block text-[12px] text-[var(--text-2)]">Infinite notes · {format(new Date(), 'EEE d MMM')}</span>
        </span>
      </button>
      {docs.map((d) => (
        <RecentCard key={d.id} doc={d} onOpen={() => onOpen(d)} onMenu={(el) => onMenu(d, el)} />
      ))}
    </div>
  )
}

function RecentCard({ doc, onOpen, onMenu }: { doc: OrbitDocument; onOpen: () => void; onMenu: (el: HTMLElement) => void }) {
  const hold = useHold((p) => onMenu(p.el))
  const page = pageOf(doc)
  return (
    <button type="button" {...hold} onClick={onOpen} className="pp-recent flex w-[230px] flex-none items-center gap-3 rounded-[14px] bg-[var(--hover)] p-2.5 text-left select-none [-webkit-touch-callout:none]" data-testid="recent-card">
      <span className="flex h-[70px] w-[52px] flex-none items-center justify-center overflow-hidden">
        {doc.locked || doc.cover || doc.pages[0] ? <Cover doc={doc} /> : doc.kind === 'pdf' ? <FileText /> : <BookText />}
      </span>
      <span className="min-w-0 flex-1">
        <span className="line-clamp-2 text-[14px] font-semibold">{doc.title}</span>
        <span className="block text-[12px] text-[var(--text-2)]">
          Page {page} of {doc.pages.length}
        </span>
        <span className="mt-1 block h-1 overflow-hidden rounded-full bg-[var(--separator)]">
          <span className="block h-full rounded-full bg-[var(--accent)]" style={{ width: `${(page / Math.max(1, doc.pages.length)) * 100}%` }} />
        </span>
      </span>
    </button>
  )
}
