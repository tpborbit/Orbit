import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import { useStore } from 'zustand'
import { Crop, ImageUp, Lasso, Link2, Lock, LockOpen, Minus, Plus, SquareDashed } from 'lucide-react'
import { CROP_SHAPES, DEFAULT_ROUND, LOCK_BY_DEFAULT, shapeAspect, shapeIconPath, shapePolygon, type CropShape } from './cropShapes'
import type { CanvasObject, FontKey, ObjectLink } from '../db/types'
import { Field, GlassButton, GlassDialog, GlassSegmentedControl, GlassToolbar, ToolbarDivider } from '../components/glass'
import { cx } from '../lib/util'
import { useFileImage } from './media'
import { invertColor, useInvert } from './context'
import { ColorSwatches } from './ColorPicker'
import { FONTS, fontStack, measureTextHeight } from './text'
import type { EditorStore } from './store'
import { minOf, maxOf } from '../lib/arr'

/* ----------------------------- Context menu ----------------------------- */

export interface MenuEntry {
  label: string
  icon?: ReactNode
  onClick: () => void
  danger?: boolean
  /** draw a separator above this entry */
  divider?: boolean
}

/** Floating menu at a point (long-press / right-click). */
export function ContextMenu({ at, items, onClose, title }: { at: { x: number; y: number }; items: MenuEntry[]; onClose: () => void; title?: string }) {
  const ref = useRef<HTMLDivElement>(null)
  const [pos, setPos] = useState<{ left: number; top: number } | null>(null)
  useLayoutEffect(() => {
    const el = ref.current
    if (!el) return
    const r = el.getBoundingClientRect()
    // Prefer just above the finger so the hand doesn't cover the menu.
    let top = at.y - r.height - 14
    if (top < 8) top = at.y + 18
    const left = Math.max(8, Math.min(at.x - r.width / 2, window.innerWidth - r.width - 8))
    setPos({ left, top: Math.max(8, Math.min(top, window.innerHeight - r.height - 8)) })
  }, [at.x, at.y, items.length])
  useEffect(() => {
    const down = (e: PointerEvent) => {
      if (!ref.current?.contains(e.target as Node)) onClose()
    }
    const key = (e: KeyboardEvent) => e.key === 'Escape' && onClose()
    // attach after the current event so the long-press release doesn't close it
    const t = setTimeout(() => {
      window.addEventListener('pointerdown', down, true)
      window.addEventListener('keydown', key)
    }, 0)
    return () => {
      clearTimeout(t)
      window.removeEventListener('pointerdown', down, true)
      window.removeEventListener('keydown', key)
    }
  }, [onClose])
  return (
    <div
      ref={ref}
      role="menu"
      data-testid="context-menu"
      className={cx('glass glass-strong glass-lg fixed z-[95] min-w-[200px] rounded-[16px] p-1.5', pos && 'anim-spring')}
      style={{ left: pos?.left ?? -9999, top: pos?.top ?? -9999, transformOrigin: pos ? `${Math.round(at.x - pos.left)}px ${Math.round(at.y - pos.top)}px` : undefined }}
    >
      {title && <div className="px-3 pt-1 pb-1.5 text-[12px] font-semibold text-[var(--text-2)]">{title}</div>}
      {items.map((it, i) => (
        <div key={it.label + i}>
          {it.divider && i > 0 && <div className="my-1 h-px bg-[var(--separator)]" />}
          <button
            role="menuitem"
            className={cx('glass-control flex h-11 w-full items-center gap-3 rounded-[10px] px-3 text-left text-[15px]', it.danger && 'text-[var(--danger)]')}
            onClick={() => {
              onClose()
              it.onClick()
            }}
          >
            {it.icon}
            {it.label}
          </button>
        </div>
      ))}
    </div>
  )
}

/* ------------------------------ Link dialog ----------------------------- */

export function normalizeUrl(v: string): string | null {
  const s = v.trim()
  if (!s) return null
  const withScheme = /^[a-z][a-z0-9+.-]*:/i.test(s) ? s : `https://${s}`
  try {
    const u = new URL(withScheme)
    if (!['http:', 'https:', 'mailto:', 'tel:'].includes(u.protocol)) return null
    return u.toString()
  } catch {
    return null
  }
}

