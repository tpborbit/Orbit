/* Goodnotes-style transitions:
 *  - opening a notebook: its cover zooms up to fill the screen, then the notebook appears
 *  - closing: the page you were on shrinks back into its cover in the library
 * Done with a temporary overlay (works the same in every browser, iPad Safari included).
 * Only `transform` and `opacity` are animated: the browser runs those on the GPU at the screen's
 * full rate (60/120 Hz), even while the next screen is being built. Animating size and position
 * (left/top/width/height) re-lays out and repaints every frame on the main thread and stutters. */

export const SPRING = 'cubic-bezier(0.32, 0.72, 0, 1)'
/** smooth start and end, so the whole movement is visible (a spring's long tail looks like a still image) */
const EASE = 'cubic-bezier(0.45, 0, 0.2, 1)'
const MOVE = 340
const FADE = 180

export function reducedMotion(): boolean {
  return document.documentElement.classList.contains('reduce-motion') || window.matchMedia('(prefers-reduced-motion: reduce)').matches
}

type Rect = { left: number; top: number; width: number; height: number }
const rectOf = (el: Element): Rect => {
  const r = el.getBoundingClientRect()
  return { left: r.left, top: r.top, width: r.width, height: r.height }
}
const px = (r: Rect) => ({ left: `${r.left}px`, top: `${r.top}px`, width: `${r.width}px`, height: `${r.height}px` })

function overlay(r: Rect, radius: number): HTMLDivElement {
  const o = document.createElement('div')
  o.setAttribute('aria-hidden', 'true')
  o.dataset.testid = 'zoom-overlay'
  Object.assign(o.style, px(r), {
    position: 'fixed',
    zIndex: '400',
    overflow: 'hidden',
    borderRadius: `${radius}px`,
    background: '#fff',
    boxShadow: '0 18px 50px rgba(0,0,0,0.22)',
    pointerEvents: 'none',
    transformOrigin: '0 0',
    willChange: 'transform, opacity',
    backfaceVisibility: 'hidden',
    contain: 'strict',
  })
  document.body.appendChild(o)
  return o
}

/** the transform that makes an element laid out at `base` appear at `at` */
const place = (at: Rect, base: Rect) =>
  `translate3d(${at.left - base.left}px, ${at.top - base.top}px, 0) scale(${at.width / Math.max(1, base.width)}, ${at.height / Math.max(1, base.height)})`

/** the element showing a document's cover in a list (library card, sidebar, home) */
export function coverOf(docId: string): HTMLElement | null {
  const all = document.querySelectorAll<HTMLElement>(`[data-doc-cover-of="${CSS.escape(docId)}"]`)
  for (const el of all) {
    const r = el.getBoundingClientRect()
    if (r.width > 4 && r.height > 4 && r.bottom > 0 && r.top < window.innerHeight) return el
  }
  return null
}

/** Open a notebook from its cover: the cover grows to fill the screen, then fades into the notebook. */
export function openWithZoom(from: HTMLElement | null, go: () => void) {
  if (!from || reducedMotion()) return go()
  const start = rectOf(from)
  // grow to where the page will sit in the notebook (below the toolbars, fitted), not a stretched full screen
  const aspect = start.width / Math.max(1, start.height)
  const vw = window.innerWidth
  const vh = window.innerHeight
  const top = vh < 560 ? 70 : vw < 700 ? 190 : 132
  const thumbs = vw >= 1000 && localStorage.getItem('orbit-thumbs') !== 'off' ? 162 : 0
  const availW = vw - thumbs - 32
  const availH = vh - top - 16
  const h = Math.min(availH, availW / aspect)
  const w = h * aspect
  const end: Rect = { left: thumbs + 16 + (availW - w) / 2, top, width: w, height: h }
  // drawn once at full size (sharp), then scaled down to the cover and grown back: GPU only
  const o = overlay(end, 4)
  // the library fades away behind the growing page — one continuous movement, nothing waits or holds
  const clone = from.cloneNode(true) as HTMLElement
  Object.assign(clone.style, { width: '100%', height: '100%', margin: '0', transform: 'none' })
  clone.querySelectorAll<HTMLElement>('img').forEach((i) => Object.assign(i.style, { width: '100%', height: '100%', objectFit: 'cover' }))
  o.appendChild(clone)
  o.style.transform = place(start, end)
  const scrim = document.createElement('div')
  scrim.setAttribute('aria-hidden', 'true')
  Object.assign(scrim.style, { position: 'fixed', inset: '0', zIndex: '399', background: 'var(--bg)', pointerEvents: 'none', opacity: '0', willChange: 'opacity' })
  document.body.insertBefore(scrim, o)
  const timing = { duration: MOVE, easing: EASE, fill: 'forwards' as const }
  scrim.animate([{ opacity: 0 }, { opacity: 1 }], timing)
  const grow = o.animate([{ transform: place(start, end) }, { transform: 'none' }], timing)
  void grow.finished.catch(() => {}).then(() => {
    go()
    // hand over to the notebook straight away (no frozen picture while it loads)
    const fade = { duration: FADE, easing: 'ease-out', fill: 'forwards' as const }
    scrim.animate([{ opacity: 1 }, { opacity: 0 }], fade)
    const f = o.animate([{ opacity: 1 }, { opacity: 0 }], fade)
    void f.finished.catch(() => {}).then(() => {
      o.remove()
      scrim.remove()
    })
  })
}

/**
 * Close a notebook: `snapshot` (the page as it looks now) shrinks into the notebook's cover in the
 * list you go back to. Falls back to a soft fade when the cover isn't on screen.
 */
export function closeWithZoom(docId: string, snapshot: { canvas: HTMLCanvasElement | null; rect: Rect } | null, go: () => void) {
  if (!snapshot || reducedMotion()) return go()
  const o = overlay(snapshot.rect, 6)
  if (snapshot.canvas) {
    Object.assign(snapshot.canvas.style, { width: '100%', height: '100%', display: 'block' })
    o.appendChild(snapshot.canvas)
  }
  go()
  // the list needs a moment to render its covers (only a few frames: never hold a still picture)
  let tries = 0
  const find = () => {
    const target = coverOf(docId)
    if (!target && ++tries < 6) return requestAnimationFrame(find)
    const end = target ? rectOf(target) : null
    const anim = end
      ? o.animate(
          [
            { transform: 'none', opacity: 1 },
            { transform: place(end, snapshot.rect), opacity: 1, offset: 0.8 },
            { transform: place(end, snapshot.rect), opacity: 0 },
          ],
          { duration: MOVE + 40, easing: EASE, fill: 'forwards' },
        )
      : o.animate(
          [
            { opacity: 1, transform: 'scale(1)' },
            { opacity: 0, transform: 'scale(0.8)' },
          ],
          { duration: 260, easing: EASE, fill: 'forwards' },
        )
    void anim.finished.catch(() => {}).then(() => o.remove())
  }
  requestAnimationFrame(find)
}
