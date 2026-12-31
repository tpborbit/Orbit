/* Android manners: the back button (or gesture) closes the topmost thing first — a menu, a sheet, Select mode —
 * then goes back a page, and only then leaves the app (to the home screen, without closing Samut).
 * Escape does the same on the website. */
import { useEffect, useRef } from 'react'
import { isAndroidApp } from '../../native'

type Closer = () => void
const stack: Array<{ close: Closer }> = []

/** something is open over the page; returns how to take it off the list again */
export function pushBack(close: Closer): () => void {
  const entry = { close }
  stack.push(entry)
  return () => {
    const i = stack.indexOf(entry)
    if (i >= 0) stack.splice(i, 1)
  }
}

/** closes the topmost open thing; false when there is none */
export function goBackOne(): boolean {
  const top = stack[stack.length - 1]
  if (!top) return false
  top.close()
  return true
}

/** while `open`, Back runs `close` (the newest first) */
export function useBackClose(open: boolean, close: Closer) {
  const ref = useRef(close)
  ref.current = close
  useEffect(() => {
    if (!open) return
    return pushBack(() => ref.current())
  }, [open])
}

let listening = false
/** once, at start (Android app only) */
export function listenForBack() {
  if (!isAndroidApp || listening) return
  listening = true
  void import('@capacitor/app').then(({ App }) =>
    App.addListener('backButton', ({ canGoBack }) => {
      if (goBackOne()) return
      // a dialog that doesn't say so itself: Escape closes those
      if (document.querySelector('[role="dialog"]')) {
        window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
        return
      }
      const at = location.hash.replace(/^#/, '') || '/'
      if (canGoBack && at !== '/' && at !== '/documents') history.back()
      else void App.minimizeApp()
    }),
  )
}