export function LinkDialog({
  open,
  initial,
  pages,
  onSave,
  onClose,
}: {
  open: boolean
  initial?: ObjectLink
  /** pages of this document a link can point to (empty on boards) */
  pages: Array<{ id: string; label: string }>
  onSave: (link: ObjectLink | undefined) => void
  onClose: () => void
}) {
  const [mode, setMode] = useState<'url' | 'page'>('url')
  const [url, setUrl] = useState('')
  const [pageId, setPageId] = useState('')
  const [err, setErr] = useState('')
  useEffect(() => {
    if (!open) return
    setMode(initial?.pageId && pages.length ? 'page' : 'url')
    setUrl(initial?.url ?? '')
    setPageId(initial?.pageId ?? pages[0]?.id ?? '')
    setErr('')
  }, [open, initial, pages])
  const save = () => {
    if (mode === 'page') {
      if (!pageId) return
      onSave({ pageId })
      return
    }
    const u = normalizeUrl(url)
    if (!u) return setErr('Enter a web address, e.g. example.com')
    onSave({ url: u })
  }
  return (
    <GlassDialog
      open={open}
      onClose={onClose}
      title={initial ? 'Edit link' : 'Add link'}
      width={420}
      footer={
        <>
          {initial && (
            <GlassButton className="mr-auto text-[var(--danger)]" onClick={() => onSave(undefined)}>
              Remove link
            </GlassButton>
          )}
          <GlassButton onClick={onClose}>Cancel</GlassButton>
          <GlassButton variant="primary" onClick={save} data-testid="save-link">
            Save
          </GlassButton>
        </>
      }
    >
      {pages.length > 0 && (
        <div className="mb-3">
          <GlassSegmentedControl
            size="sm"
            value={mode}
            onChange={setMode}
            options={[
              { value: 'url', label: 'Web address' },
              { value: 'page', label: 'Page in this document' },
            ]}
          />
        </div>
      )}
      {mode === 'url' ? (
        <Field label="Web address">
          <input
            className="field"
            inputMode="url"
            autoCapitalize="off"
            autoCorrect="off"
            placeholder="example.com"
            value={url}
            onChange={(e) => (setUrl(e.target.value), setErr(''))}
            onKeyDown={(e) => e.key === 'Enter' && save()}
            aria-label="Link address"
            data-autofocus
          />
          {err && <p className="mt-1 text-[12px] text-[var(--danger)]">{err}</p>}
        </Field>
      ) : (
        <Field label="Page">
          <select className="field" value={pageId} onChange={(e) => setPageId(e.target.value)} aria-label="Link page">
            {pages.map((p) => (
              <option key={p.id} value={p.id}>
                {p.label}
              </option>
            ))}
          </select>
        </Field>
      )}
    </GlassDialog>
  )
}

/* ----------------------------- Comment dialog --------------------------- */

export function CommentDialog({
  open,
  text,
  quote,
  onSave,
  onDelete,
  onClose,
}: {
  open: boolean
  text: string
  quote?: string
  onSave: (text: string) => void
  onDelete: () => void
  onClose: () => void
}) {
  const [v, setV] = useState(text)
  useEffect(() => {
    if (open) setV(text)
  }, [open, text])
  return (
    <GlassDialog
      open={open}
      onClose={onClose}
      title="Comment"
      width={440}
      footer={
        <>
          <GlassButton className="mr-auto text-[var(--danger)]" onClick={onDelete}>
            Delete
          </GlassButton>
          <GlassButton onClick={onClose}>Cancel</GlassButton>
          <GlassButton variant="primary" onClick={() => onSave(v)} data-testid="save-comment">
            Save
          </GlassButton>
        </>
      }
    >
      {quote && <blockquote className="mb-3 border-l-[3px] border-[var(--accent)] pl-3 text-[14px] text-[var(--text-2)] italic">“{quote}”</blockquote>}
      <textarea className="field min-h-[120px] w-full" value={v} onChange={(e) => setV(e.target.value)} placeholder="Write a comment…" aria-label="Comment text" data-autofocus />
    </GlassDialog>
  )
}

/* ------------------------------ Crop dialog ----------------------------- */

type CropRect = { x: number; y: number; width: number; height: number }

