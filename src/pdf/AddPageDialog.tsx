/* Add pages: background (paper template or a copy of this page's PDF background),
 * size (same as this page or a standard paper), orientation, where, and how many. */
import { useEffect, useState } from 'react'
import { Minus, Plus } from 'lucide-react'
import type { DocPage, OrbitDocument, PageTemplate } from '../db/types'
import { GlassButton, GlassDialog, GlassSegmentedControl } from '../components/glass'
import { cx, newId } from '../lib/util'
import { PAPER_SIZES, describeSize, paperSize } from './pageSizes'
import { PageThumb } from './PageThumb'

type Bg = PageTemplate | 'same'
type Where = 'after' | 'before' | 'end'

export interface NewPagesPlan {
  pages: DocPage[]
  /** insert at this index in doc.pages */
  at: number
}

export function AddPageDialog({ open, onClose, doc, index, onAdd }: { open: boolean; onClose: () => void; doc: OrbitDocument; index: number; onAdd: (plan: NewPagesPlan) => void }) {
  const cur = doc.pages[index] ?? doc.pages[doc.pages.length - 1]
  const [bg, setBg] = useState<Bg>('lined')
  const [size, setSize] = useState('same')
  const [landscape, setLandscape] = useState(false)
  const [where, setWhere] = useState<Where>('after')
  const [count, setCount] = useState(1)
  useEffect(() => {
    if (!open) return
    setCount(1)
    setWhere('after')
  }, [open])

  const curW = cur?.width ?? 595
  const curH = cur?.height ?? 842
  const curRot = cur?.rotation ?? 0
  const sameBg = bg === 'same'
  // a copy of a PDF page keeps that page's own size
  const sizeLocked = sameBg && cur?.source.kind === 'pdf'
  let w: number
  let h: number
  if (sizeLocked || size === 'same') {
    w = curW
    h = curH
  } else {
    const p = paperSize(size)
    w = landscape ? p.h : p.w
    h = landscape ? p.w : p.h
  }
  const template: PageTemplate = sameBg ? (cur?.source.kind === 'template' ? cur.source.template : 'blank') : bg

  const add = () => {
    const pages: DocPage[] = Array.from({ length: count }, () =>
      sameBg && cur?.source.kind === 'pdf'
        ? { id: newId(), source: { ...cur.source }, width: curW, height: curH, rotation: curRot }
        : { id: newId(), source: { kind: 'template', template }, width: w, height: h, rotation: 0 },
    )
    const at = where === 'before' ? index : where === 'after' ? index + 1 : doc.pages.length
    onAdd({ pages, at })
  }

  const bgOption = (v: Bg, label: string, preview: React.ReactNode) => (
    <button
      key={v}
      onClick={() => setBg(v)}
      aria-pressed={bg === v}
      aria-label={`Background ${label}`}
      className={cx('glass-control flex flex-col items-center gap-1.5 rounded-[14px] border p-2 text-[12px] font-medium', bg === v ? 'border-[var(--accent)] bg-[var(--accent-soft)]' : 'hairline')}
    >
      <span className="flex h-16 w-12 items-center justify-center overflow-hidden rounded-[4px] border border-black/10 bg-white shadow-sm">{preview}</span>
      {label}
    </button>
  )

  return (
    <GlassDialog
      open={open}
      onClose={onClose}
      title="Add pages"
      width={560}
      footer={
        <>
          <GlassButton onClick={onClose}>Cancel</GlassButton>
          <GlassButton variant="primary" icon={<Plus size={17} />} onClick={add} data-testid="add-pages-confirm">
            Add {count} page{count === 1 ? '' : 's'}
          </GlassButton>
        </>
      }
    >
      <div className="flex flex-col gap-4" data-testid="add-pages">
        <Group label="Background">
          <div className="grid grid-cols-6 gap-2">
            {cur && bgOption('same', 'Same as this', <PageThumb doc={doc} page={cur} className="h-full w-full object-cover" />)}
            {(['blank', 'lined', 'dotted', 'grid', 'cornell'] as PageTemplate[]).map((t) => bgOption(t, t[0].toUpperCase() + t.slice(1), <TemplatePreview t={t} />))}
          </div>
          {sameBg && cur?.source.kind === 'pdf' && <p className="mt-1.5 text-[12px] text-[var(--text-2)]">A clean copy of this page’s PDF background — without your writing.</p>}
        </Group>

        <Group label="Size">
          <div className={cx('flex flex-wrap gap-1.5', sizeLocked && 'pointer-events-none opacity-45')} role="radiogroup" aria-label="Page size">
            {[{ id: 'same', label: 'Same as this page', hint: describeSize(curW, curH) }, ...PAPER_SIZES].map((s) => (
              <button
                key={s.id}
                role="radio"
                aria-checked={size === s.id}
                onClick={() => {
                  setSize(s.id)
                  if (s.id === 'slide') setLandscape(true)
                }}
                className={cx('glass-control flex flex-col items-start rounded-[12px] border px-3 py-1.5 text-left', size === s.id ? 'border-[var(--accent)] bg-[var(--accent-soft)]' : 'hairline')}
              >
                <span className="text-[13px] font-semibold">{s.label}</span>
                <span className="text-[11px] text-[var(--text-2)]">{s.hint}</span>
              </button>
            ))}
          </div>
          {sizeLocked && <p className="mt-1.5 text-[12px] text-[var(--text-2)]">Copies keep the PDF page’s own size.</p>}
        </Group>

        <div className="flex flex-wrap items-end gap-4">
          <Group label="Orientation">
            <GlassSegmentedControl
              size="sm"
              label="Orientation"
              value={landscape ? 'landscape' : 'portrait'}
              onChange={(v) => setLandscape(v === 'landscape')}
              options={[
                { value: 'portrait', label: 'Portrait', disabled: size === 'same' || sizeLocked },
                { value: 'landscape', label: 'Landscape', disabled: size === 'same' || sizeLocked },
              ]}
            />
          </Group>
          <Group label="Where">
            <GlassSegmentedControl
              size="sm"
              label="Where"
              value={where}
              onChange={setWhere}
              options={[
                { value: 'before', label: 'Before this page' },
                { value: 'after', label: 'After this page' },
                { value: 'end', label: 'At the end' },
              ]}
            />
          </Group>
          <Group label="How many">
            <div className="flex items-center gap-1">
              <GlassButton iconOnly size="sm" variant="glass" aria-label="Fewer pages" icon={<Minus size={15} />} disabled={count <= 1} onClick={() => setCount((c) => Math.max(1, c - 1))} />
              <span className="w-8 text-center text-[15px] font-semibold tabular-nums" data-testid="add-count">
                {count}
              </span>
              <GlassButton iconOnly size="sm" variant="glass" aria-label="More pages" icon={<Plus size={15} />} disabled={count >= 20} onClick={() => setCount((c) => Math.min(20, c + 1))} />
            </div>
          </Group>
        </div>
        <p className="text-[12px] text-[var(--text-3)]">
          New page: {describeSize(w, h)} · {sameBg ? 'same background' : template}. The original PDF is never modified.
        </p>
      </div>
    </GlassDialog>
  )
}

