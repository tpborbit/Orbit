import { useEffect, useState } from 'react'
import { Download, HardDrive, Trash2, Upload } from 'lucide-react'
import { updateSettings } from '../db/repo'
import type { InputMode, PaperColor, PaperPattern, ThemePref, ToolbarItem } from '../db/types'
import { TOOLBAR_ITEM_LABEL } from '../canvas/Toolbar'
import { DEFAULT_SETTINGS } from '../db/repo'
import { ArrowDown, ArrowUp, RotateCcw } from 'lucide-react'
import { Page, PageHeader, Section } from '../components/Page'
import { GlassButton, GlassDialog, GlassPanel, GlassSegmentedControl, confirmDialog, toast } from '../components/glass'
import { useSettings } from '../stores/settings'
import { PAPER_COLORS, PAPER_PATTERNS } from '../canvas/paper'
import { deleteAllData, exportBackup, importBackup } from '../lib/backup'
import { pickFile } from '../lib/files'
import { downloadBlob, formatBytes, toDateKey } from '../lib/util'

function Row({ title, hint, children }: { title: string; hint?: string; children: React.ReactNode }) {
  return (
    <div className="flex flex-wrap items-center justify-between gap-3 border-b hairline px-4 py-3 last:border-0">
      <div className="min-w-0">
        <div className="text-[15px] font-medium">{title}</div>
        {hint && <div className="text-[12px] text-[var(--text-2)]">{hint}</div>}
      </div>
      <div className="shrink-0">{children}</div>
    </div>
  )
}

function Toggle({ checked, onChange, label }: { checked: boolean; onChange: (v: boolean) => void; label: string }) {
  return (
    <button
      role="switch"
      aria-checked={checked}
      aria-label={label}
      onClick={() => onChange(!checked)}
      className="relative h-[31px] w-[51px] rounded-full transition-colors"
      style={{ background: checked ? 'var(--success)' : 'var(--pressed)' }}
    >
      <span className="absolute top-[2px] h-[27px] w-[27px] rounded-full bg-white shadow transition-transform duration-200" style={{ transform: `translateX(${checked ? 22 : 2}px)` }} />
    </button>
  )
}