export function CropDialog({
  open,
  o,
  onSave,
  onClose,
}: {
  open: boolean
  o: Extract<CanvasObject, { type: 'image' }> | null
  onSave: (crop: CropRect | undefined, clip?: number[], clipShape?: CropShape, clipRound?: number) => void
  onClose: () => void
}) {
  const { img } = useFileImage(open && o ? o.data.fileId : undefined)
  const nw = o?.data.naturalWidth ?? 1
  const nh = o?.data.naturalHeight ?? 1
  /** rectangle, freehand, or a shape (heart, circle…) stretched over the crop frame */
  const [mode, setMode] = useState<'rect' | 'free' | CropShape>('rect')
  const isShape = mode !== 'rect' && mode !== 'free'
  /** shape modes: keep the shape's own proportions while resizing */
  const [lock, setLock] = useState(true)
  /** 'rounded': how round the corners are */
  const [round, setRound] = useState(DEFAULT_ROUND)
  const [crop, setCrop] = useState<CropRect>({ x: 0, y: 0, width: nw, height: nh })
  /** freehand outline in natural pixels; `tracing` while the finger is down */
  const [path, setPath] = useState<number[]>([])
  const [tracing, setTracing] = useState(false)
  useEffect(() => {
    if (!open || !o) return
    setCrop(o.data.crop ?? { x: 0, y: 0, width: nw, height: nh })
    setPath(o.data.clipShape ? [] : (o.data.clip ?? []))
    setMode(o.data.clipShape ?? (o.data.clip ? 'free' : 'rect'))
    setLock(o.data.clipShape ? LOCK_BY_DEFAULT.includes(o.data.clipShape) : true)
    setRound(o.data.clipRound ?? DEFAULT_ROUND)
    setTracing(false)
  }, [open, o, nw, nh])
  const pickMode = (m: 'rect' | 'free' | CropShape) => {
    setMode(m)
    if (m === 'rect' || m === 'free') return
    const l = LOCK_BY_DEFAULT.includes(m)
    setLock(l)
    if (l) setCrop((c) => fitAspect(c, shapeAspect(m)))
  }
  const box = 380
  const k = Math.min(box / nw, box / nh)
  const drag = useRef<{ kind: string; sx: number; sy: number; c0: CropRect } | null>(null)
  const area = useRef<HTMLDivElement>(null)
  const min = Math.max(8, Math.min(nw, nh) * 0.04)
  const onDown = (kind: string) => (e: React.PointerEvent) => {
    e.preventDefault()
    e.stopPropagation()
    ;(e.target as Element).setPointerCapture?.(e.pointerId)
    drag.current = { kind, sx: e.clientX, sy: e.clientY, c0: crop }
  }
  const toNatural = (e: React.PointerEvent) => {
    const r = area.current!.getBoundingClientRect()
    return [Math.max(0, Math.min(nw, (e.clientX - r.left) / k)), Math.max(0, Math.min(nh, (e.clientY - r.top) / k))]
  }
  const onFreeDown = (e: React.PointerEvent) => {
    e.preventDefault()
    ;(e.currentTarget as Element).setPointerCapture?.(e.pointerId)
    setTracing(true)
    setPath(toNatural(e))
  }
  const onMove = (e: React.PointerEvent) => {
    if (mode === 'free') {
      if (!tracing) return
      const [x, y] = toNatural(e)
      setPath((p) => {
        const lx = p[p.length - 2]
        const ly = p[p.length - 1]
        // skip points closer than ~2 screen px
        return Math.hypot((x - lx) * k, (y - ly) * k) < 2 ? p : [...p, x, y]
      })
      return
    }
    const d = drag.current
    if (!d) return
    const dx = (e.clientX - d.sx) / k
    const dy = (e.clientY - d.sy) / k
    let { x, y, width, height } = d.c0
    if (d.kind === 'move') {
      x = Math.max(0, Math.min(nw - width, x + dx))
      y = Math.max(0, Math.min(nh - height, y + dy))
    } else {
      if (d.kind.includes('l')) {
        const nx = Math.max(0, Math.min(x + width - min, x + dx))
        width += x - nx
        x = nx
      }
      if (d.kind.includes('r')) width = Math.max(min, Math.min(nw - x, width + dx))
      if (d.kind.includes('t')) {
        const ny = Math.max(0, Math.min(y + height - min, y + dy))
        height += y - ny
        y = ny
      }
      if (d.kind.includes('b')) height = Math.max(min, Math.min(nh - y, height + dy))
      if (isShape && lock) {
        // keep the shape's proportions, growing from the opposite corner
        const a = shapeAspect(mode)
        const left = d.kind.includes('l')
        const top = d.kind.includes('t')
        const ax = left ? x + width : x
        const ay = top ? y + height : y
        const maxW = Math.min(left ? ax : nw - ax, (top ? ay : nh - ay) * a)
        const w = Math.max(min, Math.min(maxW, Math.max(width, height * a)))
        const h = w / a
        x = left ? ax - w : ax
        y = top ? ay - h : ay
        width = w
        height = h
      }
    }
    setCrop({ x, y, width, height })
  }
  const onUp = () => {
    drag.current = null
    if (tracing) {
      setTracing(false)
      // too small to be a shape → start again
      if (path.length < 6 || polyArea(path) * k * k < 200) setPath([])
    }
  }
  const full = crop.x <= 0.5 && crop.y <= 0.5 && Math.abs(crop.width - nw) < 1 && Math.abs(crop.height - nh) < 1
  const shape = path.length >= 6 && !tracing
  const pts = (p: number[]) => p.map((v) => (v * k).toFixed(1)).join(' ')
  const save = () => {
    if (isShape) {
      const poly = shapePolygon(mode, crop, round).map((v) => Math.round(v * 10) / 10)
      return onSave(crop, poly, mode, mode === 'rounded' ? round : undefined)
    }
    if (mode === 'free') {
      if (!shape) return onSave(undefined)
      // crop to the shape's bounds; the shape itself hides everything outside it
      const xs = path.filter((_, i) => i % 2 === 0)
      const ys = path.filter((_, i) => i % 2 === 1)
      const x0 = Math.max(0, Math.floor(minOf(xs)))
      const y0 = Math.max(0, Math.floor(minOf(ys)))
      const x1 = Math.min(nw, Math.ceil(maxOf(xs)))
      const y1 = Math.min(nh, Math.ceil(maxOf(ys)))
      return onSave({ x: x0, y: y0, width: Math.max(1, x1 - x0), height: Math.max(1, y1 - y0) }, path.map((v) => Math.round(v * 10) / 10))
    }
    onSave(full ? undefined : crop)
  }
  const handle = (kind: string, style: React.CSSProperties) => (
    <div
      key={kind}
      onPointerDown={onDown(kind)}
      aria-label={`Crop handle ${kind}`}
      data-testid={`crop-${kind}`}
      className="absolute h-7 w-7 touch-none rounded-full border-2 border-white bg-[var(--accent)] shadow"
      style={{ ...style, transform: 'translate(-50%,-50%)' }}
    />
  )
  return (
    <GlassDialog
      open={open}
      onClose={onClose}
      title="Crop image"
      width={460}
      footer={
        <>
          <GlassButton
            className="mr-auto"
            onClick={() => {
              setCrop({ x: 0, y: 0, width: nw, height: nh })
              setPath([])
              if (mode !== 'free') setMode('rect')
            }}
          >
            Reset
          </GlassButton>
          <GlassButton onClick={onClose}>Cancel</GlassButton>
          <GlassButton variant="primary" onClick={save} disabled={mode === 'free' && tracing} data-testid="save-crop">
            Done
          </GlassButton>
        </>
      }
    >
      <div className="mb-3 flex flex-wrap items-center justify-center gap-1" role="radiogroup" aria-label="Crop shape" data-testid="crop-shapes">
        {(
          [
            { id: 'rect', label: 'Rectangle', icon: <rect x={2.5} y={4.5} width={19} height={15} rx={1} /> },
            ...CROP_SHAPES.map((c) => ({ id: c.id, label: c.label, icon: <path d={shapeIconPath(c.id, 24, 2.5)} /> })),
            { id: 'free', label: 'Freehand', icon: null },
          ] as const
        ).map((c) => (
          <button
            key={c.id}
            type="button"
            role="radio"
            aria-checked={mode === c.id}
            aria-label={c.label}
            title={c.label}
            onClick={() => pickMode(c.id)}
            className={cx('flex h-11 w-11 items-center justify-center rounded-[12px] hover:bg-[var(--hover)]', mode === c.id && 'bg-[var(--accent-soft)] text-[var(--accent-text)]')}
          >
            {c.icon ? (
              <svg width={24} height={24} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.8} strokeLinejoin="round">
                {c.icon}
              </svg>
            ) : (
              <Lasso size={20} />
            )}
          </button>
        ))}
        {isShape && (
          <GlassButton
            iconOnly
            size="sm"
            variant="ghost"
            aria-label={lock ? 'Unlock proportions' : 'Lock proportions'}
            title={lock ? 'Proportions locked — tap to stretch freely' : 'Stretch freely — tap to keep the shape’s proportions'}
            icon={lock ? <Lock size={16} /> : <LockOpen size={16} />}
            active={lock}
            onClick={() => {
              const l = !lock
              setLock(l)
              if (l) setCrop((c) => fitAspect(c, shapeAspect(mode)))
            }}
            data-testid="crop-lock"
          />
        )}
      </div>
      {mode === 'rounded' && (
        <label className="mb-3 flex items-center justify-center gap-2 text-[13px] text-[var(--text-2)]">
          Corners
          <input type="range" min={0} max={50} value={Math.round(round * 100)} onChange={(e) => setRound(Number(e.target.value) / 100)} aria-label="Corner roundness" className="w-44 accent-[var(--accent)]" />
        </label>
      )}
      <div className="flex justify-center">
        <div
          ref={area}
          className="relative touch-none select-none"
          style={{ width: nw * k, height: nh * k, cursor: mode === 'free' ? 'crosshair' : undefined }}
          onPointerDown={mode === 'free' ? onFreeDown : undefined}
          onPointerMove={onMove}
          onPointerUp={onUp}
          onPointerCancel={onUp}
          data-testid="crop-area"
        >
          {img && <img src={img.src} alt="" draggable={false} className="pointer-events-none absolute inset-0 h-full w-full" />}
          {mode !== 'free' ? (
            <>
              {/* dim outside */}
              {isShape ? (
                <svg className="pointer-events-none absolute inset-0 h-full w-full overflow-visible" data-testid="shape-crop">
                  <path d={`M0 0 H${nw * k} V${nh * k} H0 Z ${polyD(shapePolygon(mode, crop, round), k)}`} fill="rgba(0,0,0,0.5)" fillRule="evenodd" />
                  <polygon points={pts(shapePolygon(mode, crop, round))} fill="none" stroke="#fff" strokeWidth={2.5} strokeLinejoin="round" />
                  <polygon points={pts(shapePolygon(mode, crop, round))} fill="none" stroke="#1d1d1f" strokeWidth={2} strokeDasharray="6 5" strokeLinejoin="round" className="crop-ants" data-testid="crop-dash" />
                </svg>
              ) : (
                <div className="pointer-events-none absolute inset-0 bg-black/45" style={{ clipPath: `polygon(0 0,100% 0,100% 100%,0 100%,0 0, ${crop.x * k}px ${crop.y * k}px, ${crop.x * k}px ${(crop.y + crop.height) * k}px, ${(crop.x + crop.width) * k}px ${(crop.y + crop.height) * k}px, ${(crop.x + crop.width) * k}px ${crop.y * k}px, ${crop.x * k}px ${crop.y * k}px)` }} />
              )}
              <div
                onPointerDown={onDown('move')}
                data-testid="crop-frame"
                className={cx('absolute touch-none', isShape ? 'border border-dashed border-white/70' : 'border-2 border-white shadow-[0_0_0_1px_rgba(0,0,0,0.3)]')}
                style={{ left: crop.x * k, top: crop.y * k, width: crop.width * k, height: crop.height * k, cursor: 'move' }}
              />
              {handle('tl', { left: crop.x * k, top: crop.y * k })}
              {handle('tr', { left: (crop.x + crop.width) * k, top: crop.y * k })}
              {handle('bl', { left: crop.x * k, top: (crop.y + crop.height) * k })}
              {handle('br', { left: (crop.x + crop.width) * k, top: (crop.y + crop.height) * k })}
            </>
          ) : (
            <svg className="pointer-events-none absolute inset-0 h-full w-full overflow-visible" data-testid="free-crop">
              {shape && <path d={`M0 0 H${nw * k} V${nh * k} H0 Z ${polyD(path, k)}`} fill="rgba(0,0,0,0.45)" fillRule="evenodd" />}
              {path.length >= 4 && (
                <>
                  {/* marching-ants dashed outline: white under, dark dashes on top */}
                  {shape ? (
                    <polygon points={pts(path)} fill="none" stroke="#fff" strokeWidth={2.5} strokeLinejoin="round" />
                  ) : (
                    <polyline points={pts(path)} fill="none" stroke="#fff" strokeWidth={2.5} strokeLinejoin="round" strokeLinecap="round" />
                  )}
                  {shape ? (
                    <polygon points={pts(path)} fill="none" stroke="#1d1d1f" strokeWidth={2} strokeDasharray="6 5" strokeLinejoin="round" className="crop-ants" data-testid="crop-dash" />
                  ) : (
                    <polyline points={pts(path)} fill="none" stroke="#1d1d1f" strokeWidth={2} strokeDasharray="6 5" strokeLinejoin="round" className="crop-ants" data-testid="crop-dash" />
                  )}
                </>
              )}
            </svg>
          )}
        </div>
      </div>
      <p className="mt-3 text-center text-[12px] text-[var(--text-2)]">
        {mode === 'free'
          ? shape
            ? 'Draw again to redo the outline. Everything outside the dashed line is hidden.'
            : 'Draw around the part you want to keep — let go to close the shape.'
          : isShape
            ? `Drag inside to move the ${mode}, drag the corners to resize${lock ? '' : ' (stretching freely)'}.`
            : 'Drag the corners to crop, or drag inside to move the frame.'}{' '}
        The original image is kept, so you can undo the crop later.
      </p>
    </GlassDialog>
  )
}

