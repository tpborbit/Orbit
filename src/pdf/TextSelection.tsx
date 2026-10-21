import { useEffect, useRef } from 'react'
import { useStore } from 'zustand'
import { BookOpen, Copy, Highlighter, Link2, MessageSquarePlus } from 'lucide-react'
import { openLookUp } from '../features/lookup/LookUp'
import type { WorkspaceApi } from '../canvas/EditorWorkspace'
import { makeObject } from '../canvas/store'
import { setTextClipboard } from '../canvas/actions'
import type { CanvasObject } from '../db/types'
import { toast } from '../components/glass'
import { newId } from '../lib/util'
import { cachedGlyphs, glyphAt, selectedText, selectionRects } from './textSelect'

export interface TextSel {
  surfaceId: string
  fileId: string
  index: number
  a: number
  b: number
}

/**
 * Selected PDF text: highlight, two drag handles and an action menu
 * (Copy, Highlight, Link, Comment). Drawn over the canvas in screen space.
 */
export function TextSelectionLayer({ api, sel, onChange }: { api: WorkspaceApi; sel: TextSel; onChange: (s: TextSel | null) => void }) {
  const view = useStore(api.viewStore, (s) => s.view)
  const ref = useRef<HTMLDivElement>(null)
  const surface = api.surfaces.find((s) => s.id === sel.surfaceId)
  const pg = cachedGlyphs(sel.fileId, sel.index)
  const drag = useRef<'a' | 'b' | null>(null)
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

  if (!surface || !pg) return null
  const s = view.scale
  const toScreen = (x: number, y: number) => ({ x: (surface.x + x) * s + view.x, y: (surface.y + y) * s + view.y })
  const rects = selectionRects(pg, sel.a, sel.b)
  const ga = pg.glyphs[sel.a]
  const gb = pg.glyphs[sel.b]
  const hA = toScreen(ga.x, ga.y)
  const hB = toScreen(gb.x + gb.w, gb.y + gb.h)
  const top = Math.min(...rects.map((r) => toScreen(r.x, r.y).y))
  const bottom = Math.max(...rects.map((r) => toScreen(r.x, r.y + r.height).y))
  const midX = (Math.min(...rects.map((r) => toScreen(r.x, 0).x)) + Math.max(...rects.map((r) => toScreen(r.x + r.width, 0).x))) / 2
  const text = selectedText(pg, sel.a, sel.b)

  const onHandleDown = (which: 'a' | 'b') => (e: React.PointerEvent) => {
    e.preventDefault()
    e.stopPropagation()
    ;(e.target as Element).setPointerCapture?.(e.pointerId)
    drag.current = which
  }
  const onHandleMove = (e: React.PointerEvent) => {
    const which = drag.current
    if (!which || !ref.current) return
    const r = ref.current.getBoundingClientRect()
    const v = api.viewStore.getState().view
    const lx = (e.clientX - r.left - v.x) / v.scale - surface.x
    // aim at the middle of the line the finger is on, not under the fingertip
    const ly = (e.clientY - r.top - v.y) / v.scale - surface.y - (which === 'b' ? 6 / v.scale : -6 / v.scale)
    const i = glyphAt(pg, lx, ly, 0, false)
    if (i < 0) return
    const cur = selRef.current
    let a = which === 'a' ? i : cur.a
    let b = which === 'b' ? i : cur.b
    if (a > b) [a, b] = [b, a]
    if (a !== cur.a || b !== cur.b) onChange({ ...cur, a, b })
  }
  const onHandleUp = () => (drag.current = null)

  const groupRects = (fill: string, opacity: number, link?: CanvasObject['link']) => {
    const st = api.store.getState()
    const gid = rects.length > 1 ? newId() : undefined
    let z = st.nextZ(surface.id)
    return rects.map((r) => {
      const o = makeObject('shape', surface.id, z++, { x: r.x - 1, y: r.y, width: r.width + 2, height: r.height }, { kind: 'rect', stroke: '', fill, strokeWidth: 0, opacity })
      return { ...o, groupId: gid, link } as CanvasObject
    })
  }

  const copy = async () => {
    setTextClipboard(text)
    try {
      await navigator.clipboard.writeText(text)
    } catch {
      // system clipboard unavailable — still pasteable inside Orbit
    }
    toast('Text copied', 'success')
    onChange(null)
  }
  const highlight = () => {
    api.store.getState().commit(groupRects('#ffd60a', 0.42))
    onChange(null)
  }
  const link = () => {
    api.newLink((l) => groupRects('#0a84ff', 0.14, l))
    onChange(null)
  }
  const lookUp = () => {
    openLookUp(text)
    onChange(null)
  }
  const comment = () => {
    const last = rects[rects.length - 1]
    api.newComment(surface.id, { x: last.x + last.width + 4, y: last.y - 30 }, text.length > 280 ? text.slice(0, 280) + '…' : text)
    onChange(null)
  }

  // stay clear of the toolbars at the top: go below the selection when there is no room above
  const menuTop = top - 56 > 140 ? top - 56 : bottom + 34
  return (
    <div ref={ref} className="pointer-events-none absolute inset-0 z-[5] overflow-hidden" onPointerMove={onHandleMove} onPointerUp={onHandleUp} onPointerCancel={onHandleUp} data-testid="text-selection">
      {rects.map((r, i) => {
        const p = toScreen(r.x, r.y)
        return <div key={i} className="absolute rounded-[2px]" style={{ left: p.x - 1, top: p.y, width: r.width * s + 2, height: r.height * s, background: 'color-mix(in srgb, var(--accent) 32%, transparent)' }} />
      })}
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
        className="glass glass-strong glass-lg pointer-events-auto absolute flex -translate-x-1/2 items-center gap-0.5 rounded-[14px] p-1"
        style={{ left: Math.max(250, Math.min(midX, (ref.current?.clientWidth ?? 1000) - 250)), top: Math.max(8, menuTop) }}
        role="menu"
        data-testid="text-sel-menu"
      >
        {[
          { label: 'Look Up', icon: <BookOpen size={16} />, fn: lookUp },
          { label: 'Copy', icon: <Copy size={16} />, fn: copy },
          { label: 'Highlight', icon: <Highlighter size={16} />, fn: highlight },
          { label: 'Link', icon: <Link2 size={16} />, fn: link },
          { label: 'Comment', icon: <MessageSquarePlus size={16} />, fn: comment },
        ].map((b) => (
          <button key={b.label} role="menuitem" onClick={() => void b.fn()} className="glass-control flex h-10 items-center gap-1.5 rounded-[10px] px-3 text-[14px] font-medium">
            {b.icon}
            {b.label}
          </button>
        ))}
      </div>
    </div>
  )
}