export function SettingsPage() {
  const s = useSettings()
  const [usage, setUsage] = useState<{ used: number; quota: number } | null>(null)
  const [persisted, setPersisted] = useState<boolean | null>(null)
  const [busy, setBusy] = useState<string | null>(null)
  const [wipe, setWipe] = useState(false)
  const [confirmText, setConfirmText] = useState('')
  useEffect(() => {
    navigator.storage?.estimate?.().then((e) => setUsage({ used: e.usage ?? 0, quota: e.quota ?? 0 }))
    navigator.storage?.persisted?.().then(setPersisted)
  }, [busy])

  return (
    <Page>
      <PageHeader title="Settings" />
      <Section title="Appearance">
        <GlassPanel>
          <Row title="Theme">
            <GlassSegmentedControl
              value={s.theme}
              onChange={(theme: ThemePref) => void updateSettings({ theme })}
              options={[
                { value: 'light', label: 'Light' },
                { value: 'dark', label: 'Dark' },
                { value: 'system', label: 'System' },
              ]}
            />
          </Row>
          <Row title="Reduce transparency" hint="Solid panels instead of frosted glass">
            <Toggle label="Reduce transparency" checked={s.reduceTransparency} onChange={(v) => void updateSettings({ reduceTransparency: v })} />
          </Row>
          <Row title="Reduce motion" hint="Also follows your device’s accessibility setting">
            <Toggle label="Reduce motion" checked={s.reduceMotion} onChange={(v) => void updateSettings({ reduceMotion: v })} />
          </Row>
        </GlassPanel>
      </Section>

      <Section title="Writing & canvas">
        <GlassPanel>
          <Row title="Pencil & touch" hint="How fingers behave on the writing surface">
            <select className="field" value={s.inputMode} onChange={(e) => void updateSettings({ inputMode: e.target.value as InputMode })}>
              <option value="pencil-write-finger-nav">Pencil writes, finger navigates</option>
              <option value="pencil-only">Pencil only</option>
              <option value="finger-draw">Finger draws too</option>
            </select>
          </Row>
          <Row title="Pressure sensitivity" hint="Uses Apple Pencil pressure when the browser provides it">
            <Toggle label="Pressure sensitivity" checked={s.pressure} onChange={(v) => void updateSettings({ pressure: v })} />
          </Row>
          <Row title="Snap to grid" hint="Objects snap to a 24-point grid while dragging (otherwise alignment guides are shown)">
            <Toggle label="Snap to grid" checked={s.snapToGrid} onChange={(v) => void updateSettings({ snapToGrid: v })} />
          </Row>
          <Row title="Default paper for new boards">
            <div className="flex flex-wrap items-center gap-2">
              <select className="field" value={s.defaultPaper.color} onChange={(e) => void updateSettings({ defaultPaper: { ...s.defaultPaper, color: e.target.value as PaperColor } })} aria-label="Paper colour">
                {PAPER_COLORS.map((c) => (
                  <option key={c.value} value={c.value}>
                    {c.label}
                  </option>
                ))}
              </select>
              <select className="field" value={s.defaultPaper.pattern} onChange={(e) => void updateSettings({ defaultPaper: { ...s.defaultPaper, pattern: e.target.value as PaperPattern } })} aria-label="Paper pattern">
                {PAPER_PATTERNS.map((c) => (
                  <option key={c.value} value={c.value}>
                    {c.label}
                  </option>
                ))}
              </select>
            </div>
          </Row>
        </GlassPanel>
      </Section>

      <Section title="Toolbar">
        <ToolbarSettings items={s.toolbar} />
      </Section>

      <Section title="Data & privacy">
        <GlassPanel>
          <Row title="Storage" hint={`Everything is stored only in this browser on this device. Nothing is uploaded and nothing syncs between devices yet.${persisted === false ? ' The browser may clear data under storage pressure — keep backups.' : ''}`}>
            <span className="flex items-center gap-2 text-[13px] text-[var(--text-2)]">
              <HardDrive size={16} />
              {usage ? `${formatBytes(usage.used)} used` : '—'}
            </span>
          </Row>
          <Row title="Time zone" hint="Dates and the planner use your device’s time zone">
            <span className="text-[13px] text-[var(--text-2)]">{Intl.DateTimeFormat().resolvedOptions().timeZone}</span>
          </Row>
          <Row title="Back up everything" hint="One .zip with all records plus your original PDFs and images">
            <GlassButton
              variant="glass"
              icon={<Download size={17} />}
              disabled={!!busy}
              onClick={async () => {
                try {
                  setBusy('Preparing backup…')
                  const blob = await exportBackup((m) => setBusy(m))
                  downloadBlob(blob, `orbit-backup-${toDateKey()}.zip`)
                  toast('Backup downloaded', 'success')
                } catch (e) {
                  toast(`Backup failed: ${(e as Error).message}`, 'error')
                } finally {
                  setBusy(null)
                }
              }}
            >
              {busy ?? 'Download backup'}
            </GlassButton>
          </Row>
          <Row title="Restore from backup" hint="Replaces all data on this device">
            <GlassButton
              variant="glass"
              icon={<Upload size={17} />}
              disabled={!!busy}
              onClick={async () => {
                const [f] = await pickFile('.zip,application/zip')
                if (!f) return
                if (!(await confirmDialog({ title: 'Replace all data with this backup?', body: 'Everything currently in Orbit on this device will be replaced.', confirmLabel: 'Restore', danger: true }))) return
                try {
                  setBusy('Restoring…')
                  await importBackup(f)
                  toast('Backup restored', 'success')
                  setTimeout(() => location.reload(), 600)
                } catch (e) {
                  toast(`Restore failed: ${(e as Error).message}`, 'error')
                } finally {
                  setBusy(null)
                }
              }}
            >
              Restore…
            </GlassButton>
          </Row>
          <Row title="Delete all data" hint="Permanently removes boards, documents, tasks and everything else from this device">
            <GlassButton variant="danger" icon={<Trash2 size={17} />} onClick={() => setWipe(true)}>
              Delete…
            </GlassButton>
          </Row>
        </GlassPanel>
      </Section>

      <Section title="About Orbit">
        <GlassPanel className="p-4 text-[13px] leading-relaxed text-[var(--text-2)]">
          <p>Orbit runs in your browser. On iPad, add it to your Home Screen (Share → Add to Home Screen) for a full-screen experience.</p>
          <p className="mt-2">
            Known browser limits: Pencil latency and palm rejection are best-effort and not equal to native apps; sounds and notifications may not fire while Orbit is in the background on iPad;
            some YouTube videos cannot be embedded and open on YouTube instead; handwriting recognition/OCR is not included.
          </p>
        </GlassPanel>
      </Section>

      <GlassDialog
        open={wipe}
        onClose={() => (setWipe(false), setConfirmText(''))}
        title="Delete all data?"
        width={420}
        footer={
          <>
            <GlassButton onClick={() => (setWipe(false), setConfirmText(''))}>Cancel</GlassButton>
            <GlassButton
              variant="danger"
              disabled={confirmText !== 'DELETE'}
              onClick={async () => {
                await deleteAllData()
                location.reload()
              }}
            >
              Delete everything
            </GlassButton>
          </>
        }
      >
        <p className="mb-3 text-[14px] text-[var(--text-2)]">This cannot be undone. Download a backup first if you might need anything. Type DELETE to confirm.</p>
        <input className="field w-full" value={confirmText} onChange={(e) => setConfirmText(e.target.value)} placeholder="DELETE" aria-label="Type DELETE to confirm" />
      </GlassDialog>
    </Page>
  )
}

