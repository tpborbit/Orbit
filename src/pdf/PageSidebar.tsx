import { useEffect, useRef, useState } from 'react'
import { ArrowDown, ArrowUp, ClipboardPaste, Ellipsis, FilePlus2, Files, Trash2 } from 'lucide-react'
import type { OrbitDocument } from '../db/types'
import { GlassButton, GlassPanel, GlassPopover } from '../components/glass'
import { cx } from '../lib/util'
import { PageThumb } from './PageThumb'

const HOLD_MS = 350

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
}

/**
 * Page thumbnails. Tap to go to a page; press and hold, then drag to reorder
 * (the list scrolls while you drag near its edges). Page actions live in one ••• menu
 * so they never spill over the next thumbnail.
 */
export function PageSidebar({ doc, current, onGo, onAdd, onMove, onCopy, onPaste, onRemove }: Props) {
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
    if (e.button > 0 || (e.target as HTMLElement).closest('[data-page-menu]')) return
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
    <GlassPanel large strong className="absolute top-[132px] bottom-3 left-3 z-10 flex w-[150px] flex-col overflow-hidden rounded-[22px]" aria-label="Pages">
      <div className="flex items-center justify-between px-3 pt-2 pb-1">
        <span className="text-[12px] font-semibold text-[var(--text-2)]">Pages</span>
        <GlassButton iconOnly size="sm" aria-label="Add page" icon={<FilePlus2 size={16} />} onClick={onAdd} />
      </div>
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
                onClick={() => !suppressClick.current && onGo(i)}
                className="block w-full"
                aria-label={`Go to page ${i + 1}`}
                aria-current={i === current}
                draggable={false}
              >
                <PageThumb doc={doc} page={p} className={cx('pointer-events-none w-full overflow-hidden rounded-md border shadow-sm', i === current ? 'border-[var(--accent)] ring-2 ring-[var(--accent)]' : 'border-black/10')} />
                <span className="mt-1 block text-center text-[11px] text-[var(--text-2)]">{i + 1}</span>
              </button>
              {i === current && (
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
        <p className="px-1 text-center text-[10px] leading-tight text-[var(--text-3)]">Hold a page and drag to reorder</p>
      </div>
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
