import { useEffect, useState } from 'react'
import { Accessibility, CalendarDays, Download, HardDrive, Info, PanelLeft, Palette, PawPrint, PenLine, Shapes, ShieldCheck, Trash2, Upload, UserRound, Wrench } from 'lucide-react'
import { updateSettings, updateSettingsWith } from '../db/repo'
import type { AccentName, CuteAccentName, InputMode, PhoneUiSize, ToolbarItem, PaperColor, PaperPattern, ThemePref } from '../db/types'
import { ACCENTS, ALWAYS_DARK, CUTE_ACCENTS, uiStyleOf } from '../lib/accent'
import { StylePicker } from '../features/style/StylePicker'
import { FontPicker } from '../features/style/FontPicker'
import { TOOLBAR_ITEM_LABEL, ToolbarCustomizer } from '../canvas/ToolbarCustomizer'
import { TOOLBAR_ICON } from '../canvas/Toolbar'
import { NAV } from '../app/nav'
import { NavCustomizer } from '../app/NavCustomizer'
import { AccountSection } from '../sync/AccountSection'
import { CalendarSettings } from '../features/calendar/CalendarSettings'
import { isAndroidApp, isNativeApp } from '../native'
import { nativeEditorAvailable, nativeEditorEnabled, setNativeEditorEnabled } from '../features/nativeEditor/flags'
import { AccessRequestsSection } from '../sync/Access'
import { nativeShellAvailable, nativeShellEnabled, setNativeShellEnabled } from '../features/nativeShell/nativeShell'
import { useToolbarSide, type ToolbarSide } from '../canvas/toolbarPosition'
import { BREEDS, PetSprite } from '../features/pets/PetArt'


import { IconPickerDialog, IconView, setCustomIcon } from '../features/icons/customIcons'
import { GlassSwitch as Toggle } from '../components/glass/Switch'
import { Page, PageHeader, Section } from '../components/Page'
import { GlassButton, GlassDialog, GlassPanel, GlassSegmentedControl, confirmDialog, toast } from '../components/glass'
import { useSettings } from '../stores/settings'
import { PAPER_COLORS, PAPER_PATTERNS } from '../canvas/paper'
import { backupFileName, deleteAllData, exportBackup, importBackup } from '../lib/backup'
import { stillComing } from '../sync/bring'
import { flushNotes } from '../sync/engine'
import { pickFile } from '../lib/files'
import { cx, downloadBlob, formatBytes } from '../lib/util'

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

/** iPad app: open documents in the native editor (120 fps writing and scrolling) */
function NativeEditorRow() {
  const [on, setOn] = useState(nativeEditorEnabled)
  return (
    <Row
      title="Native editor (beta)"
      hint={
        isAndroidApp
          ? "Documents open in Samut's own Android editor: smooth S Pen writing, scrolling and zoom. Stickers, cards and more use the classic editor (one tap away)."
          : "Documents open in the iPad's own editor: 120 fps writing, scrolling and zoom. Text, shapes and pictures still use the classic editor (one tap away)."
      }
    >
      <Toggle
        checked={on}
        label="Native editor (beta)"
        onChange={(v) => {
          setNativeEditorEnabled(v)
          setOn(v)
        }}
      />
    </Row>
  )
}