/** Choose which tools appear in the canvas toolbar and in what order. */
function ToolbarSettings({ items }: { items: ToolbarItem[] }) {
  const all = Object.keys(TOOLBAR_ITEM_LABEL) as ToolbarItem[]
  const hidden = all.filter((i) => !items.includes(i))
  const save = (next: ToolbarItem[]) => void updateSettings({ toolbar: next })
  const move = (i: number, d: -1 | 1) => {
    const j = i + d
    if (j < 0 || j >= items.length) return
    const next = [...items]
    ;[next[i], next[j]] = [next[j], next[i]]
    save(next)
  }
  return (
    <GlassPanel className="p-2" data-testid="toolbar-settings">
      <div className="px-2 pt-1 pb-2 text-[12px] text-[var(--text-2)]">Shown in this order. Colours and sizes for the active pen appear at the end of the same row; the row scrolls sideways if it’s too long.</div>
      {items.map((it, i) => (
        <div key={it} className="flex h-11 items-center gap-2 rounded-[12px] px-2 hover:bg-[var(--hover)]">
          <span className="flex-1 text-[15px]">{TOOLBAR_ITEM_LABEL[it]}</span>
          <GlassButton iconOnly size="sm" aria-label={`Move ${TOOLBAR_ITEM_LABEL[it]} up`} icon={<ArrowUp size={15} />} disabled={i === 0} onClick={() => move(i, -1)} />
          <GlassButton iconOnly size="sm" aria-label={`Move ${TOOLBAR_ITEM_LABEL[it]} down`} icon={<ArrowDown size={15} />} disabled={i === items.length - 1} onClick={() => move(i, 1)} />
          <Toggle label={`Show ${TOOLBAR_ITEM_LABEL[it]}`} checked onChange={() => items.length > 1 && save(items.filter((x) => x !== it))} />
        </div>
      ))}
      {hidden.map((it) => (
        <div key={it} className="flex h-11 items-center gap-2 rounded-[12px] px-2 opacity-70 hover:bg-[var(--hover)]">
          <span className="flex-1 text-[15px]">{TOOLBAR_ITEM_LABEL[it]}</span>
          <Toggle label={`Show ${TOOLBAR_ITEM_LABEL[it]}`} checked={false} onChange={() => save([...items, it])} />
        </div>
      ))}
      <div className="px-2 pt-2 pb-1">
        <GlassButton size="sm" variant="ghost" icon={<RotateCcw size={14} />} onClick={() => save(DEFAULT_SETTINGS.toolbar)}>
          Reset to default
        </GlassButton>
      </div>
    </GlassPanel>
  )
}