function TemplatePreview({ t }: { t: PageTemplate }) {
  const c = '#b8c4d6'
  return (
    <svg viewBox="0 0 48 64" className="h-full w-full">
      {t === 'lined' && [14, 22, 30, 38, 46, 54].map((y) => <line key={y} x1={5} x2={43} y1={y} y2={y} stroke={c} strokeWidth={1} />)}
      {t === 'grid' &&
        [8, 16, 24, 32, 40, 48, 56].map((v) => (
          <g key={v}>
            <line x1={0} x2={48} y1={v} y2={v} stroke={c} strokeWidth={0.7} />
            {v < 48 && <line y1={0} y2={64} x1={v} x2={v} stroke={c} strokeWidth={0.7} />}
          </g>
        ))}
      {t === 'dotted' && [8, 16, 24, 32, 40].flatMap((x) => [8, 16, 24, 32, 40, 48, 56].map((y) => <circle key={`${x}-${y}`} cx={x} cy={y} r={0.9} fill={c} />))}
      {t === 'cornell' && (
        <g stroke={c}>
          {[16, 21, 26, 31, 36, 41, 46].map((y) => <line key={y} x1={17} x2={44} y1={y} y2={y} strokeWidth={0.6} />)}
          <line x1={3} x2={45} y1={8} y2={8} strokeWidth={1.2} />
          <line x1={14} x2={14} y1={8} y2={51} strokeWidth={1.2} />
          <line x1={3} x2={45} y1={51} y2={51} strokeWidth={1.2} />
        </g>
      )}
    </svg>
  )
}

/** A titled group of controls (a <div>, so buttons inside keep their own names). */
function Group({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div role="group" aria-label={label}>
      <div className="mb-1.5 text-[13px] font-medium text-[var(--text-2)]">{label}</div>
      {children}
    </div>
  )
}
