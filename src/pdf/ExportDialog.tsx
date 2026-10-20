import { useRef, useState } from 'react'
import type { OrbitDocument } from '../db/types'
import { GlassButton, GlassDialog, ProgressBar, toast } from '../components/glass'
import { exportDocumentPdf } from './export'
import { useCanvasLiveData } from '../canvas/useCanvasLiveData'
import { paperStyle } from '../canvas/paper'
import type { CanvasData } from '../canvas/context'
import { cx, downloadBlob } from '../lib/util'

const noop = () => {}

export function ExportDialog({ open, onClose, doc, beforeExport }: { open: boolean; onClose: () => void; doc: OrbitDocument; beforeExport?: () => Promise<void> | void }) {
  const [mode, setMode] = useState<'vector' | 'flatten'>('vector')
  const [busy, setBusy] = useState(false)
  const [progress, setProgress] = useState(0)
  const signal = useRef({ cancelled: false })
  const live = useCanvasLiveData()

  const run = async () => {
    setBusy(true)
    setProgress(0)
    signal.current = { cancelled: false }
    try {
      await beforeExport?.()
      const data: CanvasData = {
        ...live,
        paper: paperStyle(doc.paper, false),
        interactive: false,
        actions: {
          toggleTask: noop,
          openTask: noop,
          openDocument: noop,
          openProject: noop,
          openGoal: noop,
          openNote: noop,
          openPlanner: noop,
          toggleHabit: noop,
          toggleFocus: noop,
          toggleChecklistItem: noop,
        },
      }
      const bytes = await exportDocumentPdf(doc, data, { mode, signal: signal.current, onProgress: (d, t) => setProgress(d / t) })
      const name = `${doc.title.replace(/[\\/:*?"<>|]+/g, '-')}${mode === 'flatten' ? ' (flattened)' : ''}.pdf`
      downloadBlob(new Blob([bytes as BlobPart], { type: 'application/pdf' }), name)
      toast('PDF exported. Your editable copy in Orbit is unchanged.', 'success')
      onClose()
    } catch (e) {
      const msg = (e as Error).message
      if (msg !== 'Export cancelled') toast(`Export failed: ${msg}`, 'error')
    } finally {
      setBusy(false)
    }
  }

  const opt = (m: 'vector' | 'flatten', title: string, body: string) => (
    <button
      onClick={() => setMode(m)}
      aria-pressed={mode === m}
      className={cx('glass-control flex flex-col items-start gap-1 rounded-[16px] border p-3 text-left', mode === m ? 'border-[var(--accent)] bg-[var(--accent-soft)]' : 'hairline')}
    >
      <span className="text-[14px] font-semibold">{title}</span>
      <span className="text-[12px] leading-snug text-[var(--text-2)]">{body}</span>
    </button>
  )

  return (
    <GlassDialog
      open={open}
      onClose={busy ? () => (signal.current.cancelled = true) : onClose}
      title="Export PDF"
      width={520}
      footer={
        busy ? (
          <GlassButton onClick={() => (signal.current.cancelled = true)}>Cancel</GlassButton>
        ) : (
          <>
            <GlassButton onClick={onClose}>Cancel</GlassButton>
            <GlassButton variant="primary" onClick={run} data-testid="export-run">
              Export
            </GlassButton>
          </>
        )
      }
    >
      {busy ? (
        <div className="flex flex-col gap-3 py-8">
          <div className="text-center text-[14px]">Exporting {doc.pages.length} pages…</div>
          <ProgressBar value={progress} />
        </div>
      ) : (
        <div className="flex flex-col gap-2">
          {opt(
            'vector',
            'Standard (recommended)',
            'Original pages kept exactly as imported. Handwriting, highlights, shapes and images are added as sharp vectors; text boxes, sticky notes and widgets are added as high-resolution images.',
          )}
          {opt('flatten', 'Flattened', 'Every page becomes a single 200-dpi image. Most compatible with other apps, but larger and text is not selectable.')}
          <p className="mt-2 text-[12px] text-[var(--text-3)]">Exports a new file. The imported original and your editable annotations in Orbit are never overwritten.</p>
        </div>
      )}
    </GlassDialog>
  )
}
