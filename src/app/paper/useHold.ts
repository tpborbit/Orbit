/* "Hold for more", as on the iPad: a long press, a right click, or the S Pen's button while touching. */
import { useCallback, useRef, type MouseEvent, type PointerEvent } from 'react'

export interface HoldPoint {
  x: number
  y: number
  el: HTMLElement
}

export function useHold(onHold: (p: HoldPoint) => void, ms = 450) {
  const timer = useRef(0)
  const start = useRef({ x: 0, y: 0 })
  const held = useRef(false)
  const stop = () => window.clearTimeout(timer.current)
  const fire = useCallback(
    (el: HTMLElement, x: number, y: number) => {
      stop()
      if (held.current) return
      held.current = true
      navigator.vibrate?.(12)
      onHold({ x, y, el })
    },
    [onHold],
  )
  return {
    onPointerDown: (e: PointerEvent<HTMLElement>) => {
      held.current = false
      const el = e.currentTarget
      const { clientX: x, clientY: y } = e
      start.current = { x, y }
      // the S Pen's button (or a mouse's right button)
      if (e.button === 2) return fire(el, x, y)
      stop()
      timer.current = window.setTimeout(() => fire(el, x, y), ms)
    },
    onPointerMove: (e: PointerEvent<HTMLElement>) => {
      if (Math.hypot(e.clientX - start.current.x, e.clientY - start.current.y) > 9) stop()
    },
    onPointerUp: stop,
    onPointerCancel: stop,
    onPointerLeave: stop,
    onContextMenu: (e: MouseEvent<HTMLElement>) => {
      e.preventDefault()
      fire(e.currentTarget, e.clientX, e.clientY)
    },
    // the tap that ends a hold opens nothing
    onClickCapture: (e: MouseEvent<HTMLElement>) => {
      if (!held.current) return
      held.current = false
      e.preventDefault()
      e.stopPropagation()
    },
  }
}
