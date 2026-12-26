/* Export / share / print / present a document.
 * Step 1: choose pages, what to include, format. Step 2 (after building): Download, Share, Print, Open.
 * Building first keeps Share/Print working on iPad, where Safari only allows them right after a tap. */
import { useEffect, useMemo, useRef, useState } from 'react'
import { zipSync } from 'fflate'
import { Download, ExternalLink, MonitorPlay, Printer, Share2 } from 'lucide-react'
import type { OrbitDocument } from '../db/types'
import { GlassButton, GlassDialog, GlassSegmentedControl, ProgressBar, toast } from '../components/glass'
import { GlassSwitch as Toggle } from '../components/glass/Switch'
import { canvasToBytes, exportDocumentPdf, renderPageImage } from './export'
import { useCanvasLiveData } from '../canvas/useCanvasLiveData'
import { paperStyle } from '../canvas/paper'
import type { CanvasData } from '../canvas/context'
import { cx, downloadBlob, formatBytes } from '../lib/util'
import { db } from '../db/db'

const noop = () => {}
type Range = 'all' | 'current' | 'custom' | 'selected' | 'flagged'
type Format = 'pdf' | 'png' | 'orbit'
export interface PresentOptions {
  pageIds: string[]
  annotations: boolean
  background: boolean
  start: number
}

/** "1-3, 5, 8-" → 0-based page indexes (in order, no duplicates); null if invalid */
export function parseRange(text: string, count: number): number[] | null {
  const out: number[] = []
  const parts = text.split(/[,;]+/).map((t) => t.trim()).filter(Boolean)
  if (!parts.length) return null
  for (const part of parts) {
    const m = part.match(/^(\d+)?\s*[-–—]\s*(\d+)?$/)
    let a: number
    let b: number
    if (m && (m[1] || m[2])) {
      a = m[1] ? Number(m[1]) : 1
      b = m[2] ? Number(m[2]) : count
    } else if (/^\d+$/.test(part)) a = b = Number(part)
    else return null
    if (a < 1 || b < 1 || a > count || b > count) return null
    const [lo, hi] = a <= b ? [a, b] : [b, a]
    for (let i = lo; i <= hi; i++) if (!out.includes(i - 1)) out.push(i - 1)
  }
  return out
}

const isAppleTouch = () => /iPad|iPhone|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)

