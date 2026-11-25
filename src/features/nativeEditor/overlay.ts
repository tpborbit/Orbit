/* While the iPad's native editor is open, the web app floats over it, transparent: only the desk pets,
 * the Study With Me player, the focus pill and the Focus panel show and take touches. The native side
 * is told where they are (their rects) so every other touch — and the Apple Pencil — reaches the editor. */
import { create } from 'zustand'
import { OrbitNative } from '../../native'

export const useNativeOverlay = create<{ open: boolean; focusPanel: boolean; setFocusPanel: (v: boolean) => void }>((set) => ({
  open: false,
  focusPanel: false,
  setFocusPanel: (focusPanel) => set({ focusPanel }),
}))

let timer: ReturnType<typeof setInterval> | undefined
let last = ''

function report() {
  const rects: Array<{ x: number; y: number; w: number; h: number }> = []
  document.querySelectorAll<HTMLElement>('[data-native-overlay]').forEach((el) => {
    const r = el.getBoundingClientRect()
    if (r.width > 0 && r.height > 0) rects.push({ x: Math.round(r.left), y: Math.round(r.top), w: Math.round(r.width), h: Math.round(r.height) })
  })
  const json = JSON.stringify({ rects, full: useNativeOverlay.getState().focusPanel })
  if (json === last) return
  last = json
  void OrbitNative.editorOverlay({ json }).catch(() => {})
}

export function startNativeOverlay() {
  useNativeOverlay.setState({ open: true, focusPanel: false })
  document.documentElement.classList.add('native-editor-open')
  last = ''
  clearInterval(timer)
  // pets walk: keep their places current (cheap: a few rects, sent only when they change)
  timer = setInterval(report, 100)
  report()
}

export function stopNativeOverlay() {
  clearInterval(timer)
  timer = undefined
  useNativeOverlay.setState({ open: false, focusPanel: false })
  document.documentElement.classList.remove('native-editor-open')
}