/** largest frame with the given width/height ratio, centred inside c */
function fitAspect(c: CropRect, a: number): CropRect {
  let w = c.width
  let h = c.height
  if (w / h > a) w = h * a
  else h = w / a
  return { x: c.x + (c.width - w) / 2, y: c.y + (c.height - h) / 2, width: w, height: h }
}

function polyD(p: number[], k: number) {
  let d = ''
  for (let i = 0; i < p.length; i += 2) d += `${i ? 'L' : 'M'}${(p[i] * k).toFixed(1)} ${(p[i + 1] * k).toFixed(1)} `
  return d + 'Z'
}

function polyArea(p: number[]) {
  let a = 0
  for (let i = 0; i < p.length; i += 2) {
    const j = (i + 2) % p.length
    a += p[i] * p[j + 1] - p[j] * p[i + 1]
  }
  return Math.abs(a) / 2
}

/** Apply a new crop, keeping the image's on-screen scale. */
export function applyCrop(o: Extract<CanvasObject, { type: 'image' }>, crop: CropRect | undefined, clip?: number[], clipShape?: CropShape, clipRound?: number): Extract<CanvasObject, { type: 'image' }> {
  const cur = o.data.crop ?? { x: 0, y: 0, width: o.data.naturalWidth, height: o.data.naturalHeight }
  const next = crop ?? { x: 0, y: 0, width: o.data.naturalWidth, height: o.data.naturalHeight }
  const sx = o.width / cur.width
  const sy = o.height / cur.height
  // keep the visible content where it was: shift by the change of the crop origin
  return {
    ...o,
    x: o.x + (next.x - cur.x) * sx,
    y: o.y + (next.y - cur.y) * sy,
    width: next.width * sx,
    height: next.height * sy,
    data: { ...o.data, crop, clip: crop ? clip : undefined, clipShape: crop && clip ? clipShape : undefined, clipRound: crop && clip && clipShape === 'rounded' ? clipRound : undefined },
  }
}