export function ExportDialog({
  open,
  onClose,
  doc,
  currentIndex = 0,
  selectedIds,
  beforeExport,
  onPresent,
}: {
  open: boolean
  onClose: () => void
  doc: OrbitDocument
  currentIndex?: number
  /** pages picked in the sidebar (offers "Selected pages") */
  selectedIds?: string[] | null
  beforeExport?: () => Promise<void> | void
  onPresent?: (o: PresentOptions) => void
}) {
  const flaggedIdx = useMemo(() => doc.pages.map((p, i) => (p.flagged ? i : -1)).filter((i) => i >= 0), [doc.pages])
  const [range, setRange] = useState<Range>('all')
  const [custom, setCustom] = useState('')
  const [format, setFormat] = useState<Format>('orbit')
  const [mode, setMode] = useState<'vector' | 'flatten'>('vector')
  const [annotations, setAnnotations] = useState(true)
  const [background, setBackground] = useState(true)
  const [busy, setBusy] = useState(false)
  const [progress, setProgress] = useState(0)
  const [result, setResult] = useState<File | null>(null)
  const signal = useRef({ cancelled: false })
  const live = useCanvasLiveData()

  useEffect(() => {
    if (!open) return
    setRange(selectedIds?.length ? 'selected' : 'all')
    setCustom('')
    setResult(null)
    setBusy(false)
    setAnnotations(true)
    setBackground(true)
  }, [open, selectedIds])

  const n = doc.pages.length
  const indexes: number[] | null = (() => {
    switch (range) {
      case 'all':
        return doc.pages.map((_, i) => i)
      case 'current':
        return [Math.min(currentIndex, n - 1)]
      case 'custom':
        return parseRange(custom, n)
      case 'selected':
        return doc.pages.map((p, i) => (selectedIds?.includes(p.id) ? i : -1)).filter((i) => i >= 0)
      case 'flagged':
        return flaggedIdx
    }
  })()
  const nothing = !annotations && !background
  const valid = !!indexes?.length && !nothing

  const subDoc = (): OrbitDocument => ({ ...doc, pages: indexes!.map((i) => doc.pages[i]) })
  const label = () => {
    if (range === 'all') return ''
    const idx = indexes!
    if (idx.length === 1) return ` (p. ${idx[0] + 1})`
    return ` (${idx.length} pages)`
  }
  const safeName = (s: string) => s.replace(/[\\/:*?"<>|]+/g, '-')

  const canvasData = (): CanvasData => ({
    ...live,
    paper: paperStyle(doc.paper, false),
    interactive: false,
    actions: { toggleTask: noop, openTask: noop, openDocument: noop, openProject: noop, openGoal: noop, openNote: noop, openPlanner: noop, toggleHabit: noop, toggleFocus: noop, toggleChecklistItem: noop },
  })

  const build = async () => {
    if (!valid) return
    setBusy(true)
    setProgress(0)
    signal.current = { cancelled: false }
    try {
      await beforeExport?.()
      const d = subDoc()
      const base = safeName(doc.title) + label() + (!background ? ' (annotations only)' : !annotations ? ' (clean)' : '')
      let file: File
      if (format === 'orbit') {
        // the whole notebook as "<title>.orbit": chat apps pass it on untouched, Orbit opens it fully editable
        const { exportOrbitFile } = await import('../import/orbitFile')
        file = await exportOrbitFile((await db.documents.get(doc.id)) ?? doc, (f) => setProgress(f))
      } else if (format === 'pdf') {
        const bytes = await exportDocumentPdf(d, canvasData(), { mode, annotations, background, signal: signal.current, onProgress: (a, t) => setProgress(a / t) })
        file = new File([bytes as BlobPart], `${base}${mode === 'flatten' ? ' (flattened)' : ''}.pdf`, { type: 'application/pdf' })
      } else {
        const images: Array<{ name: string; bytes: Uint8Array }> = []
        for (let i = 0; i < d.pages.length; i++) {
          if (signal.current.cancelled) throw new Error('Export cancelled')
          const c = await renderPageImage(d, d.pages[i], canvasData(), 200 / 72, { annotations, background })
          images.push({ name: `${safeName(doc.title)} - page ${indexes![i] + 1}.png`, bytes: await canvasToBytes(c, 'image/png') })
          setProgress((i + 1) / d.pages.length)
        }
        if (images.length === 1) file = new File([images[0].bytes as BlobPart], images[0].name, { type: 'image/png' })
        else file = new File([zipSync(Object.fromEntries(images.map((im) => [im.name, im.bytes])), { level: 0 }) as BlobPart], `${base} (images).zip`, { type: 'application/zip' })
      }
      setResult(file)
    } catch (e) {
      const msg = (e as Error).message
      if (msg !== 'Export cancelled') toast(`Export failed: ${msg}`, 'error')
    } finally {
      setBusy(false)
    }
  }

  const canShare = !!result && typeof navigator.canShare === 'function' && navigator.canShare({ files: [result] })
  const share = async () => {
    if (!result) return
    try {
      await navigator.share({ files: [result], title: doc.title })
    } catch (e) {
      if ((e as Error).name !== 'AbortError') toast('Sharing isn’t available here — use Download instead.', 'error')
    }
  }
  const print = async () => {
    if (!result) return
    // Safari on iPad can't print a PDF from inside the page: its share sheet has Print
    if (isAppleTouch() && canShare) return share()
    const url = URL.createObjectURL(result)
    const frame = document.createElement('iframe')
    frame.style.cssText = 'position:fixed;right:0;bottom:0;width:1px;height:1px;border:0;opacity:0'
    frame.src = url
    frame.onload = () => {
      try {
        frame.contentWindow?.focus()
        frame.contentWindow?.print()
      } catch {
        window.open(url, '_blank')
      }
      setTimeout(() => {
        frame.remove()
        URL.revokeObjectURL(url)
      }, 60_000)
    }
    document.body.appendChild(frame)
  }
  const openTab = () => {
    if (!result) return
    const url = URL.createObjectURL(result)
    window.open(url, '_blank')
    setTimeout(() => URL.revokeObjectURL(url), 60_000)
  }

  const rangeBtn = (v: Range, text: string, sub?: string) => (
    <button
      key={v}
      role="radio"
      aria-checked={range === v}
      onClick={() => setRange(v)}
      className={cx('glass-control flex flex-col items-start rounded-[12px] border px-3 py-1.5 text-left', range === v ? 'border-[var(--accent)] bg-[var(--accent-soft)]' : 'hairline')}
    >
      <span className="text-[13px] font-semibold">{text}</span>
      {sub && <span className="text-[11px] text-[var(--text-2)]">{sub}</span>}
    </button>
  )

  return (
    <GlassDialog
      open={open}
      onClose={busy ? () => (signal.current.cancelled = true) : onClose}
      title={result ? 'Ready' : 'Export & share'}
      width={560}
      footer={
        busy ? (
          <GlassButton onClick={() => (signal.current.cancelled = true)}>Cancel</GlassButton>
        ) : result ? (
          <>
            <GlassButton className="mr-auto" onClick={() => setResult(null)}>
              Back
            </GlassButton>
            <GlassButton onClick={onClose} data-testid="export-close">
              Close
            </GlassButton>
          </>
        ) : (
          <>
            {onPresent && (
              <GlassButton
                className="mr-auto"
                variant="glass"
                icon={<MonitorPlay size={17} />}
                disabled={!valid}
                onClick={() => onPresent({ pageIds: indexes!.map((i) => doc.pages[i].id), annotations, background, start: 0 })}
                data-testid="export-present"
              >
                Present
              </GlassButton>
            )}
            <GlassButton onClick={onClose}>Cancel</GlassButton>
            <GlassButton variant="primary" onClick={build} disabled={!valid} data-testid="export-run">
              Export
            </GlassButton>
          </>
        )
      }
    >
      {busy ? (
        <div className="flex flex-col gap-3 py-8">
          <div className="text-center text-[14px]">
            Preparing {indexes?.length ?? 0} page{indexes?.length === 1 ? '' : 's'}…
          </div>
          <ProgressBar value={progress} />
        </div>
      ) : result ? (
        <div className="flex flex-col gap-3" data-testid="export-ready">
          <div className="rounded-[14px] bg-[var(--hover)] px-3 py-2.5 text-[14px]">
            <div className="truncate font-semibold" data-testid="export-filename">
              {result.name}
            </div>
            <div className="text-[12px] text-[var(--text-2)]">{formatBytes(result.size)} · your editable copy in Samut is unchanged</div>
          </div>
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
            <GlassButton
              variant="primary"
              icon={<Download size={17} />}
              onClick={() => {
                downloadBlob(result, result.name)
                toast('Saved to your downloads.', 'success')
              }}
              data-testid="export-download"
            >
              Download
            </GlassButton>
            <GlassButton variant="glass" icon={<Share2 size={17} />} disabled={!canShare} title={canShare ? 'AirDrop, Files, Mail…' : 'Sharing isn’t supported in this browser'} onClick={share} data-testid="export-share">
              Share…
            </GlassButton>
            <GlassButton variant="glass" icon={<Printer size={17} />} disabled={result.type !== 'application/pdf'} onClick={print} data-testid="export-print">
              Print
            </GlassButton>
            <GlassButton variant="glass" icon={<ExternalLink size={17} />} onClick={openTab}>
              Open
            </GlassButton>
          </div>
        </div>
      ) : (
        <div className="flex flex-col gap-4" data-testid="export-options">
          <Group label="Pages">
            <div className="flex flex-wrap gap-1.5" role="radiogroup" aria-label="Pages">
              {rangeBtn('all', 'All pages', `${n}`)}
              {rangeBtn('current', 'This page', `page ${Math.min(currentIndex, n - 1) + 1}`)}
              {rangeBtn('custom', 'Range…', 'e.g. 1-3, 5')}
              {!!selectedIds?.length && rangeBtn('selected', 'Selected', `${selectedIds.length}`)}
              {flaggedIdx.length > 0 && rangeBtn('flagged', 'Flagged', `${flaggedIdx.length}`)}
            </div>
            {range === 'custom' && (
              <input
                autoFocus
                className={cx('field mt-2', custom && !indexes && 'border-[var(--danger)]')}
                placeholder={`e.g. 1-3, 5, 8-${n}`}
                value={custom}
                onChange={(e) => setCustom(e.target.value)}
                aria-label="Page range"
                inputMode="numeric"
              />
            )}
            {range === 'custom' && custom && !indexes && <p className="mt-1 text-[12px] text-[var(--danger)]">Use page numbers 1–{n}, like 1-3, 5.</p>}
          </Group>

          <Group label="Include">
            <div className="flex flex-col divide-y divide-[var(--separator)] rounded-[14px] bg-[var(--hover)] px-3">
              <label className="flex items-center justify-between gap-3 py-2.5 text-[14px]">
                <span>
                  Annotations
                  <span className="block text-[12px] text-[var(--text-2)]">Handwriting, highlights, shapes, text, images, stickers</span>
                </span>
                <Toggle label="Include annotations" checked={annotations} onChange={setAnnotations} />
              </label>
              <label className="flex items-center justify-between gap-3 py-2.5 text-[14px]">
                <span>
                  Page background
                  <span className="block text-[12px] text-[var(--text-2)]">The PDF page or paper lines — off gives your writing on plain white</span>
                </span>
                <Toggle label="Include page background" checked={background} onChange={setBackground} />
              </label>
            </div>
            {nothing && <p className="mt-1 text-[12px] text-[var(--danger)]">Turn on at least one.</p>}
          </Group>

          <div className="flex flex-wrap items-end gap-4">
            <Group label="Format">
              <GlassSegmentedControl
                size="sm"
                label="Format"
                value={format}
                onChange={setFormat}
                options={[
                  { value: 'orbit', label: 'Samut file' },
                  { value: 'pdf', label: 'PDF' },
                  { value: 'png', label: 'Images (PNG)' },
                ]}
              />
            </Group>
            {format === 'orbit' && (
              <div className="max-w-[340px] text-[12px] text-[var(--text-2)]" data-testid="orbit-file-note">
                “….orbit”: the whole notebook (pages, writing, recordings). Send it in LINE, AirDrop or Files and open it in Samut, fully editable. Choose PDF for apps that aren’t Samut.
              </div>
            )}
            {format === 'pdf' && (
              <Group label="Quality">
                <GlassSegmentedControl
                  size="sm"
                  label="Quality"
                  value={mode}
                  onChange={setMode}
                  options={[
                    { value: 'vector', label: 'Standard', title: 'Original pages kept; ink as sharp vectors' },
                    { value: 'flatten', label: 'Flattened', title: 'Each page one image — most compatible' },
                  ]}
                />
              </Group>
            )}
          </div>
          <p className="text-[12px] text-[var(--text-3)]">
            {format === 'png'
              ? 'One image per page (several pages come as a .zip).'
              : mode === 'vector'
                ? 'Standard keeps the original pages exactly and adds your ink as sharp vectors; text stays selectable.'
                : 'Flattened turns every page into one 200-dpi image — opens anywhere, but text isn’t selectable.'}{' '}
            The imported original is never overwritten.
          </p>
        </div>
      )}
    </GlassDialog>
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
