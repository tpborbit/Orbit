import { useEffect, useRef } from 'react'
import { useStore } from 'zustand'
import { BookOpen, Copy, Files, Highlighter, Link2, MessageSquarePlus, TextSelect } from 'lucide-react'
import { openLookUp } from '../features/lookup/LookUp'
import type { WorkspaceApi } from '../canvas/EditorWorkspace'
import type { Surface } from '../canvas/surface'
import { makeObject } from '../canvas/store'
import { setTextClipboard } from '../canvas/actions'
import type { CanvasObject } from '../db/types'
import { toast } from '../components/glass'
import { newId } from '../lib/util'
import { cachedGlyphs, glyphAt, loadGlyphs, selectedText, selectionRects, type PageGlyphs } from './textSelect'
import { minOf, maxOf } from '../lib/arr'

/** The selected text on one page: glyphs a..b. */
export interface TextPart {
  surfaceId: string
  fileId: string
  index: number
  a: number
  b: number
}
/** Selected PDF text, possibly running over several pages (in page order). */
export interface TextSel {
  parts: TextPart[]
}
/** Which PDF page (file + page index) a canvas surface shows, or null when it has no PDF text. */
export type PdfPageOf = (surfaceId: string) => { fileId: string; index: number } | null

const lastGlyph = (pg: PageGlyphs) => Math.max(0, pg.glyphs.length - 1)
const hasText = (pg: PageGlyphs | undefined): pg is PageGlyphs => !!pg && pg.glyphs.some((g) => g.ch.trim())

/** Every PDF page with text from surface position `from` to `to`, start glyph on the first and end glyph on the last. */
function build(surfaces: Surface[], pageOf: PdfPageOf, from: { s: number; g: number }, to: { s: number; g: number }): TextPart[] {
  const parts: TextPart[] = []
  for (let k = from.s; k <= to.s; k++) {
    const sf = surfaces[k]
    const p = sf && pageOf(sf.id)
    if (!p) continue
    const pg = cachedGlyphs(p.fileId, p.index)
    if (!hasText(pg)) {
      if (!pg) void loadGlyphs(p.fileId, p.index).catch(() => {}) // ready for the next move
      continue
    }
    const a = k === from.s ? Math.min(from.g, lastGlyph(pg)) : 0
    const b = k === to.s ? Math.min(to.g, lastGlyph(pg)) : lastGlyph(pg)
    if (a <= b) parts.push({ surfaceId: sf.id, fileId: p.fileId, index: p.index, a, b })
  }
  return parts
}

/** Select the whole of one page, or of every PDF page (their text is read first if needed). */
export async function selectPages(surfaces: Surface[], pageOf: PdfPageOf, only?: string): Promise<TextSel | null> {
  const list = surfaces.filter((s) => (!only || s.id === only) && pageOf(s.id))
  await Promise.all(list.map((s) => { const p = pageOf(s.id)!; return loadGlyphs(p.fileId, p.index).catch(() => null) }))
  const parts: TextPart[] = []
  for (const s of list) {
    const p = pageOf(s.id)!
    const pg = cachedGlyphs(p.fileId, p.index)
    if (hasText(pg)) parts.push({ surfaceId: s.id, fileId: p.fileId, index: p.index, a: 0, b: lastGlyph(pg) })
  }
  return parts.length ? { parts } : null
}

/**
 * Selected PDF text: highlight, two drag handles and an action menu
 * (Look Up, Copy, Highlight, Link, Comment, Select All, All Pages). Drawn over the canvas in screen space.
 * Drag a handle onto another page to carry the selection over several pages.
 */
