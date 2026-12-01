/* iPad app: the library's notebook cards are dragged with the iPad's own drag and drop (see the native
 * OrbitNativePlugin+DocDrag): to the left or right edge → a new window on that side; onto a folder → moved there.
 * Here: where the cards are (kept up to date while you scroll), and what to do with a drop inside Orbit. */
import { useEffect } from 'react'
import { OrbitNative, isIosApp } from '../../native'

export function useNativeDocDrag(enabled: boolean, onDropOnFolder: (docId: string, folderId: string) => void) {
  useEffect(() => {
    if (!isIosApp || !enabled) return
    let raf = 0
    const publish = () => {
      cancelAnimationFrame(raf)
      raf = requestAnimationFrame(() => {
        const items = [...document.querySelectorAll<HTMLElement>('[data-doc-cover-of]')]
          .filter((el) => !el.closest('[data-testid="sidebar-open-docs"]'))
          .map((el) => {
            const r = el.getBoundingClientRect()
            const card = el.closest<HTMLElement>('[data-doc-card]') ?? el
            const cr = card.getBoundingClientRect()
            return { id: el.dataset.docCoverOf!, title: card.dataset.docTitle ?? '', x: cr.left || r.left, y: cr.top || r.top, w: cr.width || r.width, h: cr.height || r.height }
          })
          .filter((t) => t.w > 0 && t.h > 0)
        void OrbitNative.setDragTargets({ items }).catch(() => {})
      })
    }
    publish()
    const t = setInterval(publish, 1500)
    window.addEventListener('scroll', publish, true)
    window.addEventListener('resize', publish)
    const mo = new MutationObserver(publish)
    mo.observe(document.body, { childList: true, subtree: true })
    const sub = OrbitNative.addListener('docDropped', (d: { id: string; x: number; y: number }) => {
      const el = document.elementFromPoint(d.x, d.y)?.closest<HTMLElement>('[data-drop-folder]')
      if (el) onDropOnFolder(d.id, el.dataset.dropFolder ?? '')
    })
    return () => {
      clearInterval(t)
      cancelAnimationFrame(raf)
      window.removeEventListener('scroll', publish, true)
      window.removeEventListener('resize', publish)
      mo.disconnect()
      void sub.then((s) => s.remove())
      void OrbitNative.setDragTargets({ items: [] }).catch(() => {})
    }
  }, [enabled, onDropOnFolder])
}
