/* Colour panel opened from the toolbar palette's "+" button:
 * saved palette sets (switch / new / rename / delete), preset swatches,
 * custom colours added before, and a custom picker. Palettes have no size limit. */
import { useRef, useState } from 'react'
import { Check, ChevronDown, Pencil, Pin, Pipette, Plus, Trash2 } from 'lucide-react'
import { GlassButton, confirmDialog } from '../components/glass'
import { cx, newId } from '../lib/util'
import { ColorEditor } from './ColorEditor'
import type { PaletteSet } from './store'

export const PRESET_COLORS = [
  // neutrals
  '#1d1d1f', '#48484a', '#8e8e93', '#c7c7cc', '#ffffff', '#7a5230',
  // strong
  '#ff3b30', '#ff9500', '#ffcc00', '#34c759', '#00c7be', '#0a84ff', '#5e5ce6', '#bf5af2', '#ff2d55',
  // deep
  '#a3123f', '#b3261e', '#c4651a', '#8a5a00', '#2f8a3a', '#0b6b78', '#1f4fa8', '#3a2d8a', '#6a1b9a',
  // pastel
  '#ffadad', '#ffd6a5', '#fdffb6', '#caffbf', '#9bf6ff', '#a0c4ff', '#bdb2ff', '#ffc6ff', '#e4c1f9',
]

const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase()

export const READY_MADE: Array<{ name: string; colors: string[] }> = [
  { name: 'Classic', colors: ['#1d1d1f', '#ff3b30', '#0a84ff', '#34c759', '#ff9500', '#bf5af2'] },
  { name: 'Pastel', colors: ['#ffadad', '#ffd6a5', '#fdffb6', '#caffbf', '#9bf6ff', '#a0c4ff', '#bdb2ff', '#ffc6ff'] },
  { name: 'Vivid', colors: ['#ff2d55', '#ff9500', '#ffcc00', '#34c759', '#00c7be', '#0a84ff', '#5e5ce6', '#bf5af2'] },
  { name: 'Study', colors: ['#1d1d1f', '#1f4fa8', '#b3261e', '#2f8a3a', '#c4651a', '#6a1b9a'] },
  { name: 'Earth', colors: ['#7a5230', '#8a5a00', '#c4651a', '#2f8a3a', '#0b6b78', '#48484a'] },
  { name: 'Ocean', colors: ['#0b6b78', '#00c7be', '#9bf6ff', '#0a84ff', '#1f4fa8', '#3a2d8a'] },
  { name: 'Mono', colors: ['#1d1d1f', '#48484a', '#8e8e93', '#c7c7cc', '#ffffff'] },
]
export const READY_MADE_HIGHLIGHT: Array<{ name: string; colors: string[] }> = [
  { name: 'Highlighters', colors: ['#ffe94d', '#7cf5a0', '#7cc8ff', '#ff9ad5', '#ffb347'] },
  { name: 'Soft', colors: ['#fdffb6', '#caffbf', '#9bf6ff', '#ffc6ff', '#ffd6a5'] },
]