/* -------------------------------- Style bar ----------------------------- */

/** unique colours, case-insensitive, keeping order */
const uniq = (cs: string[]) => cs.filter((c, i) => cs.findIndex((x) => x.toLowerCase() === c.toLowerCase()) === i)

function Opacity({ value, onChange }: { value: number; onChange: (v: number) => void }) {
  return (
    <label className="flex shrink-0 items-center gap-1.5 px-1 text-[12px] text-[var(--text-2)]">
      Opacity
      <input type="range" min={10} max={100} step={5} value={Math.round(value * 100)} onChange={(e) => onChange(Number(e.target.value) / 100)} className="w-20 accent-[var(--accent)]" aria-label="Opacity" />
    </label>
  )
}

/**
 * Quick style controls for the selected items, shown under the selection bar
 * (no need to open Properties for the common changes).
 */
export function StyleBar({ store, onCrop, onReplace, onLink }: { store: EditorStore; onCrop: (o: Extract<CanvasObject, { type: 'image' }>) => void; onReplace: (o: Extract<CanvasObject, { type: 'image' }>) => void; onLink: () => void }) {
  const selection = useStore(store, (s) => s.selection)
  const objects = useStore(store, (s) => s.objects)
  const tool = useStore(store, (s) => s.tool)
  const editing = useStore(store, (s) => s.editingTextId)
  // recolouring uses the user's own toolbar palette (active set), not a fixed list
  const inkPalette = useStore(store, (s) => s.toolOptions.palettes.ink)
  const hlPalette = useStore(store, (s) => s.toolOptions.palettes.highlighter)
  const inverted = useInvert()
  const sel = selection.map((id) => objects[id]).filter(Boolean) as CanvasObject[]
  if (!sel.length || editing || (tool !== 'select' && tool !== 'lasso')) return null
  const types = new Set(sel.map((o) => o.type))
  if (types.size !== 1) return null
  const first = sel[0]
  // invert colours: show swatches as they look on the page (highlighter ink isn't inverted)
  const highlighterOnly = first.type === 'stroke' && sel.every((o) => o.type === 'stroke' && o.data.tool === 'highlighter')
  const show = (c: string) => (inverted && !highlighterOnly && first.type !== 'comment' ? invertColor(c) : c)
  const SWATCHES = uniq(first.type === 'stroke' && sel.every((o) => o.type === 'stroke' && o.data.tool === 'highlighter') ? hlPalette : inkPalette)
  const commit = (fn: (o: CanvasObject) => CanvasObject | null) => store.getState().commit(sel.map(fn).filter((o): o is CanvasObject => !!o))
  const linkBtn = <GlassButton iconOnly size="sm" aria-label={first.link ? 'Edit link' : 'Add link'} title="Link" icon={<Link2 size={17} />} active={!!first.link} onClick={onLink} />

  let body: ReactNode = null
  if (first.type === 'shape') {
    const d = first.data
    const hasFill = d.kind !== 'line' && d.kind !== 'arrow'
    body = (
      <>
        <span className="shrink-0 px-1 text-[12px] text-[var(--text-2)]">Line</span>
        <ColorSwatches nowrap display={show} size={24} colors={SWATCHES} value={d.stroke} onChange={(c) => commit((o) => (o.type === 'shape' ? { ...o, data: { ...o.data, stroke: c } } : null))} />
        {hasFill && (
          <>
            <ToolbarDivider />
            <span className="shrink-0 px-1 text-[12px] text-[var(--text-2)]">Fill</span>
            <ColorSwatches nowrap display={show} size={24} allowNone colors={SWATCHES} value={d.fill} onChange={(c) => commit((o) => (o.type === 'shape' ? { ...o, data: { ...o.data, fill: c } } : null))} />
          </>
        )}
        <ToolbarDivider />
        {[2, 4, 8].map((w) => (
          <button
            key={w}
            aria-label={`Line width ${w}`}
            aria-pressed={d.strokeWidth === w}
            onClick={() => commit((o) => (o.type === 'shape' ? { ...o, data: { ...o.data, strokeWidth: w } } : null))}
            className={cx('glass-control flex h-9 w-9 shrink-0 items-center justify-center rounded-[10px]', d.strokeWidth === w && 'bg-[var(--accent-soft)]')}
          >
            <span className="block w-5 rounded-full bg-current" style={{ height: Math.min(8, w) }} />
          </button>
        ))}
        <GlassButton
          iconOnly
          size="sm"
          aria-label="Dashed line"
          icon={<SquareDashed size={17} />}
          active={!!d.dash}
          onClick={() => commit((o) => (o.type === 'shape' ? { ...o, data: { ...o.data, dash: !d.dash } } : null))}
        />
        {sel.every((o) => o.type === 'shape' && o.data.kind === 'rect') && (
          <label className="flex shrink-0 items-center gap-1.5 px-1 text-[12px] text-[var(--text-2)]">
            Corners
            <input
              type="range"
              min={0}
              max={60}
              value={d.radius ?? 6}
              aria-label="Corner roundness"
              onChange={(e) => {
                const r = Number(e.target.value)
                commit((o) => (o.type === 'shape' && o.data.kind === 'rect' ? { ...o, data: { ...o.data, radius: r } } : null))
              }}
              className="w-20 accent-[var(--accent)]"
            />
          </label>
        )}
        <Opacity value={d.opacity ?? 1} onChange={(v) => commit((o) => (o.type === 'shape' ? { ...o, data: { ...o.data, opacity: v } } : null))} />
      </>
    )
  } else if (first.type === 'image') {
    body = (
      <>
        {sel.length === 1 && (
          <>
            <GlassButton size="sm" variant="glass" icon={<Crop size={16} />} onClick={() => onCrop(first)} data-testid="crop-image">
              Crop
            </GlassButton>
            <GlassButton size="sm" variant="glass" icon={<ImageUp size={16} />} onClick={() => onReplace(first)}>
              Replace
            </GlassButton>
          </>
        )}
        <Opacity value={first.data.opacity ?? 1} onChange={(v) => commit((o) => (o.type === 'image' ? { ...o, data: { ...o.data, opacity: v } } : null))} />
      </>
    )
  } else if (first.type === 'stroke') {
    body = (
      <>
        <ColorSwatches nowrap display={show} size={24} colors={SWATCHES} value={first.data.color} onChange={(c) => commit((o) => (o.type === 'stroke' ? { ...o, data: { ...o.data, color: c } } : null))} />
      </>
    )
  } else if (first.type === 'text') {
    const d = first.data
    const setText = (patch: { font?: FontKey; fontSize?: number; color?: string }) =>
      commit((o) => {
        if (o.type !== 'text') return null
        const data = { ...o.data, ...patch }
        return { ...o, data, height: measureTextHeight(data, o.width) }
      })
    body = (
      <>
        <select aria-label="Selected text font" className="field h-9 min-h-9 w-[120px] shrink-0 py-0 text-[13px]" value={d.font ?? 'sans'} style={{ fontFamily: fontStack(d.font) }} onChange={(e) => setText({ font: e.target.value as FontKey })}>
          {(Object.keys(FONTS) as FontKey[]).map((k) => (
            <option key={k} value={k} style={{ fontFamily: fontStack(k) }}>
              {FONTS[k].label}
            </option>
          ))}
        </select>
        <div className="flex shrink-0 items-center rounded-[10px] bg-[var(--hover)]">
          <button aria-label="Smaller selected text" className="flex h-9 w-8 items-center justify-center" onClick={() => setText({ fontSize: Math.max(8, d.fontSize - 2) })}>
            <Minus size={15} />
          </button>
          <span className="w-7 text-center text-[13px] tabular-nums" data-testid="selected-text-size">
            {d.fontSize}
          </span>
          <button aria-label="Larger selected text" className="flex h-9 w-8 items-center justify-center" onClick={() => setText({ fontSize: Math.min(120, d.fontSize + 2) })}>
            <Plus size={15} />
          </button>
        </div>
        <ColorSwatches nowrap display={show} size={24} colors={SWATCHES} value={d.color} onChange={(c) => setText({ color: c })} />
      </>
    )
  } else if (first.type === 'comment') {
    body = <ColorSwatches nowrap display={show} size={24} colors={['#ffcc00', '#ff9500', '#ff3b30', '#34c759', '#0a84ff', '#bf5af2']} value={first.data.color} onChange={(c) => commit((o) => (o.type === 'comment' ? { ...o, data: { ...o.data, color: c } } : null))} />
  } else return null

  return (
    <GlassToolbar className="anim-pop no-scrollbar max-w-[calc(100vw-24px)] overflow-x-auto" aria-label="Style" data-testid="style-bar">
      {body}
      {first.type !== 'comment' && (
        <>
          <ToolbarDivider />
          {linkBtn}
        </>
      )}
    </GlassToolbar>
  )
}
