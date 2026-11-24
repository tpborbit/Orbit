import { useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { CheckSquare, Download, Files, Flag, ListTodo, Trash2, X } from 'lucide-react'
import type { OrbitDocument } from '../db/types'
import { GlassButton } from '../components/glass'
import { cx } from '../lib/util'
import { PageThumb } from './PageThumb'

const HOLD_MS = 350

interface Props {
  doc: OrbitDocument
  current: number
  picked: string[]
  setPicked: (ids: string[]) => void
  selecting: boolean
  setSelecting: (on: boolean) => void
  onGo: (i: number) => void
  onClose: () => void
  onFlag: () => void
  onCopy: () => void
  onExport: () => void
  onLink: () => void
  onDelete: () => void
}

/**
 * All pages as a grid of tiles (like Goodnotes' expanded page view). Tap a page to open it.
 * Press and hold a page, then drag across others to select them all in one go; tap to add or remove one.
 */
export function PageGrid({ doc, current, picked, setPicked, selecting, setSelecting, onGo, onClose, onFlag, onCopy, onExport, onLink, onDelete }: Props) {
  const scroller = useRef<HTMLDivElement>(null)
  const hold = useRef<{ timer: ReturnType<typeof setTimeout>; id: number; sx: number; sy: number } | null>(null)
  // painting a selection: where it started, whether it adds or removes, and the selection before it began
  const paint = useRef<{ anchor: number; add: boolean; base: string[]; last: number } | null>(null)
  const [painting, setPainting] = useState(false)
  const pointer = useRef({ x: 0, y: 0 })
  const suppressClick = useRef(false)
  const pickedRef = useRef(picked)
  pickedRef.current = picked

  // the current page is in view when the grid opens
  useEffect(() => {
    scroller.current?.querySelector(`[data-grid-index="${current}"]`)?.scrollIntoView({ block: 'center' })
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  // Escape closes
  useEffect(() => {
    const key = (e: KeyboardEvent) => e.key === 'Escape' && onClose()
    window.addEventListener('keydown', key)
    return () => window.removeEventListener('keydown', key)
  }, [onClose])

  const indexAt = (x: number, y: number) => {
    const el = document.elementFromPoint(x, y)?.closest<HTMLElement>('[data-grid-index]')
    return el ? Number(el.dataset.gridIndex) : -1
  }
  const applyPaint = (j: number) => {
    const p = paint.current
    if (!p || j < 0 || j === p.last) return
    p.last = j
    const lo = Math.min(p.anchor, j)
    const hi = Math.max(p.anchor, j)
    const range = new Set(doc.pages.slice(lo, hi + 1).map((pg) => pg.id))
    const next = p.add ? [...new Set([...p.base, ...range])] : p.base.filter((id) => !range.has(id))
    setPicked(next)
  }

  // while painting: no scrolling under the finger, and the grid scrolls by itself near its edges
  useEffect(() => {
    if (!painting) return
    const block = (e: TouchEvent) => e.preventDefault()
    window.addEventListener('touchmove', block, { passive: false })
    let raf = 0
    const step = () => {
      const el = scroller.current
      if (el) {
        const r = el.getBoundingClientRect()
        const { x, y } = pointer.current
        const edge = 70
        if (y < r.top + edge) el.scrollTop -= Math.ceil((r.top + edge - y) / 5)
        else if (y > r.bottom - edge) el.scrollTop += Math.ceil((y - (r.bottom - edge)) / 5)
        applyPaint(indexAt(x, y))
      }
      raf = requestAnimationFrame(step)
    }
    raf = requestAnimationFrame(step)
    return () => {
      window.removeEventListener('touchmove', block)
      cancelAnimationFrame(raf)
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [painting])

  const cancelHold = () => {
    if (hold.current) clearTimeout(hold.current.timer)
    hold.current = null
  }
  const onDown = (i: number) => (e: React.PointerEvent<HTMLElement>) => {
    if (e.button > 0) return
    cancelHold()
    const el = e.currentTarget
    const { pointerId: id, clientX: sx, clientY: sy } = e
    pointer.current = { x: sx, y: sy }
    hold.current = {
      id,
      sx,
      sy,
      timer: setTimeout(() => {
        hold.current = null
        try {
          el.setPointerCapture(id)
        } catch {
          /* ignore */
        }
        navigator.vibrate?.(10)
        const base = selecting ? pickedRef.current : []
        const pageId = doc.pages[i].id
        paint.current = { anchor: i, add: !base.includes(pageId), base, last: -1 }
        setSelecting(true)
        applyPaint(i)
        setPainting(true)
      }, HOLD_MS),
    }
  }
  const onMove = (e: React.PointerEvent) => {
    pointer.current = { x: e.clientX, y: e.clientY }
    const h = hold.current
    if (h && h.id === e.pointerId && Math.hypot(e.clientX - h.sx, e.clientY - h.sy) > 8) cancelHold() // a scroll
    if (paint.current) applyPaint(indexAt(e.clientX, e.clientY))
  }
  const onUp = () => {
    cancelHold()
    if (!paint.current) return
    paint.current = null
    setPainting(false)
    suppressClick.current = true
    setTimeout(() => (suppressClick.current = false), 60)
  }

  const allPicked = picked.length === doc.pages.length
  const none = !picked.length

  return createPortal(
    <div className="fixed inset-0 z-[95] flex flex-col bg-[var(--bg)]" role="dialog" aria-label="All pages" data-testid="page-grid">
      <div className="flex items-center gap-2 border-b hairline px-4 pt-[max(12px,env(safe-area-inset-top))] pb-3">
        <GlassButton iconOnly size="sm" aria-label="Close page view" icon={<X size={18} />} onClick={onClose} data-testid="page-grid-close" />
        <h2 className="min-w-0 flex-1 truncate text-[16px] font-semibold">{selecting ? `${picked.length} selected` : doc.title}</h2>
        {selecting && (
          <GlassButton size="sm" onClick={() => setPicked(allPicked ? [] : doc.pages.map((p) => p.id))}>
            {allPicked ? 'Select none' : 'Select all'}
          </GlassButton>
        )}
        <GlassButton size="sm" icon={<CheckSquare size={16} />} active={selecting} onClick={() => (selecting ? (setSelecting(false), setPicked([])) : setSelecting(true))} data-testid="page-grid-select">
          {selecting ? 'Done' : 'Select'}
        </GlassButton>
      </div>
      <div
        ref={scroller}
        className="scroll-y min-h-0 flex-1 overscroll-contain px-4 pt-4 pb-6"
        style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(min(140px, 42vw), 1fr))', gap: '20px 16px', alignContent: 'start' }}
      >
        {doc.pages.map((p, i) => {
          const on = picked.includes(p.id)
          return (
            <button
              key={p.id}
              data-grid-index={i}
              data-testid="grid-page"
              aria-label={`Page ${i + 1}`}
              aria-pressed={selecting ? on : undefined}
              aria-current={i === current}
              className="relative block touch-pan-y select-none text-left [-webkit-touch-callout:none]"
              onPointerDown={onDown(i)}
              onPointerMove={onMove}
              onPointerUp={onUp}
              onPointerCancel={onUp}
              onContextMenu={(e) => e.preventDefault()}
              onClick={() => {
                if (suppressClick.current) return
                if (selecting) setPicked(on ? picked.filter((x) => x !== p.id) : [...picked, p.id])
                else {
                  onGo(i)
                  onClose()
                }
              }}
              draggable={false}
            >
              <PageThumb
                doc={doc}
                page={p}
                className={cx(
                  'pointer-events-none w-full overflow-hidden rounded-md border shadow-sm',
                  on ? 'border-[var(--accent)] ring-[3px] ring-[var(--accent)]' : i === current ? 'border-[var(--accent)] ring-2 ring-[var(--accent)]/60' : 'border-black/10',
                )}
              />
              <span className={cx('mt-1.5 block text-center text-[12px]', i === current ? 'font-semibold text-[var(--accent-text)]' : 'text-[var(--text-2)]')}>{i + 1}</span>
              {p.flagged && (
                <span className="absolute top-1.5 left-1.5 flex h-6 w-6 items-center justify-center rounded-full bg-[#ff9500] text-white shadow" aria-label="Flagged">
                  <Flag size={13} fill="currentColor" />
                </span>
              )}
              {selecting && (
                <span className={cx('absolute top-1.5 right-1.5 flex h-6 w-6 items-center justify-center rounded-full border-2 text-[12px] font-bold shadow', on ? 'border-[var(--accent)] bg-[var(--accent)] text-[var(--on-accent)]' : 'border-white bg-black/25')} aria-hidden>
                  {on ? '✓' : ''}
                </span>
              )}
            </button>
          )
        })}
      </div>
      {selecting ? (
        <div className="flex justify-center gap-2 border-t hairline px-4 pt-2 pb-[max(10px,env(safe-area-inset-bottom))]" data-testid="page-grid-actions">
          <GlassButton size="sm" icon={<Flag size={16} />} disabled={none} onClick={onFlag}>Flag</GlassButton>
          <GlassButton size="sm" icon={<Files size={16} />} disabled={none} onClick={onCopy}>Copy</GlassButton>
          <GlassButton size="sm" icon={<Download size={16} />} disabled={none} onClick={onExport}>Export</GlassButton>
          <GlassButton size="sm" icon={<ListTodo size={16} />} disabled={none} onClick={onLink}>Link</GlassButton>
          <GlassButton size="sm" icon={<Trash2 size={16} className="text-[var(--danger)]" />} disabled={none} onClick={onDelete} aria-label="Delete selected pages">
            Delete
          </GlassButton>
        </div>
      ) : (
        <p className="px-4 pt-1 pb-[max(10px,env(safe-area-inset-bottom))] text-center text-[12px] text-[var(--text-3)]">Hold a page and drag across others to select several</p>
      )}
    </div>,
    document.body,
  )
}