export function PalettePanel({
  palette,
  sets,
  activeId,
  recent,
  current,
  onAddColor,
  onSwitchSet,
  onSetsChange,
  presets,
  onPresetsChange,
  onRecentChange,
  pinned = [],
  onPinnedChange,
  highlighter,
  editing,
  onEyedropper,
  display = (c: string) => c,
}: {
  /** how a colour looks on the page (invert colours mode) — swatches are shown that way */
  display?: (c: string) => string
  /** pick a colour from the page */
  onEyedropper?: () => void
  /** opened by tapping the selected colour: edit or remove that colour */
  editing?: { color: string; onReplace: (hex: string) => void; onRemove?: () => void; /** the colour changes as you pick (no Save needed) */ onLive?: (hex: string) => void }
  palette: string[]
  sets: PaletteSet[]
  activeId: string
  recent: string[]
  /** the tool's current colour (starting point for the custom picker) */
  current: string
  /** add a colour to the active palette (if missing) and select it; custom=true also remembers it as a custom colour */
  onAddColor: (hex: string, custom: boolean) => void
  onSwitchSet: (id: string) => void
  onSetsChange: (sets: PaletteSet[], activeId: string) => void
  /** your own preset colours (empty / missing = Orbit's) */
  presets?: string[]
  /** change your presets; null = back to Orbit's */
  onPresetsChange?: (list: string[] | null) => void
  /** change your custom colours (add / delete) */
  onRecentChange?: (list: string[]) => void
  /** your top three palettes (ids "set:<id>" or "rm:<name>"); empty = the one in use and the next two */
  pinned?: string[]
  onPinnedChange?: (ids: string[]) => void
  /** highlighter: its own ready-made palettes come first */
  highlighter?: boolean
}) {
  const presetList = presets?.length ? presets : PRESET_COLORS
  const [editPresets, setEditPresets] = useState(false)
  const [editRecent, setEditRecent] = useState(false)
  const pickerRef = useRef<HTMLDivElement>(null)
  // "+" at the end of a list: adds the colour in the Custom picker below (or shows the picker if it's already there)
  const plus = (list: string[], add: (l: string[]) => void, testid: string) => (
    <button
      key="+"
      type="button"
      aria-label="Add the colour from the picker below"
      data-testid={testid}
      onClick={() => {
        if (list.some((x) => same(x, draft))) pickerRef.current?.scrollIntoView({ behavior: 'smooth', block: 'center' })
        else add([...list, draft])
      }}
      className="m-1 flex h-[24px] w-[24px] items-center justify-center rounded-full border border-dashed border-[var(--text-3)] text-[var(--text-2)]"
    >
      <Plus size={14} />
    </button>
  )
  const [draft, setDraftState] = useState(editing?.color ?? current)
  // editing a toolbar colour: it follows the choice at once, like the iPad app (no Save needed)
  const setDraft = (c: string) => {
    setDraftState(c)
    if (editing?.onLive) editing.onLive(c)
  }
  // bumps when a swatch sets the draft, so the picker re-syncs to it
  const [pickKey, setPickKey] = useState(0)
  const [renaming, setRenaming] = useState<string | null>(null)
  const [name, setName] = useState('')

  const swatch = (c: string, key: string, testid: string) => {
    // editing a colour: swatches choose its new value (nothing is added); otherwise they add/use
    const marked = editing ? same(draft, c) : palette.some((p) => same(p, c))
    return (
      <button
        key={key}
        aria-label={editing ? `Change to ${c}` : `${marked ? 'Use' : 'Add'} colour ${c}`}
        aria-pressed={editing ? marked : undefined}
        data-testid={testid}
        onClick={() => {
          if (editing) {
            setDraft(c)
            setPickKey((k) => k + 1)
          } else onAddColor(c, false)
        }}
        className="flex h-8 w-8 items-center justify-center rounded-full"
      >
        <span className={cx('flex h-[24px] w-[24px] items-center justify-center rounded-full border border-black/15', editing && marked && 'ring-2 ring-[var(--accent)] ring-offset-1')} style={{ background: display(c) }}>
          {marked && <Check size={13} strokeWidth={3} color={isLight(c) ? '#1d1d1f' : '#fff'} />}
        </span>
      </button>
    )
  }

  // palettes: your sets + the ready-made ones you haven't made a set from yet; your top three show as rows,
  // the rest in "More palettes" (same as the iPad app)
  type Entry = { id: string; name: string; colors: string[]; set?: PaletteSet }
  const key = (cs: string[]) => cs.map((c) => c.toLowerCase()).join(',')
  const have = new Set(sets.map((x) => key(x.colors)))
  const ready = [...(highlighter ? READY_MADE_HIGHLIGHT : []), ...READY_MADE].filter((r) => !have.has(key(r.colors)))
  const entries: Entry[] = [...sets.map((x) => ({ id: `set:${x.id}`, name: x.name, colors: x.colors, set: x })), ...ready.map((r) => ({ id: `rm:${r.name}`, name: r.name, colors: r.colors }))]
  const savedPins = pinned.filter((id) => entries.some((e) => e.id === id)).slice(0, 3)
  const pins = savedPins.length ? savedPins : [`set:${activeId}`, ...entries.map((e) => e.id).filter((id) => id !== `set:${activeId}`)].filter((id) => entries.some((e) => e.id === id)).slice(0, 3)
  const others = entries.filter((e) => !pins.includes(e.id))
  const activeHidden = !pins.includes(`set:${activeId}`)
  const [more, setMore] = useState(false)
  const [choosing, setChoosing] = useState(false)
  const togglePin = (id: string) => {
    let next = [...pins]
    if (next.includes(id)) {
      if (next.length <= 1) return
      next = next.filter((x) => x !== id)
    } else {
      next.push(id)
      if (next.length > 3) next.shift()
    }
    onPinnedChange?.(next)
  }
  const useReady = (e: Entry) => {
    const same0 = sets.find((x) => key(x.colors) === key(e.colors))
    if (same0) return onSwitchSet(same0.id)
    const ns: PaletteSet = { id: newId(), name: e.name, colors: [...e.colors] }
    // a pinned ready-made palette stays pinned as the set made from it
    if (savedPins.includes(e.id)) onPinnedChange?.(savedPins.map((x) => (x === e.id ? `set:${ns.id}` : x)))
    onSetsChange([...sets, ns], ns.id)
  }
  const dots = (cs: string[]) => (
    <span className="flex gap-0.5">
      {cs.slice(0, 8).map((c, i) => (
        <span key={c + i} className="block h-3 w-3 rounded-full border border-black/10" style={{ background: display(c) }} />
      ))}
    </span>
  )
  const readyRow = (e: Entry) => (
    <button key={e.id} type="button" className="flex min-h-11 items-center gap-2 rounded-[12px] px-2 text-left hover:bg-[var(--hover)]" aria-label={`Use the ${e.name} palette`} data-testid="ready-palette" onClick={() => useReady(e)}>
      <span className="w-4 shrink-0" />
      <span className="min-w-0 flex-1">
        <span className="block truncate text-[14px] font-medium">{e.name}</span>
        <span className="mt-0.5 block">{dots(e.colors)}</span>
      </span>
      <span className="text-[11px] text-[var(--text-2)]">Ready-made</span>
    </button>
  )
  const setRow = (s: PaletteSet) => {
            const active = s.id === activeId
    return (
              <div key={s.id} className={cx('flex items-center gap-1 rounded-[12px] pr-1', active && 'bg-[var(--accent-soft)]')} data-testid="palette-set">
                {renaming === s.id ? (
                  <form
                    className="flex min-w-0 flex-1 items-center gap-1 p-1"
                    onSubmit={(e) => {
                      e.preventDefault()
                      const n = name.trim() || s.name
                      onSetsChange(sets.map((x) => (x.id === s.id ? { ...x, name: n } : x)), activeId)
                      setRenaming(null)
                    }}
                  >
                    <input autoFocus value={name} onChange={(e) => setName(e.target.value)} aria-label="Palette set name" className="glass-control h-9 min-w-0 flex-1 rounded-[10px] px-2 text-[14px]" />
                    <GlassButton size="sm" variant="primary" type="submit">
                      Done
                    </GlassButton>
                  </form>
                ) : (
                  <>
                    <button className="flex min-h-11 min-w-0 flex-1 items-center gap-2 px-2 text-left" aria-pressed={active} aria-label={`Use palette set ${s.name}`} onClick={() => onSwitchSet(s.id)}>
                      <span className="flex w-4 shrink-0 justify-center">{active && <Check size={15} className="text-[var(--accent-text)]" />}</span>
                      <span className="min-w-0 flex-1">
                        <span className="block truncate text-[14px] font-medium">{s.name}</span>
                        <span className="mt-0.5 flex gap-0.5">
                          {s.colors.slice(0, 12).map((c, i) => (
                            <span key={c + i} className="block h-3 w-3 rounded-full border border-black/10" style={{ background: display(c) }} />
                          ))}
                          {s.colors.length > 12 && <span className="text-[10px] leading-3 text-[var(--text-2)]">+{s.colors.length - 12}</span>}
                        </span>
                      </span>
                    </button>
                    <GlassButton
                      iconOnly
                      size="sm"
                      variant="ghost"
                      aria-label={`Rename ${s.name}`}
                      icon={<Pencil size={14} />}
                      onClick={() => {
                        setName(s.name)
                        setRenaming(s.id)
                      }}
                    />
                    {sets.length > 1 && (
                      <GlassButton
                        iconOnly
                        size="sm"
                        variant="ghost"
                        aria-label={`Delete ${s.name}`}
                        icon={<Trash2 size={14} className="text-[var(--danger)]" />}
                        onClick={async () => {
                          if (!(await confirmDialog({ title: `Delete “${s.name}”?`, body: 'Ink already on your pages keeps its colour.', confirmLabel: 'Delete', danger: true }))) return
                          const rest = sets.filter((x) => x.id !== s.id)
                          onSetsChange(rest, active ? rest[0].id : activeId)
                        }}
                      />
                    )}
                  </>
                )}
              </div>
            )
  }

  return (
    <div className="max-h-[min(70vh,560px)] overflow-y-auto pr-1" data-testid="palette-panel">
      {editing && (
        <div className="mb-3 flex items-center gap-2 rounded-[12px] bg-[var(--hover)] p-2" data-testid="editing-colour">
          <span className="block h-7 w-7 shrink-0 rounded-full border border-black/15" style={{ background: display(draft) }} />
          <span className="min-w-0 flex-1 text-[13px]">
            <span className="block font-semibold">Edit colour</span>
            <span className="block text-[12px] text-[var(--text-2)]">Changes apply right away</span>
          </span>
          {editing.onRemove && (
            <GlassButton size="sm" variant="ghost" className="text-[var(--danger)]" onClick={editing.onRemove}>
              Remove
            </GlassButton>
          )}
        </div>
      )}
      <Section title="Palettes">
        <div className="flex flex-col gap-1" data-testid="palettes">
          {pins.map((id) => entries.find((e) => e.id === id)).filter((e): e is Entry => !!e).map((e) => (e.set ? setRow(e.set) : readyRow(e)))}
          <button
            type="button"
            className="glass-control flex min-h-11 items-center justify-between rounded-[12px] px-3 text-left text-[14px] text-[var(--accent-text)]"
            aria-expanded={more}
            data-testid="more-palettes"
            onClick={() => setMore((v) => !v)}
          >
            <span>
              More palettes
              {activeHidden && <span className="ml-2 text-[12px] text-[var(--text-2)]">Using “{sets.find((x) => x.id === activeId)?.name}”</span>}
            </span>
            <ChevronDown size={16} className={cx('transition-transform', more && 'rotate-180')} />
          </button>
          {more && (
            <div className="flex flex-col gap-1 rounded-[12px] bg-[var(--hover)] p-1" data-testid="more-palettes-list">
              {choosing ? (
                <>
                  <div className="px-2 pt-1 text-[12px] text-[var(--text-2)]">Tick your top three (a fourth replaces the oldest)</div>
                  {entries.map((e) => (
                    <button key={e.id} type="button" className="flex min-h-10 items-center gap-2 rounded-[10px] px-2 text-left" aria-pressed={pins.includes(e.id)} data-testid="pin-palette" onClick={() => togglePin(e.id)}>
                      <span className="flex h-5 w-5 shrink-0 items-center justify-center rounded-[6px] border border-[var(--separator)]">{pins.includes(e.id) && <Check size={14} className="text-[var(--accent-text)]" />}</span>
                      <span className="min-w-0 flex-1 truncate text-[14px]">{e.name}</span>
                      {dots(e.colors)}
                    </button>
                  ))}
                  <GlassButton size="sm" variant="ghost" className="self-end" onClick={() => setChoosing(false)}>
                    Done
                  </GlassButton>
                </>
              ) : (
                <>
                  {others.map((e) => (e.set ? setRow(e.set) : readyRow(e)))}
                  <div className="flex flex-wrap gap-1">
                    <GlassButton
                      size="sm"
                      variant="ghost"
                      icon={<Plus size={15} />}
                      data-testid="new-palette-set"
                      onClick={() => {
                        // starts as a copy of the current palette, ready to edit
                        const s: PaletteSet = { id: newId(), name: `Palette ${sets.length + 1}`, colors: [...palette] }
                        onSetsChange([...sets, s], s.id)
                        setName(s.name)
                        setRenaming(s.id)
                      }}
                    >
                      New set
                    </GlassButton>
                    {onPinnedChange && (
                      <GlassButton size="sm" variant="ghost" icon={<Pin size={15} />} data-testid="choose-top-three" onClick={() => setChoosing(true)}>
                        Choose top three
                      </GlassButton>
                    )}
                  </div>
                </>
              )}
            </div>
          )}
        </div>
      </Section>

      <Section title={editPresets ? 'Presets · tap one to remove it' : 'Presets'}>
        {onPresetsChange && (
          <div className="mb-1 flex justify-end gap-1">
            {editPresets && (
              <GlassButton size="sm" variant="ghost" onClick={() => onPresetsChange(null)} data-testid="presets-reset">
                Reset
              </GlassButton>
            )}
            <GlassButton size="sm" variant="ghost" onClick={() => setEditPresets((v) => !v)} data-testid="presets-edit">
              {editPresets ? 'Done' : 'Edit'}
            </GlassButton>
          </div>
        )}
        {editPresets && onPresetsChange ? (
          <>
            <div className="flex flex-wrap">
              {presetList.map((c) => (
                <button
                  key={c}
                  type="button"
                  className="m-1 flex h-7 w-7 items-center justify-center rounded-full border border-black/15 text-[13px] font-bold"
                  style={{ background: display(c), color: '#fff', textShadow: '0 0 2px rgba(0,0,0,.6)' }}
                  aria-label={`Remove ${c} from presets`}
                  data-testid="preset-remove"
                  onClick={() => onPresetsChange(presetList.filter((x) => !same(x, c)))}
                >
                  ×
                </button>
              ))}
            </div>
            <GlassButton size="sm" variant="glass" disabled={presetList.some((x) => same(x, draft))} onClick={() => onPresetsChange([...presetList, draft])} data-testid="presets-add">
              Add the colour being made to presets
            </GlassButton>
          </>
        ) : (
          <div className="flex flex-wrap items-center">
            {presetList.map((c) => swatch(c, c, 'preset-colour'))}
            {onPresetsChange && plus(presetList, (l) => onPresetsChange(l), 'presets-plus')}
          </div>
        )}
      </Section>

      {(recent.length > 0 || onRecentChange) && (
        <Section title={editRecent ? 'Your custom colours · tap one to delete it' : 'Your custom colours'}>
          {onRecentChange && recent.length > 0 && (
            <div className="mb-1 flex justify-end">
              <GlassButton size="sm" variant="ghost" onClick={() => setEditRecent((v) => !v)} data-testid="recent-edit">
                {editRecent ? 'Done' : 'Edit'}
              </GlassButton>
            </div>
          )}
          <div className="flex flex-wrap items-center">
            {editRecent && onRecentChange
              ? recent.map((c) => (
                  <button
                    key={c}
                    type="button"
                    className="m-1 flex h-7 w-7 items-center justify-center rounded-full border border-black/15 text-[13px] font-bold"
                    style={{ background: display(c), color: '#fff', textShadow: '0 0 2px rgba(0,0,0,.6)' }}
                    aria-label={`Delete ${c} from your colours`}
                    data-testid="recent-remove"
                    onClick={() => onRecentChange(recent.filter((x) => !same(x, c)))}
                  >
                    ×
                  </button>
                ))
              : recent.map((c) => swatch(c, c, 'recent-colour'))}
            {onRecentChange && !editRecent && plus(recent, (l) => onRecentChange(l), 'recent-plus')}
          </div>
        </Section>
      )}

      <Section title="Custom">
        <div ref={pickerRef} />
        <ColorEditor key={pickKey} value={draft} onChange={setDraft} />
        {onEyedropper && (
          <GlassButton size="sm" variant="glass" className="mt-3 w-full" icon={<Pipette size={15} />} onClick={onEyedropper} data-testid="eyedropper-button">
            {editing ? 'Pick the new colour from the page' : 'Pick a colour from the page'}
          </GlassButton>
        )}
        {editing ? null /* a bar colour changes as you pick: no Save button */ : (
          <GlassButton size="sm" variant="primary" className="mt-3 w-full" data-testid="colour-save" onClick={() => onAddColor(draft, true)}>
            Add to palette
          </GlassButton>
        )}
      </Section>
    </div>
  )
}

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <div className="mb-3">
      <div className="mb-1.5 text-[11px] font-semibold tracking-wide text-[var(--text-3)] uppercase">{title}</div>
      {children}
    </div>
  )
}

function isLight(hex: string) {
  const n = parseInt(hex.replace('#', '').padEnd(6, '0').slice(0, 6), 16)
  const r = (n >> 16) & 255
  const g = (n >> 8) & 255
  const b = n & 255
  return 0.299 * r + 0.587 * g + 0.114 * b > 170
}