export function SettingsPage() {
  const s = useSettings()
  const style = uiStyleOf(s)
  const { side: toolbarSide, setSide: setToolbarSide } = useToolbarSide()
  const [usage, setUsage] = useState<{ used: number; quota: number } | null>(null)
  const [persisted, setPersisted] = useState<boolean | null>(null)
  const [busy, setBusy] = useState<string | null>(null)
  const [wipe, setWipe] = useState(false)
  const [confirmText, setConfirmText] = useState('')
  // the iPad's native settings send you here for a section: scroll to it
  useEffect(() => {
    const sec = new URLSearchParams(location.hash.split('?')[1] ?? '').get('section')
    if (sec) setTimeout(() => document.getElementById(sec)?.scrollIntoView({ block: 'start' }), 300)
  }, [])
  useEffect(() => {
    navigator.storage?.estimate?.().then((e) => setUsage({ used: e.usage ?? 0, quota: e.quota ?? 0 }))
    navigator.storage?.persisted?.().then(setPersisted)
  }, [busy])

  return (
    <Page wide>
      <PageHeader title="Settings" />
      {nativeShellAvailable() && (
        <GlassPanel className="mb-5 flex flex-wrap items-center gap-3 p-4" data-testid="layout-switch">
          <div className="min-w-0 flex-1">
            <div className="font-semibold">{isAndroidApp ? 'Layout' : 'iPad layout'}</div>
            <div className="text-sm text-[var(--text-2)]">Native is Samut's {isAndroidApp ? 'tablet' : 'iPad'} design; Classic is the web layout. Your notebooks and settings stay the same.</div>
          </div>
          <GlassSegmentedControl
            value={nativeShellEnabled() ? 'native' : 'classic'}
            onChange={(v) => setNativeShellEnabled(v === 'native')}
            options={[{ value: 'native', label: 'Native' }, { value: 'classic', label: 'Classic' }]}
            label={isAndroidApp ? 'Layout' : 'iPad layout'}
          />
        </GlassPanel>
      )}
      <div className="lg:grid lg:grid-cols-[230px_minmax(0,1fr)] lg:gap-8">
      <SettingsIndex />
      <div className="min-w-0">
      <Section title="Account & sync" id="account">
        <AccountSection />
        <AccessRequestsSection />
      </Section>

      <Section title="Calendars" id="calendars">
        <CalendarSettings />
      </Section>

      <Section title="Appearance" id="appearance">
        <GlassPanel>
          <div className="border-b hairline px-4 py-3">
            <div className="mb-0.5 text-[15px] font-medium">Theme</div>
            <div className="mb-3 text-[12px] text-[var(--text-2)]">Samut or Paper for the whole app. Your notes, notebooks and paper don’t change.</div>
            <StylePicker value={style} onChange={(v) => void updateSettings({ uiStyle: v, cute: v === 'cute' })} paper={s.paperPalette} onPaper={(p) => void updateSettings({ paperPalette: p, uiStyle: 'paper', cute: false })} />
          </div>
          <div className="border-b hairline px-4 py-3" data-testid="font-settings">
            <div className="mb-0.5 text-[15px] font-medium">Heading font</div>
            <div className="mb-3 text-[12px] text-[var(--text-2)]">Page titles and headings. “Style default” follows the style you picked.</div>
            <FontPicker label="Heading font" heading sample="Aa หัวข้อ" value={s.headingFont ?? 'default'} onChange={(v) => void updateSettings({ headingFont: v })} />
            <div className="mt-4 mb-0.5 text-[15px] font-medium">Text font</div>
            <div className="mb-3 text-[12px] text-[var(--text-2)]">Everything else: lists, buttons, menus and typed notes.</div>
            <FontPicker label="Text font" sample="Aa ข้อความ" value={s.bodyFont ?? 'default'} onChange={(v) => void updateSettings({ bodyFont: v })} />
          </div>
          <Row title="Light or dark" hint={ALWAYS_DARK.includes(style) ? 'Midnight is always dark' : undefined}>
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
          {style === 'cute' ? (
            <Row title="Cute colour" hint="Pastel accent for the Cute style (your normal accent comes back with Original)">
              <div className="flex flex-wrap gap-2" role="radiogroup" aria-label="Cute colour">
                {(Object.keys(CUTE_ACCENTS) as CuteAccentName[]).map((k) => {
                  const on = (s.cuteAccent ?? 'pink') === k
                  return (
                    <button
                      key={k}
                      role="radio"
                      aria-checked={on}
                      aria-label={CUTE_ACCENTS[k].label}
                      title={CUTE_ACCENTS[k].label}
                      onClick={() => void updateSettings({ cuteAccent: k })}
                      className={cx('h-9 w-9 rounded-full border-2 border-white shadow-[0_2px_8px_rgba(0,0,0,0.12)] transition-transform active:scale-90', on && 'scale-110 ring-2 ring-offset-2 ring-offset-[var(--glass-solid)]')}
                      style={{ background: CUTE_ACCENTS[k].accent, ['--tw-ring-color' as string]: CUTE_ACCENTS[k].accent }}
                    />
                  )
                })}
              </div>
            </Row>
          ) : null}
          {style !== 'original' ? null : (
          <Row title="Accent colour" hint="Buttons, selections and highlights across the app">
            <div className="flex flex-wrap gap-2" role="radiogroup" aria-label="Accent colour">
              {(Object.keys(ACCENTS) as AccentName[]).map((k) => (
                <button
                  key={k}
                  role="radio"
                  aria-checked={s.accent === k}
                  aria-label={ACCENTS[k].label}
                  title={ACCENTS[k].label}
                  onClick={() => void updateSettings({ accent: k })}
                  className={cx('h-8 w-8 rounded-full border border-black/10 transition-transform active:scale-90', s.accent === k && 'ring-2 ring-offset-2 ring-offset-[var(--glass-solid)]')}
                  style={{ background: ACCENTS[k].accent, ['--tw-ring-color' as string]: ACCENTS[k].accent }}
                />
              ))}
            </div>
          </Row>
          )}
        </GlassPanel>
      </Section>

      <Section title="Pets" id="pets">
        <GlassPanel>
            <div className="border-b hairline px-4 py-3" data-testid="desk-pets">
              <div className="text-[15px] font-medium">Desk pets</div>
              <div className="text-[12px] text-[var(--text-2)]">Pick as many as you like — they live in every theme. They wander around the screen — tap one, or hold and drag it anywhere. Your Pencil writes straight through them.</div>
              {(['cat', 'dog', 'other'] as const).map((g) => (
                <div key={g} className="mt-3">
                  <div className="mb-1.5 text-[11px] font-semibold tracking-wide text-[var(--text-3)] uppercase">{g === 'cat' ? 'Cats' : g === 'dog' ? 'Dogs' : 'Others'}</div>
                  <div className="flex flex-wrap gap-2" role="group" aria-label={g === 'cat' ? 'Cats' : g === 'dog' ? 'Dogs' : 'Other pets'}>
                    {BREEDS.filter((b) => (g === 'other' ? b.species === 'goose' || b.species === 'penguin' : b.species === g)).map((p) => {
                      const on = !!s.pets?.includes(p.id)
                      return (
                        <button
                          key={p.id}
                          aria-pressed={on}
                          aria-label={`${p.label} pet`}
                          onClick={() =>
                            void updateSettingsWith((cur) => {
                              const has = !!cur.pets?.includes(p.id)
                              return { pets: has ? (cur.pets ?? []).filter((x) => x !== p.id) : [...(cur.pets ?? []), p.id] }
                            })
                          }
                          className={cx('glass-control flex h-[76px] w-[76px] flex-col items-center justify-center gap-0.5 rounded-[16px] border text-[11px] font-semibold', on ? 'border-transparent bg-[var(--accent-soft)] text-[var(--accent-text)]' : 'hairline')}
                        >
                          <span className="h-10 w-12">
                            <PetSprite kind={p.id} face={on ? 'happy' : 'open'} />
                          </span>
                          {p.label}
                        </button>
                      )
                    })}
                  </div>
                </div>
              ))}
            </div>
                  </GlassPanel>
      </Section>

      <Section title="Accessibility" id="accessibility">
        <GlassPanel>
          <Row title="Reduce transparency" hint="Solid panels instead of frosted glass">
            <Toggle label="Reduce transparency" checked={s.reduceTransparency} onChange={(v) => void updateSettings({ reduceTransparency: v })} />
          </Row>
          <Row title="Reduce motion" hint="Also follows your device’s accessibility setting">
            <Toggle label="Reduce motion" checked={s.reduceMotion} onChange={(v) => void updateSettings({ reduceMotion: v })} />
          </Row>
        </GlassPanel>
      </Section>

      <Section title="Icons" id="icons">
        <AppIcons />
      </Section>

      <Section title="Writing & canvas" id="writing">
        <GlassPanel>
          {nativeEditorAvailable() && <NativeEditorRow />}
          <Row title="Phone toolbar size" hint="Size of the top bar and tools in notes on phones">
            <GlassSegmentedControl
              size="sm"
              label="Phone toolbar size"
              value={s.phoneUiSize ?? 'medium'}
              onChange={(v) => void updateSettings({ phoneUiSize: v as PhoneUiSize })}
              options={[
                { value: 'small', label: 'Small' },
                { value: 'medium', label: 'Medium' },
                { value: 'large', label: 'Large' },
              ]}
            />
          </Row>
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

      <Section title="Sidebar menu" id="sidebar">
        <NavCustomizer />
      </Section>

      <Section title="Toolbar" id="toolbar">
        <GlassPanel className="mb-3">
          <Row title="Toolbar position" hint="On this device. You can also drag the grip on the toolbar to any side.">
            <GlassSegmentedControl
              size="sm"
              label="Toolbar position"
              value={toolbarSide}
              onChange={(v) => setToolbarSide(v as ToolbarSide)}
              options={[
                { value: 'top', label: 'Top' },
                { value: 'bottom', label: 'Bottom' },
                { value: 'left', label: 'Left' },
                { value: 'right', label: 'Right' },
              ]}
            />
          </Row>
        </GlassPanel>
        <ToolbarCustomizer items={s.toolbar} />
      </Section>

      <Section title="Data & privacy" id="data">
        <GlassPanel>
          <Row title="Storage" hint={`Everything you make is stored on this device first. When you’re signed in, a copy is kept in Samut’s cloud so your other devices have it too.${persisted === false ? ' The browser may clear data under storage pressure — keep backups.' : ''}`}>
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
                  const without = (await stillComing()).size
                  const blob = await exportBackup((m) => setBusy(m))
                  downloadBlob(blob, backupFileName(without))
                  if (without) toast(`This backup is without ${without} file${without === 1 ? '' : 's'} still downloading. Back up again once they are here.`, 'error')
                  else toast('Backup downloaded', 'success')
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
                if (!(await confirmDialog({ title: 'Replace all data with this backup?', body: 'Everything currently in Samut on this device will be replaced.', confirmLabel: 'Restore', danger: true }))) return
                try {
                  setBusy('Restoring…')
                  await importBackup(f)
                  await flushNotes()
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

      <Section title="About Samut" id="about">
        <GlassPanel className="p-4 text-[13px] leading-relaxed text-[var(--text-2)]">
          <p>
            {isNativeApp
              ? 'Everything you make in Samut is kept on this device and works offline; sign in to keep it on your other devices too.'
              : 'Samut runs in your browser. On iPad, add it to your Home Screen (Share → Add to Home Screen) for a full-screen experience.'}
          </p>
          <p className="mt-2">
            Known browser limits: Pencil latency and palm rejection are best-effort and not equal to native apps; sounds and notifications may not fire while Samut is in the background on iPad;
            some YouTube videos cannot be embedded and open on YouTube instead; handwriting recognition/OCR is not included.
          </p>
        </GlassPanel>
      </Section>

      </div>
      </div>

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


const SECTIONS: Array<[string, string, React.ReactNode]> = [
  ['account', 'Account & sync', <UserRound key="a" size={17} />],
  ['calendars', 'Calendars', <CalendarDays key="c" size={17} />],
  ['appearance', 'Appearance', <Palette key="p" size={17} />],
  ['pets', 'Pets', <PawPrint key="pe" size={17} />],
  ['accessibility', 'Accessibility', <Accessibility key="ac" size={17} />],
  ['icons', 'Icons', <Shapes key="i" size={17} />],
  ['writing', 'Writing & canvas', <PenLine key="w" size={17} />],
  ['sidebar', 'Sidebar menu', <PanelLeft key="s" size={17} />],
  ['toolbar', 'Toolbar', <Wrench key="t" size={17} />],
  ['data', 'Data & privacy', <ShieldCheck key="d" size={17} />],
  ['about', 'About Samut', <Info key="ab" size={17} />],
]

/** iPad: every settings section listed on the left; tap to jump to it */
function SettingsIndex() {
  return (
    <nav aria-label="Settings sections" className="hidden lg:block" data-testid="settings-index">
      <div className="glass sticky top-2 flex flex-col gap-0.5 rounded-[18px] p-2">
        {SECTIONS.map(([id, label, icon]) => (
          <button
            key={id}
            onClick={() => document.getElementById(id)?.scrollIntoView({ behavior: 'smooth', block: 'start' })}
            className="glass-control flex h-10 items-center gap-2.5 rounded-[10px] px-2.5 text-left text-[14px] font-medium text-[var(--text-2)]"
          >
            <span className="flex h-7 w-7 items-center justify-center rounded-[8px] bg-[var(--accent-soft)] text-[var(--accent-text)]">{icon}</span>
            {label}
          </button>
        ))}
      </div>
    </nav>
  )
}

/** Replace sidebar and toolbar icons with built-in icons or your own images. */
function AppIcons() {
  const s = useSettings()
  const [editing, setEditing] = useState<null | { k: string; label: string }>(null)
  const groups: Array<{ title: string; items: Array<{ k: string; label: string; icon: React.ReactNode }> }> = [
    { title: 'Sidebar', items: NAV.map((n) => ({ k: `nav:${n.to}`, label: n.label, icon: n.icon(20) })) },
    { title: 'Toolbar tools', items: (Object.keys(TOOLBAR_ITEM_LABEL) as ToolbarItem[]).map((t) => ({ k: `tool:${t}`, label: TOOLBAR_ITEM_LABEL[t], icon: TOOLBAR_ICON[t] })) },
  ]
  const custom = s.customIcons ?? {}
  return (
    <GlassPanel>
      <div className="px-4 pt-3 pb-1 text-[12px] text-[var(--text-2)]">Tap an icon to swap it for one of Samut’s icons, an emoji, or your own picture.</div>
      {groups.map((g) => (
        <div key={g.title} className="px-2 pb-2">
          <div className="px-2 pt-2 pb-1 text-[11px] font-semibold tracking-wide text-[var(--text-3)] uppercase">{g.title}</div>
          <div className="grid grid-cols-[repeat(auto-fill,minmax(150px,1fr))] gap-1">
            {g.items.map((it) => (
              <button
                key={it.k}
                onClick={() => setEditing({ k: it.k, label: it.label })}
                className="glass-control flex h-12 items-center gap-2.5 rounded-[12px] px-2.5 text-left"
                aria-label={`Change icon for ${it.label}`}
                data-testid="app-icon-row"
              >
                <span className="flex h-7 w-7 shrink-0 items-center justify-center">{custom[it.k] ? <IconView choice={custom[it.k]} size={24} /> : it.icon}</span>
                <span className="min-w-0 flex-1 truncate text-[13px]">{it.label}</span>
                {custom[it.k] && <span className="h-1.5 w-1.5 shrink-0 rounded-full bg-[var(--accent)]" aria-label="customised" />}
              </button>
            ))}
          </div>
        </div>
      ))}
      {Object.keys(custom).length > 0 && (
        <div className="px-4 pb-3">
          <GlassButton
            size="sm"
            variant="ghost"
            onClick={async () => {
              if (await confirmDialog({ title: 'Reset all icons?', body: 'Every sidebar and toolbar icon goes back to the default.', confirmLabel: 'Reset' })) await updateSettings({ customIcons: {} })
            }}
          >
            Reset all icons
          </GlassButton>
        </div>
      )}
      <IconPickerDialog
        open={!!editing}
        title={editing ? `Icon for ${editing.label}` : ''}
        current={editing ? custom[editing.k] : undefined}
        onPick={(c) => editing && void setCustomIcon(editing.k, c)}
        onClose={() => setEditing(null)}
      />
    </GlassPanel>
  )
}
