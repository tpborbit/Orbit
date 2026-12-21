import { useEffect, useRef, useState } from 'react'
import { ArrowDown, ArrowUp, Brain, Flag, CheckSquare, LayoutGrid, ClipboardPaste, Download, Ellipsis, FilePlus2, Files, Layers, ListTodo, Trash2 } from 'lucide-react'
import { LinkToTaskDialog } from '../features/tasks/LinkToTask'
import { OpenDocsList } from '../features/docs/OpenDocsList'
import { useOpenDocs } from '../features/docs/openDocs'
import type { OrbitDocument } from '../db/types'
import { GlassButton, GlassPanel, GlassPopover } from '../components/glass'
import { cx } from '../lib/util'
import { toast } from '../components/glass/toast'
import { PageThumb } from './PageThumb'
import { PageGrid } from './PageGrid'

const HOLD_MS = 350

/** the side panel's tab survives switching documents (the panel is rebuilt for each one) */
let lastTab: 'pages' | 'open' = 'pages'

interface Props {
  doc: OrbitDocument
  current: number
  onGo: (i: number) => void
  onAdd: () => void
  onMove: (from: number, to: number) => void
  onCopy: (i: number) => void
  /** null when there is nothing to paste */
  onPaste: ((i: number) => void) | null
  onRemove: (i: number) => void
  /** several pages at once (page ids) */
  onCopyMany: (ids: string[]) => void
  onRemoveMany: (ids: string[]) => Promise<boolean>
  onExportMany: (ids: string[]) => void
  /** flag / unflag pages (page ids) */
  onFlag: (ids: string[], flagged: boolean) => void
}

/**
 * Page thumbnails. Tap to go to a page; press and hold, then drag to reorder
 * (the list scrolls while you drag near its edges). Page actions live in one ••• menu
 * so they never spill over the next thumbnail.
 */
