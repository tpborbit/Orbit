/* New notebook, as on the iPad (ShellNewNotebook): title, page style, paper, size, landscape, pages, location. */
import { useEffect, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { Check, Minus, Plus } from 'lucide-react'
import { db } from '../../db/db'
import { getSettings } from '../../db/repo'
import type { OrbitDocument, PageTemplate, PaperColor } from '../../db/types'
import { PaperField, PaperGroup, PaperSegmented, PaperSheet, PaperToggle } from '../../app/paper'
import { PAPER_SIZES, paperSize } from '../../pdf/pageSizes'
import { LocationPicker } from '../folders/folders'
import { newId, nowIso } from '../../lib/util'

const STYLES: PageTemplate[] = ['blank', 'lined', 'dotted', 'grid', 'cornell']

export function NewNotebook({ open, folder, onClose }: { open: boolean; folder: string; onClose: () => void }) {
  const nav = useNavigate()
  const [title, setTitle] = useState('')
  const [template, setTemplate] = useState<PageTemplate>('lined')
  const [paper, setPaper] = useState<PaperColor>('white')
  const [size, setSize] = useState('a4')
  const [landscape, setLandscape] = useState(false)
  const [count, setCount] = useState(10)
  const [folderId, setFolderId] = useState(folder)
  useEffect(() => {
    if (!open) return
    setTitle('')
    setFolderId(folder)
    void getSettings().then((s) => setPaper(s.defaultPaper.color === 'transparent' ? 'white' : s.defaultPaper.color))
  }, [open, folder])
  const create = async () => {
    const s = paperSize(size)
    const [w, h] = landscape ? [s.h, s.w] : [s.w, s.h]
    const now = nowIso()
    const doc: OrbitDocument = {
      id: newId(),
      title: title.trim() || 'Untitled notebook',
      kind: 'notebook',
      pages: Array.from({ length: Math.max(1, Math.min(200, count)) }, () => ({ id: newId(), source: { kind: 'template' as const, template }, width: w, height: h, rotation: 0 })),
      favorite: false,
      paper,
      isPlanner: false,
      folderId: folderId || undefined,
      createdAt: now,
      updatedAt: now,
    }
    await db.documents.add(doc)
    onClose()
    nav(`/doc/${doc.id}`)
  }
  const step = (by: number) => setCount((c) => Math.max(1, Math.min(200, c + by)))
  return (
    <PaperSheet open={open} onClose={onClose} title="New notebook" width={520} confirm={{ label: 'Create', onClick: () => void create(), testid: 'create-notebook' }} testid="new-notebook">
      <PaperField value={title} onChange={(e) => setTitle(e.target.value)} placeholder="Title" aria-label="Title" autoCapitalize="sentences" />
      <PaperGroup title="Page style">
        <div className="pp-row">
          <PaperSegmented value={template} onChange={setTemplate} label="Page style" options={STYLES.map((t) => ({ value: t, label: t[0].toUpperCase() + t.slice(1) }))} />
        </div>
      </PaperGroup>
      <PaperGroup title="Paper">
        <div className="pp-row">
          <PaperSegmented
            value={paper}
            onChange={setPaper}
            label="Paper"
            options={[
              { value: 'white', label: 'White' },
              { value: 'cream', label: 'Cream' },
              { value: 'dark', label: 'Dark' },
            ]}
          />
        </div>
      </PaperGroup>
      <PaperGroup title="Page size">
        <div className="grid grid-cols-2 sm:grid-cols-4" role="radiogroup" aria-label="Page size">
          {PAPER_SIZES.map((s) => (
            <button key={s.id} type="button" role="radio" aria-checked={size === s.id} className="pp-row" onClick={() => setSize(s.id)}>
              <span className="pp-row-label">{s.label}</span>
              {size === s.id && <Check size={16} className="text-[var(--accent-text)]" />}
            </button>
          ))}
        </div>
      </PaperGroup>
      <PaperGroup>
        <div className="pp-row">
          <span className="pp-row-label">Landscape</span>
          <PaperToggle on={landscape} onChange={setLandscape} label="Landscape" />
        </div>
        <div className="pp-row">
          <span className="pp-row-label">Pages</span>
          <button type="button" className="pp-btn pp-btn-square" aria-label="Fewer pages" onClick={() => step(-1)}>
            <Minus size={16} />
          </button>
          <input type="number" inputMode="numeric" min={1} max={200} value={count} onChange={(e) => setCount(Math.max(1, Math.min(200, Number(e.target.value) || 1)))} className="w-14 bg-transparent text-center text-[15px] font-semibold tabular-nums" aria-label="Pages" />
          <button type="button" className="pp-btn pp-btn-square" aria-label="More pages" onClick={() => step(1)}>
            <Plus size={16} />
          </button>
        </div>
      </PaperGroup>
      <div>
        <div className="pp-caps mb-1">Location</div>
        <LocationPicker value={folderId} onChange={setFolderId} />
      </div>
    </PaperSheet>
  )
}
