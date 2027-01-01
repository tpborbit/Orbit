/* Finding the thing to light: by data-testid, aria-label or the words on it, and only when it can really be seen. */

export interface Rect {
  x: number
  y: number
  w: number
  h: number
}

export const q = (sel: string) => document.querySelector<HTMLElement>(sel)
export const testid = (id: string) => () => q(`[data-testid="${id}"]`)

/** the first of these selectors that has something */
export const any =
  (...sels: string[]) =>
  () => {
    for (const s of sels) {
      const e = q(s)
      if (e) return e
    }
    return null
  }

/** the element among `sel` whose words are exactly these */
export const worded = (sel: string, words: string) => () => [...document.querySelectorAll<HTMLElement>(sel)].find((e) => e.textContent?.trim() === words) ?? null

/** a page section by its small-caps name */
export const section = (name: string) => () => worded('h2.pp-caps', name)()?.closest<HTMLElement>('section') ?? null

/** scroll boxes and the window cut off what is outside them */
function clipped(el: HTMLElement): Rect | null {
  const r = el.getBoundingClientRect()
  let [l, t, ri, b] = [r.left, r.top, r.right, r.bottom]
  if (getComputedStyle(el).position !== 'fixed') {
    for (let p = el.parentElement; p && p !== document.body; p = p.parentElement) {
      const s = getComputedStyle(p)
      if (/(auto|scroll|hidden|clip)/.test(s.overflowX + s.overflowY)) {
        const c = p.getBoundingClientRect()
        ;[l, t, ri, b] = [Math.max(l, c.left), Math.max(t, c.top), Math.min(ri, c.right), Math.min(b, c.bottom)]
      }
      if (s.position === 'fixed') break
    }
  }
  const vv = window.visualViewport
  ;[l, t, ri, b] = [Math.max(l, 0), Math.max(t, 0), Math.min(ri, window.innerWidth), Math.min(b, vv ? vv.offsetTop + vv.height : window.innerHeight)]
  return ri - l < 8 || b - t < 8 ? null : { x: l, y: t, w: ri - l, h: b - t }
}

/** the part of it you can see: nothing when it is hidden, scrolled away or under something else */
export function visible(el: HTMLElement): Rect | null {
  if (el.checkVisibility && !el.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return null
  const r = clipped(el)
  if (!r) return null
  // (something small must be on top somewhere near its middle; the walk's own layers don't count)
  const over = [0.5, 0.2, 0.8].some((k) => {
    const top = document.elementsFromPoint(r.x + r.w * k, r.y + r.h * k).find((e) => !e.closest('[data-walk]'))
    return !!top && (el.contains(top) || top.contains(el))
  })
  return over ? r : null
}

/** most of it is off the screen: worth scrolling to */
export function mostlyAway(el: HTMLElement, r: Rect | null): boolean {
  const own = el.getBoundingClientRect()
  if (own.width < 8 || own.height < 8) return false
  return !r || r.h < Math.min(own.height, window.innerHeight * 0.5) * 0.8 || r.w < Math.min(own.width, window.innerWidth * 0.5) * 0.8
}

export const bring = (el: HTMLElement) => el.scrollIntoView({ block: el.getBoundingClientRect().height > window.innerHeight * 0.6 ? 'start' : 'center', inline: 'center' })