export function PageSidebar({ doc, current, onGo, onAdd, onMove, onCopy, onPaste, onRemove, onCopyMany, onRemoveMany, onExportMany, onFlag }: Props) {
  const [tab, setTabState] = useState<'pages' | 'open'>(lastTab)
  const setTab = (t: 'pages' | 'open') => {
    lastTab = t
    setTabState(t)
  }
  const [grid, setGrid] = useState(false)
  const openCount = useOpenDocs((s) => s.ids.length)
  const [selecting, setSelecting] = useState(false)
  const [picked, setPicked] = useState<string[]>([])
  const [linking, setLinking] = useState(false)
  const toggle = (id: string) => setPicked((p) => (p.includes(id) ? p.filter((x) => x !== id) : [...p, id]))
  const endSelect = () => {
    setSelecting(false)
    setPicked([])
  }
  // keep the picked list in page order
  const pickedInOrder = doc.pages.filter((p) => picked.includes(p.id)).map((p) => p.id)
  const listRef = useRef<HTMLDivElement>(null)
  const items = useRef<Array<HTMLDivElement | null>>([])
  const hold = useRef<{ timer: ReturnType<typeof setTimeout>; id: number; sx: number; sy: number; i: number; el: HTMLElement } | null>(null)
  const [drag, setDrag] = useState<{ from: number; slot: number; x: number; y: number; w: number; grabDy: number } | null>(null)
  const dragRef = useRef(drag)
  dragRef.current = drag
  const pointerY = useRef(0)
  const suppressClick = useRef(false)
  const [menuFor, setMenuFor] = useState<number | null>(null)
  const menuBtn = useRef<HTMLButtonElement>(null)

  // keep the current page's thumbnail in view: centred when the panel opens, nudged into view as you turn pages
  const firstScroll = useRef(true)
  useEffect(() => {
    if (tab !== 'pages' || dragRef.current) return
    const list = listRef.current
    const el = items.current[current]
    if (!list || !el) return
    const lr = list.getBoundingClientRect()
    const er = el.getBoundingClientRect()
    const visible = er.top >= lr.top && er.bottom <= lr.bottom
    if (firstScroll.current || !visible) {
      const target = list.scrollTop + (er.top - lr.top) - (firstScroll.current ? (lr.height - er.height) / 2 : er.top < lr.top ? 8 : lr.height - er.height - 8)
      list.scrollTo({ top: Math.max(0, target), behavior: firstScroll.current ? 'auto' : 'smooth' })
    }
    firstScroll.current = false
  }, [current, tab, doc.pages.length])

  // While dragging, stop the list (and Safari) from scrolling under the finger.
  useEffect(() => {
    const el = listRef.current
    if (!el) return
    const block = (e: TouchEvent) => {
      if (dragRef.current) e.preventDefault()
    }
    el.addEventListener('touchmove', block, { passive: false })
    return () => el.removeEventListener('touchmove', block)
  }, [])

  // Auto-scroll near the top/bottom edge while dragging.
  useEffect(() => {
    if (!drag) return
    let raf = 0
    const step = () => {
      const el = listRef.current
      if (el) {
        const r = el.getBoundingClientRect()
        const y = pointerY.current
        const edge = 48
        if (y < r.top + edge) el.scrollTop -= Math.ceil((r.top + edge - y) / 4)
        else if (y > r.bottom - edge) el.scrollTop += Math.ceil((y - (r.bottom - edge)) / 4)
        setDrag((d) => (d ? { ...d, slot: slotAt(y) } : d))
      }
      raf = requestAnimationFrame(step)
    }
    raf = requestAnimationFrame(step)
    return () => cancelAnimationFrame(raf)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [!!drag])

  const slotAt = (y: number) => {
    let slot = 0
    items.current.forEach((it, k) => {
      if (!it) return
      const r = it.getBoundingClientRect()
      if (y > r.top + r.height / 2) slot = k + 1
    })
    return slot
  }

  const cancelHold = () => {
    if (hold.current) clearTimeout(hold.current.timer)
    hold.current = null
  }

  const onDown = (i: number) => (e: React.PointerEvent<HTMLDivElement>) => {
    if (selecting || e.button > 0 || (e.target as HTMLElement).closest('[data-page-menu]')) return
    cancelHold()
    const el = e.currentTarget
    const sx = e.clientX
    const sy = e.clientY
    const id = e.pointerId
    hold.current = {
      id,
      sx,
      sy,
      i,
      el,
      timer: setTimeout(() => {
        hold.current = null
        const r = el.getBoundingClientRect()
        try {
          el.setPointerCapture(id)
        } catch {
          /* ignore */
        }
        pointerY.current = sy
        navigator.vibrate?.(10)
        setDrag({ from: i, slot: i, x: r.left, y: sy, w: r.width, grabDy: sy - r.top })
      }, HOLD_MS),
    }
  }
  const onMovePtr = (e: React.PointerEvent) => {
    const h = hold.current
    if (h && h.id === e.pointerId && Math.hypot(e.clientX - h.sx, e.clientY - h.sy) > 8) cancelHold() // it's a scroll
    if (dragRef.current) {
      pointerY.current = e.clientY
      setDrag((d) => (d ? { ...d, y: e.clientY, slot: slotAt(e.clientY) } : d))
    }
  }
  const onUp = () => {
    cancelHold()
    const d = dragRef.current
    if (!d) return
    setDrag(null)
    suppressClick.current = true
    setTimeout(() => (suppressClick.current = false), 50)
    const to = d.slot > d.from ? d.slot - 1 : d.slot
    if (to !== d.from) onMove(d.from, to)
  }

  const n = doc.pages.length
  const indicator = (k: number) => drag && drag.slot === k && drag.slot !== drag.from && drag.slot !== drag.from + 1 && <div className="-mt-1.5 mb-1.5 h-[3px] rounded-full bg-[var(--accent)]" data-testid="drop-indicator" />

  return (
    <GlassPanel
      large
      strong
      className="absolute z-10 flex w-[150px] flex-col overflow-hidden rounded-[22px]"
      style={{ top: 'var(--chrome-top, 132px)', bottom: 'calc(12px + var(--chrome-bottom, 0px))', left: 'calc(12px + var(--chrome-left, 0px))' }}
      aria-label="Pages"
    >
      <div className="flex gap-0.5 px-2 pt-2" role="tablist" aria-label="Side panel">
        {(['pages', 'open'] as const).map((t) => (
          <button
            key={t}
            role="tab"
            aria-selected={tab === t}
            onClick={() => (setTab(t), endSelect())}
            className={cx('flex-1 rounded-[9px] py-1 text-[12px] font-semibold', tab === t ? 'bg-[var(--accent-soft)] text-[var(--accent-text)]' : 'text-[var(--text-2)]')}
            data-testid={`side-tab-${t}`}
          >
            {t === 'pages' ? 'Pages' : `Open${openCount > 1 ? ` ${openCount}` : ''}`}
          </button>
        ))}
      </div>
      {tab === 'open' && (
        <div className="scroll-y min-h-0 flex-1 px-1.5 pt-2 pb-3">
          <OpenDocsList currentId={doc.id} compact />
        </div>
      )}
      {tab === 'pages' && (
      <>
      <div className="flex items-center justify-between px-3 pt-2 pb-1">
        <span className="text-[12px] font-semibold text-[var(--text-2)]">{selecting ? `${picked.length} selected` : ''}</span>
        <div className="flex">
          <GlassButton iconOnly size="sm" aria-label={selecting ? 'Done selecting' : 'Select pages'} icon={<CheckSquare size={16} />} active={selecting} onClick={() => (selecting ? endSelect() : setSelecting(true))} data-testid="select-pages" />
 {!selecting && <GlassButton iconOnly size="sm" aria-label="Show all pages" icon={<LayoutGrid size={16} />} onClick={() => setGrid(true)} data-testid="expand-pages" />}
          {!selecting && <GlassButton iconOnly size="sm" aria-label="Add page" icon={<FilePlus2 size={16} />} onClick={onAdd} />}
        </div>
      </div>
      {selecting && (
        <button
          className="glass-control mx-3 mb-1 rounded-[9px] py-1 text-[12px] font-semibold text-[var(--accent-text)]"
          onClick={() => setPicked(picked.length === doc.pages.length ? [] : doc.pages.map((p) => p.id))}
          data-testid="select-all-pages"
        >
          {picked.length === doc.pages.length ? 'Select none' : 'Select all'}
        </button>
      )}
      <div ref={listRef} className="scroll-y min-h-0 flex-1 overscroll-contain px-3 pt-1 pb-3" data-testid="page-sidebar">
        {doc.pages.map((p, i) => (
          <div key={p.id}>
            {indicator(i)}
            <div
              ref={(el) => {
                items.current[i] = el
              }}
              className={cx('relative mb-3 select-none [-webkit-touch-callout:none]', drag?.from === i && 'opacity-30')}
              onPointerDown={onDown(i)}
              onPointerMove={onMovePtr}
              onPointerUp={onUp}
              onPointerCancel={onUp}
              onContextMenu={(e) => e.preventDefault()}
              data-testid="page-thumb"
            >
              <button
                onClick={() => (selecting ? toggle(p.id) : !suppressClick.current && onGo(i))}
                aria-pressed={selecting ? picked.includes(p.id) : undefined}
                className="relative block w-full"
                aria-label={`Go to page ${i + 1}`}
                aria-current={i === current}
                draggable={false}
              >
                <PageThumb doc={doc} page={p} className={cx('pointer-events-none w-full overflow-hidden rounded-md border shadow-sm', i === current ? 'border-[var(--accent)] ring-2 ring-[var(--accent)]' : 'border-black/10')} />
                <span className="mt-1 block text-center text-[11px] text-[var(--text-2)]">{i + 1}</span>
                {p.flagged && (
                  <span className="absolute top-1.5 left-1.5 flex h-6 w-6 items-center justify-center rounded-full bg-[#ff9500] text-white shadow" aria-label="Flagged" data-testid="page-flag">
                    <Flag size={13} fill="currentColor" />
                  </span>
                )}
                {selecting && (
                  <span className={cx('absolute top-1.5 right-1.5 flex h-6 w-6 items-center justify-center rounded-full border-2 text-[12px] font-bold shadow', picked.includes(p.id) ? 'border-[var(--accent)] bg-[var(--accent)] text-[var(--on-accent)]' : 'border-white bg-black/25')} aria-hidden>
                    {picked.includes(p.id) ? '✓' : ''}
                  </span>
                )}
              </button>
              {i === current && !selecting && (
                <div className="absolute top-1 right-1" data-page-menu>
                  <GlassButton
                    ref={menuBtn}
                    variant="glass"
                    iconOnly
                    size="sm"
                    className="h-7 w-7"
                    aria-label="Page options"
                    icon={<Ellipsis size={15} />}
                    onClick={() => setMenuFor((m) => (m === i ? null : i))}
                  />
                </div>
              )}
            </div>
          </div>
        ))}
        {indicator(n)}
        {!selecting && <p className="px-1 text-center text-[10px] leading-tight text-[var(--text-3)]">Hold a page and drag to reorder</p>}
      </div>
      {selecting && (
        <div className="grid grid-cols-3 gap-1 border-t hairline p-1.5" data-testid="page-select-bar">
          <GlassButton
            iconOnly
            size="sm"
            aria-label="Flag selected pages"
            title="Flag"
            icon={<Flag size={16} />}
            disabled={!picked.length}
            onClick={() => {
              const all = doc.pages.filter((p) => picked.includes(p.id)).every((p) => p.flagged)
              onFlag(pickedInOrder, !all)
              endSelect()
            }}
          />
          <GlassButton iconOnly size="sm" aria-label="Copy selected pages" title="Copy" icon={<Files size={16} />} disabled={!picked.length} onClick={() => (onCopyMany(pickedInOrder), endSelect())} />
          <GlassButton iconOnly size="sm" aria-label="Export selected pages" title="Export as PDF" icon={<Download size={16} />} disabled={!picked.length} onClick={() => onExportMany(pickedInOrder)} />
          <GlassButton iconOnly size="sm" aria-label="Link selected pages to a task" title="Link to task" icon={<ListTodo size={16} />} disabled={!picked.length} onClick={() => setLinking(true)} />
          <GlassButton
            iconOnly
            size="sm"
            aria-label="Delete selected pages"
            title="Delete"
            icon={<Trash2 size={16} className="text-[var(--danger)]" />}
            disabled={!picked.length}
            onClick={async () => {
              if (await onRemoveMany(pickedInOrder)) endSelect()
            }}
          />
        </div>
      )}
      </>
      )}
      {grid && (
        <PageGrid
          doc={doc}
          current={current}
          picked={pickedInOrder}
          setPicked={setPicked}
          selecting={selecting}
          setSelecting={setSelecting}
          onGo={onGo}
          onClose={() => (setGrid(false), endSelect())}
          onFlag={() => {
            const all = doc.pages.filter((p) => picked.includes(p.id)).every((p) => p.flagged)
            onFlag(pickedInOrder, !all)
            endSelect()
          }}
          onCopy={() => (onCopyMany(pickedInOrder), endSelect())}
          onExport={() => onExportMany(pickedInOrder)}
          onLink={() => setLinking(true)}
          onDelete={async () => {
            if (await onRemoveMany(pickedInOrder)) endSelect()
          }}
        />
      )}
      <LinkToTaskDialog open={linking} links={pickedInOrder.map((pageId) => ({ documentId: doc.id, pageId }))} onClose={() => setLinking(false)} onDone={endSelect} />
      {drag && (
        <div
          className="pointer-events-none fixed z-[80] rotate-[-2deg] opacity-90 shadow-[0_16px_40px_rgba(0,0,0,0.3)]"
          style={{ left: drag.x, top: drag.y - drag.grabDy, width: drag.w }}
          aria-hidden
        >
          <PageThumb doc={doc} page={doc.pages[drag.from]} className="w-full overflow-hidden rounded-md border border-[var(--accent)]" />
        </div>
      )}
      <GlassPopover anchor={menuBtn.current} open={menuFor !== null} onClose={() => setMenuFor(null)} placement="right" className="w-52">
        {menuFor !== null &&
          (
            [
              { label: 'Move up', icon: <ArrowUp size={16} />, on: () => onMove(menuFor, menuFor - 1), off: menuFor === 0 },
              { label: 'Move down', icon: <ArrowDown size={16} />, on: () => onMove(menuFor, menuFor + 1), off: menuFor === n - 1 },
              { label: doc.pages[menuFor]?.flagged ? 'Unflag page' : 'Flag page', icon: <Flag size={16} />, on: () => onFlag([doc.pages[menuFor].id], !doc.pages[menuFor]?.flagged) },
              {
                label: 'Review this page later',
                icon: <Brain size={16} />,
                on: () => {
                  const pid = doc.pages[menuFor].id
                  void import('../features/studyPlan/studyPlan').then(async (m) => {
                    const r = await m.scheduleReview(doc.id, pid)
                    if (r) toast(r.added ? 'Review tomorrow, then after 3, 7, 14 and 30 days' : 'This page is already waiting for a review', 'success')
                  })
                },
              },
              {
                label: 'Flashcards from highlights',
                icon: <Layers size={16} />,
                on: () => {
                  void import('../features/cards/fromHighlights').then(async (m) => {
                    const r = await m.cardsFromHighlights(doc.id)
                    if (!r.found) toast('No highlighted PDF text found · highlight some text first', 'info')
                    else toast(r.added ? `${r.added} flashcard${r.added === 1 ? '' : 's'} added to “${r.deck}” · study them on Today` : `These highlights are already cards in “${r.deck}”`, 'success')
                  })
                },
              },
              { label: 'Copy page', icon: <Files size={16} />, on: () => onCopy(menuFor) },
              ...(onPaste ? [{ label: 'Paste page after', icon: <ClipboardPaste size={16} />, on: () => onPaste(menuFor) }] : []),
              { label: 'Remove page', icon: <Trash2 size={16} />, on: () => onRemove(menuFor), danger: true },
            ] as Array<{ label: string; icon: React.ReactNode; on: () => void; off?: boolean; danger?: boolean }>
          ).map((m) => (
            <button
              key={m.label}
              disabled={m.off}
              className={cx('glass-control flex h-10 w-full items-center gap-3 rounded-[10px] px-3 text-[14px] disabled:opacity-40', m.danger && 'text-[var(--danger)]')}
              onClick={() => {
                setMenuFor(null)
                m.on()
              }}
            >
              {m.icon}
              {m.label}
            </button>
          ))}
      </GlassPopover>
    </GlassPanel>
  )
}
