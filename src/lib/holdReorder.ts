import { useEffect, useRef, useState } from 'react'

const HOLD_MS = 350

/**
 * Press and hold an item of a vertical list, then drag it to a new place. The held item follows the
 * finger and its neighbours slide out of the way; letting go calls onMove(from, to).
 * A quick swipe still scrolls the list.
 */
export function useHoldReorder(onMove: (from: number, to: number) => void) {
  const els = useRef<Array<HTMLElement | null>>([])
  const hold = useRef<{ timer: ReturnType<typeof setTimeout>; id: number; sx: number; sy: number } | null>(null)
  const [drag, setDrag] = useState<{ from: number; to: number; dy: number; h: number; sy: number } | null>(null)
  const dragRef = useRef(drag)
  dragRef.current = drag
  const dragged = useRef(0)

  // stop the page from scrolling under the finger while an item is held
  useEffect(() => {
    if (!drag) return
    const block = (e: TouchEvent) => e.preventDefault()
    window.addEventListener('touchmove', block, { passive: false })
    return () => window.removeEventListener('touchmove', block)
  }, [!!drag]) // eslint-disable-line react-hooks/exhaustive-deps

  const slotFor = (from: number, y: number) => {
    let to = from
    els.current.forEach((el, k) => {
      if (!el || k === from) return
      const r = el.getBoundingClientRect()
      const mid = r.top + r.height / 2
      if (k > from && y > mid) to = Math.max(to, k)
      if (k < from && y < mid) to = Math.min(to, k)
    })
    return to
  }
  const cancel = () => {
    if (hold.current) clearTimeout(hold.current.timer)
    hold.current = null
  }

  const bind = (i: number) => ({
    ref: (el: HTMLElement | null) => {
      els.current[i] = el
    },
    onPointerDown: (e: React.PointerEvent<HTMLElement>) => {
      if (e.button > 0 || (e.target as HTMLElement).closest('[data-no-drag]')) return
      cancel()
      const el = e.currentTarget
      const { pointerId: id, clientX: sx, clientY: sy } = e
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
          const r = el.getBoundingClientRect()
          const next = els.current[i + 1]?.getBoundingClientRect()
          setDrag({ from: i, to: i, dy: 0, h: next ? next.top - r.top : r.height + 4, sy })
        }, HOLD_MS),
      }
    },
    onPointerMove: (e: React.PointerEvent) => {
      const h = hold.current
      if (h && h.id === e.pointerId && Math.hypot(e.clientX - h.sx, e.clientY - h.sy) > 8) cancel()
      const d = dragRef.current
      if (d) setDrag({ ...d, dy: e.clientY - d.sy, to: slotFor(d.from, e.clientY) })
    },
    onPointerUp: () => {
      cancel()
      const d = dragRef.current
      if (!d) return
      setDrag(null)
      dragged.current = Date.now()
      if (d.to !== d.from) onMove(d.from, d.to)
    },
    onPointerCancel: () => {
      cancel()
      setDrag(null)
    },
    onContextMenu: (e: React.MouseEvent) => e.preventDefault(),
    style: transformFor(i),
    'data-dragging': drag?.from === i ? '' : undefined,
  })

  function transformFor(i: number): React.CSSProperties | undefined {
    const d = drag
    if (!d) return undefined
    if (i === d.from) return { transform: `translateY(${d.dy}px) scale(1.03)`, zIndex: 5, position: 'relative', boxShadow: '0 10px 30px rgba(0,0,0,0.3)' }
    if (d.to > d.from && i > d.from && i <= d.to) return { transform: `translateY(${-d.h}px)` }
    if (d.to < d.from && i < d.from && i >= d.to) return { transform: `translateY(${d.h}px)` }
    return undefined
  }

  return {
    bind,
    /** true right after a drag, so the click that ends it doesn't also open the item */
    justDragged: () => Date.now() - dragged.current < 300,
    dragging: !!drag,
  }
}
