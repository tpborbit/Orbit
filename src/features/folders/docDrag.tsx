/* Hold a document card, drag it onto a folder (or a breadcrumb level) and let go to move it.
 * Works with finger, Pencil and mouse. Drop targets carry data-drop-folder="<id>" ("" = top level). */
import { create } from 'zustand'
import { createPortal } from 'react-dom'
import { FileText } from 'lucide-react'

interface DragState {
  active: boolean
  x: number
  y: number
  label: string
  /** folder id under the pointer ('' = top level), null = none */
  over: string | null
  /** the drag can open the document in a new window (iPad): drop it at the left or right edge */
  edges: boolean
  /** at an edge now: 'left' | 'right' */
  edge: 'left' | 'right' | null
}
export const useDocDrag = create<DragState>(() => ({ active: false, x: 0, y: 0, label: '', over: null, edges: false, edge: null }))

/** how close to the screen's side a drop opens a new window */
const EDGE = 56
const edgeAt = (x: number): 'left' | 'right' | null => (x < EDGE ? 'left' : x > window.innerWidth - EDGE ? 'right' : null)

const HOLD_MS = 400
let suppressNextClick = false
/** call at the top of a card's onClick: true = this click is the end of a drag, ignore it */
export const consumeDragClick = () => {
  const s = suppressNextClick
  suppressNextClick = false
  return s
}

function targetAt(x: number, y: number): { el: HTMLElement; id: string } | null {
  const el = document.elementFromPoint(x, y)?.closest<HTMLElement>('[data-drop-folder]')
  if (!el) return null
  return { el, id: el.dataset.dropFolder ?? '' }
}

/**
 * pointerdown handler for a card. `label` is shown on the drag ghost; `onDrop` receives the folder id
 * ('' for top level). Drops onto the folder the documents are already in are ignored by the caller.
 */
export function startDocDrag(e: React.PointerEvent, label: string, onDrop: (folderId: string) => void, onEdge?: (side: 'left' | 'right') => void, onStill?: () => void) {
  if (e.button !== 0) return
  const id = e.pointerId
  const x0 = e.clientX
  const y0 = e.clientY
  const card = e.currentTarget as HTMLElement
  let started = false
  let restore: Array<() => void> = []

  const lock = () => {
    // keep the page from scrolling while dragging
    const se = document.scrollingElement as HTMLElement | null
    const scrollers = [se, ...document.querySelectorAll<HTMLElement>('.scroll-y, main')].filter(Boolean) as HTMLElement[]
    for (const n of scrollers) {
      const prev = { o: n.style.overflow, t: n.style.touchAction }
      n.style.overflow = 'hidden'
      n.style.touchAction = 'none'
      restore.push(() => {
        n.style.overflow = prev.o
        n.style.touchAction = prev.t
      })
    }
  }
  const timer = window.setTimeout(() => {
    started = true
    suppressNextClick = true
    lock()
    try {
      card.setPointerCapture(id)
    } catch {
      /* ignore */
    }
    navigator.vibrate?.(10)
    useDocDrag.setState({ active: true, x: x0, y: y0, label, over: null, edges: !!onEdge, edge: null })
  }, HOLD_MS)

  const move = (ev: PointerEvent) => {
    if (ev.pointerId !== id) return
    if (!started) {
      if (Math.hypot(ev.clientX - x0, ev.clientY - y0) > 8) end()
      return
    }
    const t = targetAt(ev.clientX, ev.clientY)
    useDocDrag.setState({ x: ev.clientX, y: ev.clientY, over: t ? t.id : null, edge: onEdge ? edgeAt(ev.clientX) : null })
  }
  const up = (ev: PointerEvent) => {
    if (ev.pointerId !== id) return
    if (started) {
      const side = ev.type === 'pointerup' && onEdge ? edgeAt(ev.clientX) : null
      const t = ev.type === 'pointerup' && !side ? targetAt(ev.clientX, ev.clientY) : null
      // held and let go where it was: not a drag (the library opens the item's menu)
      if (onStill && ev.type === 'pointerup' && Math.hypot(ev.clientX - x0, ev.clientY - y0) <= 10) onStill()
      else if (side) onEdge!(side)
      else if (t) onDrop(t.id)
    }
    end()
  }
  const noScroll = (ev: TouchEvent) => {
    if (started) ev.preventDefault()
  }
  const noMenu = (ev: Event) => {
    if (started) ev.preventDefault()
  }
  function end() {
    clearTimeout(timer)
    window.removeEventListener('pointermove', move)
    window.removeEventListener('pointerup', up)
    window.removeEventListener('pointercancel', up)
    window.removeEventListener('touchmove', noScroll)
    window.removeEventListener('contextmenu', noMenu)
    restore.forEach((f) => f())
    restore = []
    if (!started) suppressNextClick = false
    else setTimeout(() => (suppressNextClick = false), 400)
    useDocDrag.setState({ active: false, over: null, edge: null })
  }
  window.addEventListener('pointermove', move)
  window.addEventListener('pointerup', up)
  window.addEventListener('pointercancel', up)
  window.addEventListener('touchmove', noScroll, { passive: false })
  window.addEventListener('contextmenu', noMenu)
}

/** Floating chip that follows the finger while dragging. */
export function DocDragGhost() {
  const s = useDocDrag()
  if (!s.active) return null
  return createPortal(
    <>
      {/* iPad: the sides of the screen open the document in a new window (Split View) */}
      {s.edges &&
        (['left', 'right'] as const).map((side) => (
          <div
            key={side}
            data-testid={`edge-drop-${side}`}
            className="pointer-events-none fixed inset-y-0 z-[199] flex w-24 items-center justify-center transition-all"
            style={{
              [side]: 0,
              background: s.edge === side ? 'color-mix(in srgb, var(--accent) 28%, transparent)' : 'color-mix(in srgb, var(--accent) 8%, transparent)',
              borderLeft: side === 'right' ? '2px dashed var(--accent)' : undefined,
              borderRight: side === 'left' ? '2px dashed var(--accent)' : undefined,
            }}
          >
            <span className="rotate-0 rounded-full bg-[var(--accent)] px-2 py-1 text-[11px] font-semibold text-[var(--on-accent,white)]" style={{ writingMode: 'vertical-rl' }}>
              New window
            </span>
          </div>
        ))}
    <div
      className="glass glass-strong pointer-events-none fixed z-[200] flex max-w-60 items-center gap-2 rounded-[14px] px-3 py-2 text-[13px] font-semibold shadow-xl"
      style={{ left: s.x + 14, top: s.y + 14 }}
      data-testid="doc-drag-ghost"
    >
      <FileText size={16} className="shrink-0 text-[var(--accent-text)]" />
      <span className="truncate">{s.label}</span>
    </div>
    </>,
    document.body,
  )
}