export function TextSelectionLayer({ api, sel, onChange, pageOf }: { api: WorkspaceApi; sel: TextSel; onChange: (s: TextSel | null) => void; pageOf: PdfPageOf }) {
  const view = useStore(api.viewStore, (s) => s.view)
  const ref = useRef<HTMLDivElement>(null)
  const drag = useRef<'a' | 'b' | null>(null)
  const finger = useRef<{ x: number; y: number } | null>(null)
  const selRef = useRef(sel)
  selRef.current = sel

  // Tap elsewhere (or start writing) clears the selection; scrolling/zooming keeps it.
  useEffect(() => {
    let down: { x: number; y: number; t: number; id: number } | null = null
    const onDown = (e: PointerEvent) => {
      if (ref.current?.contains(e.target as Node)) return
      if (e.pointerType === 'pen') return onChange(null)
      down = { x: e.clientX, y: e.clientY, t: performance.now(), id: e.pointerId }
    }
    const onUp = (e: PointerEvent) => {
      if (!down || down.id !== e.pointerId) return
      const tap = Math.hypot(e.clientX - down.x, e.clientY - down.y) < 8 && performance.now() - down.t < 450
      down = null
      if (tap) onChange(null)
    }
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onChange(null)
    const t = setTimeout(() => {
      window.addEventListener('pointerdown', onDown, true)
      window.addEventListener('pointerup', onUp, true)
      window.addEventListener('keydown', onKey)
    }, 0)
    return () => {
      clearTimeout(t)
      window.removeEventListener('pointerdown', onDown, true)
      window.removeEventListener('pointerup', onUp, true)
      window.removeEventListener('keydown', onKey)
    }
  }, [onChange])

  const surfaces = api.surfaces
  // every part with its page, glyphs and line rectangles
  const shown = sel.parts
    .map((p) => {
      const surface = surfaces.find((s) => s.id === p.surfaceId)
      const pg = cachedGlyphs(p.fileId, p.index)
      return surface && pg ? { p, surface, pg, rects: selectionRects(pg, p.a, p.b) } : null
    })
    .filter((x): x is NonNullable<typeof x> => !!x)
  if (!shown.length) return null
  const first = shown[0]
  const last = shown[shown.length - 1]
  const s = view.scale
  const toScreen = (sf: Surface, x: number, y: number) => ({ x: (sf.x + x) * s + view.x, y: (sf.y + y) * s + view.y })
  const ga = first.pg.glyphs[first.p.a]
  const gb = last.pg.glyphs[last.p.b]
  const hA = toScreen(first.surface, ga.x, ga.y)
  const hB = toScreen(last.surface, gb.x + gb.w, gb.y + gb.h)
  const allScreen = shown.flatMap(({ surface, rects }) => rects.map((r) => ({ a: toScreen(surface, r.x, r.y), b: toScreen(surface, r.x + r.width, r.y + r.height) })))
  const top = minOf(allScreen.map((r) => r.a.y))
  const bottom = maxOf(allScreen.map((r) => r.b.y))
  const midX = (minOf(allScreen.map((r) => r.a.x)) + maxOf(allScreen.map((r) => r.b.x))) / 2
  const text = shown.map(({ p, pg }) => selectedText(pg, p.a, p.b)).join('\n\n')
  const multi = shown.length > 1
  const wholeFirstPage = !multi && first.p.a === 0 && first.p.b === lastGlyph(first.pg)

  const onHandleDown = (which: 'a' | 'b') => (e: React.PointerEvent) => {
    e.preventDefault()
    e.stopPropagation()
    ;(e.target as Element).setPointerCapture?.(e.pointerId)
    drag.current = which
    finger.current = { x: e.clientX, y: e.clientY }
    // near the top or bottom edge the pages scroll by themselves, so the selection can run on to other pages
    const step = () => {
      if (!drag.current) return
      const el = ref.current
      const ed = api.editor
      if (el && ed && finger.current) {
        const r = el.getBoundingClientRect()
        const y = finger.current.y
        const edge = 70
        const dy = y < r.top + edge ? Math.ceil((r.top + edge - y) / 4) : y > r.bottom - edge ? -Math.ceil((y - (r.bottom - edge)) / 4) : 0
        if (dy) {
          const v = api.viewStore.getState().view
          ed.setViewport({ ...v, y: v.y + dy })
          moveTo(finger.current.x, finger.current.y)
        }
      }
      requestAnimationFrame(step)
    }
    requestAnimationFrame(step)
  }
  const onHandleMove = (e: React.PointerEvent) => {
    if (!drag.current) return
    finger.current = { x: e.clientX, y: e.clientY }
    moveTo(e.clientX, e.clientY)
  }
  const moveTo = (clientX: number, clientY: number) => {
    const which = drag.current
    if (!which || !ref.current) return
    const r = ref.current.getBoundingClientRect()
    const v = api.viewStore.getState().view
    const wx = (clientX - r.left - v.x) / v.scale
    // aim at the middle of the line the finger is on, not under the fingertip
    const wy = (clientY - r.top - v.y) / v.scale - (which === 'b' ? 6 / v.scale : -6 / v.scale)
    // the page under the finger (or the nearest one above/below it)
    let k = surfaces.findIndex((sf) => sf.height !== undefined && wy >= sf.y && wy <= sf.y + sf.height)
    if (k < 0) k = surfaces.reduce((best, sf, i) => (sf.height !== undefined && Math.abs(wy - (sf.y + sf.height / 2)) < Math.abs(wy - ((surfaces[best]?.y ?? 0) + (surfaces[best]?.height ?? 0) / 2)) ? i : best), 0)
    const sf = surfaces[k]
    const p = sf && pageOf(sf.id)
    if (!p) return
    const pg = cachedGlyphs(p.fileId, p.index)
    if (!pg) return void loadGlyphs(p.fileId, p.index).catch(() => {})
    const i = glyphAt(pg, wx - sf.x, wy - sf.y, 0, false)
    if (i < 0) return
    const cur = selRef.current
    const c0 = cur.parts[0]
    const c1 = cur.parts[cur.parts.length - 1]
    const pos = (id: string) => surfaces.findIndex((x) => x.id === id)
    // the other end stays where it is
    const fixed = which === 'a' ? { s: pos(c1.surfaceId), g: c1.b } : { s: pos(c0.surfaceId), g: c0.a }
    const moved = { s: k, g: i }
    const before = moved.s < fixed.s || (moved.s === fixed.s && moved.g < fixed.g)
    const parts = before ? build(surfaces, pageOf, moved, fixed) : build(surfaces, pageOf, fixed, moved)
    if (!parts.length) return
    const same = parts.length === cur.parts.length && parts.every((q, j) => q.surfaceId === cur.parts[j].surfaceId && q.a === cur.parts[j].a && q.b === cur.parts[j].b)
    if (!same) onChange({ parts })
  }
  const onHandleUp = () => {
    drag.current = null
    finger.current = null
  }

  const rectsAsObjects = (fill: string, opacity: number, link?: CanvasObject['link']) => {
    const st = api.store.getState()
    return shown.flatMap(({ surface, rects }) => {
      const gid = rects.length > 1 ? newId() : undefined
      let z = st.nextZ(surface.id)
      return rects.map((r) => {
        const o = makeObject('shape', surface.id, z++, { x: r.x - 1, y: r.y, width: r.width + 2, height: r.height }, { kind: 'rect', stroke: '', fill, strokeWidth: 0, opacity })
        return { ...o, groupId: gid, link } as CanvasObject
      })
    })
  }

  const copy = async () => {
    setTextClipboard(text)
    try {
      await navigator.clipboard.writeText(text)
    } catch {
      // system clipboard unavailable — still pasteable inside Orbit
    }
    toast(multi ? `Text of ${shown.length} pages copied` : 'Text copied', 'success')
    onChange(null)
  }
  const highlight = () => {
    api.store.getState().commit(rectsAsObjects('#ffd60a', 0.42))
    onChange(null)
  }
  const link = () => {
    api.newLink((l) => rectsAsObjects('#0a84ff', 0.14, l))
    onChange(null)
  }
  const lookUp = () => {
    openLookUp(text.length > 400 ? text.slice(0, 400) : text)
    onChange(null)
  }
  const comment = () => {
    const lr = last.rects[last.rects.length - 1]
    api.newComment(last.surface.id, { x: lr.x + lr.width + 4, y: lr.y - 30 }, text.length > 280 ? text.slice(0, 280) + '…' : text)
    onChange(null)
  }
  const selectAll = async (pages: 'this' | 'all') => {
    const next = await selectPages(surfaces, pageOf, pages === 'this' ? first.surface.id : undefined)
    if (next) onChange(next)
    if (pages === 'all' && next) toast(`Selected the text of ${next.parts.length} page${next.parts.length === 1 ? '' : 's'}`, 'success')
  }

  const vw = ref.current?.clientWidth ?? 1000
  const vh = ref.current?.clientHeight ?? 800
  // stay clear of the toolbars at the top: above the selection, else below it, else (a long selection) near the top
  const menuTop = top - 56 > 140 ? top - 56 : bottom + 34 < vh - 60 ? bottom + 34 : 150
  const items = [
    { label: 'Look Up', icon: <BookOpen size={16} />, fn: lookUp, show: !multi },
    { label: 'Copy', icon: <Copy size={16} />, fn: copy, show: true },
    { label: 'Highlight', icon: <Highlighter size={16} />, fn: highlight, show: true },
    { label: 'Link', icon: <Link2 size={16} />, fn: link, show: true },
    { label: 'Comment', icon: <MessageSquarePlus size={16} />, fn: comment, show: !multi },
    { label: 'Select All', icon: <TextSelect size={16} />, fn: () => selectAll('this'), show: !wholeFirstPage && !multi },
    { label: 'All Pages', icon: <Files size={16} />, fn: () => selectAll('all'), show: true },
  ].filter((b) => b.show)
  const half = items.length * 58
  return (
    <div ref={ref} className="pointer-events-none absolute inset-0 z-[5] overflow-hidden" onPointerMove={onHandleMove} onPointerUp={onHandleUp} onPointerCancel={onHandleUp} data-testid="text-selection" data-pages={shown.length}>
      {shown.map(({ surface, rects }) =>
        rects.map((r, i) => {
          const p = toScreen(surface, r.x, r.y)
          if (p.y > vh + 50 || p.y + r.height * s < -50) return null // off screen
          return <div key={`${surface.id}-${i}`} className="absolute rounded-[2px]" style={{ left: p.x - 1, top: p.y, width: r.width * s + 2, height: r.height * s, background: 'color-mix(in srgb, var(--accent) 32%, transparent)' }} />
        }),
      )}
      {/* handles: a bar with a knob, large invisible touch target */}
      {(['a', 'b'] as const).map((w) => {
        const p = w === 'a' ? hA : hB
        const h = (w === 'a' ? ga.h : gb.h) * s
        return (
          <div
            key={w}
            aria-label={w === 'a' ? 'Selection start' : 'Selection end'}
            data-testid={`text-handle-${w}`}
            onPointerDown={onHandleDown(w)}
            className="pointer-events-auto absolute flex h-11 w-11 touch-none items-center justify-center"
            style={{ left: p.x - 22, top: w === 'a' ? p.y - 22 - 6 : p.y - 22 + 6 }}
          >
            <span className="absolute w-[2px] bg-[var(--accent)]" style={{ height: h, top: w === 'a' ? 22 + 6 : 22 - 6 - h, left: 21 }} />
            <span className="absolute h-3 w-3 rounded-full bg-[var(--accent)]" style={{ top: w === 'a' ? 22 : 22 - 6 + 0, left: 16 }} />
          </div>
        )
      })}
      <div
        className="glass glass-strong glass-lg pointer-events-auto absolute flex max-w-[calc(100%-16px)] -translate-x-1/2 items-center gap-0.5 overflow-x-auto rounded-[14px] p-1"
        style={{ left: Math.max(Math.min(half, vw / 2), Math.min(midX, vw - Math.min(half, vw / 2))), top: Math.max(8, menuTop) }}
        role="menu"
        data-testid="text-sel-menu"
      >
        {multi && <span className="shrink-0 px-2 text-[13px] font-semibold text-[var(--text-2)]">{shown.length} pages</span>}
        {items.map((b) => (
          <button key={b.label} role="menuitem" onClick={() => void b.fn()} className="glass-control flex h-10 shrink-0 items-center gap-1.5 rounded-[10px] px-3 text-[14px] font-medium">
            {b.icon}
            {b.label}
          </button>
        ))}
      </div>
    </div>
  )
}
