/* Settings: picking any colour, the pen colours, and the notebook bars' colours. */
import { ArrowLeft, Eye, Palette, Plus, Sparkles, Trash2 } from 'lucide-react'
import { useState } from 'react'
import { PaperButton, PaperSheet } from '../../app/paper'
import { openMenu } from '../../app/paper/Menu'
import { useHold } from '../../app/paper/useHold'
import { BAR_BACKGROUNDS, BAR_INKS, setBarColor, setBarItemColor, setBarStyle, setPenColors, setTabMode } from '../../canvas/barColors'
import { loadToolOptions } from '../../canvas/store'
import { TOOLBAR_ITEM_LABEL } from '../../canvas/ToolbarCustomizer'
import type { Settings, ToolbarItem } from '../../db/types'
import { PAPER_PALETTES, uiStyleOf } from '../../lib/accent'
import { linkRow, buttonRow, viewRow, type Row } from './ui'

const PRESETS = ['#1d1d1f', '#5b5b66', '#8e8e93', '#ffffff', '#ff3b30', '#e11d48', '#ff5fa2', '#ff6482', '#ff9500', '#b45309', '#ffcc00', '#f2efe9', '#34c759', '#16a34a', '#24493a', '#5ac8fa', '#0a84ff', '#2563eb', '#0a3d91', '#1f3a5f', '#bf5af2', '#7c3aed', '#4b2a4f', '#7a2e4a']

const hexOk = (s: string) => /^#[0-9a-f]{6}$/i.test(s)
function hsl(h: number, s: number, l: number) {
  const a = (s / 100) * Math.min(l / 100, 1 - l / 100)
  const f = (n: number) => {
    const k = (n + h / 30) % 12
    return Math.round(255 * (l / 100 - a * Math.max(-1, Math.min(k - 3, 9 - k, 1)))).toString(16).padStart(2, '0')
  }
  return `#${f(0)}${f(8)}${f(4)}`
}
function toHsl(hex: string): [number, number, number] {
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255)
  const mx = Math.max(r, g, b)
  const mn = Math.min(r, g, b)
  const d = mx - mn
  const l = (mx + mn) / 2
  const h = !d ? 0 : mx === r ? ((g - b) / d + 6) % 6 : mx === g ? (b - r) / d + 2 : (r - g) / d + 4
  return [Math.round(h * 60), d ? Math.round((d / (1 - Math.abs(2 * l - 1))) * 100) : 0, Math.round(l * 100)]
}

/** any colour: ready ones, hue / saturation / light, or its code */
export function ColorSheet({ start, title, onDone, onClose }: { start: string; title: string; onDone: (hex: string) => void; onClose: () => void }) {
  const [hex, setHex] = useState(hexOk(start) ? start.toLowerCase() : '#1d1d1f')
  const [text, setText] = useState(hex)
  const [h, s, l] = toHsl(hex)
  const [hue, setHue] = useState(h)
  const pick = (v: string) => {
    setHex(v)
    setText(v)
  }
  const slider = (label: string, value: number, max: number, onChange: (v: number) => void, bg: string) => (
    <label className="set-slider">
      <span>{label}</span>
      <input type="range" min={0} max={max} value={value} onChange={(e) => onChange(+e.target.value)} style={{ background: bg }} />
    </label>
  )
  return (
    <PaperSheet open onClose={onClose} title={title} confirm={{ label: 'Done', onClick: () => (onDone(hex), onClose()), testid: 'color-done' }} width={440} testid="color-sheet">
      <div className="set-color">
        <div className="set-color-now" style={{ background: hex }} />
        <div className="set-color-grid">
          {PRESETS.map((c) => (
            <button key={c} type="button" className={`set-dot${c === hex ? ' set-on' : ''}`} style={{ background: c }} aria-label={`Colour ${c}`} onClick={() => (pick(c), setHue(toHsl(c)[0]))} />
          ))}
        </div>
        {slider('Hue', hue, 359, (v) => (setHue(v), pick(hsl(v, s || 70, l < 8 || l > 92 ? 50 : l))), `linear-gradient(to right, ${[0, 60, 120, 180, 240, 300, 360].map((d) => hsl(d, 80, 55)).join(',')})`)}
        {slider('Saturation', s, 100, (v) => pick(hsl(hue, v, l)), `linear-gradient(to right, ${hsl(hue, 0, l)}, ${hsl(hue, 100, l)})`)}
        {slider('Light', l, 100, (v) => pick(hsl(hue, s, v)), `linear-gradient(to right, #000, ${hsl(hue, s, 50)}, #fff)`)}
        <input
          className="pp-field"
          aria-label="Colour code"
          value={text}
          onChange={(e) => {
            const v = e.target.value.trim()
            setText(v)
            const full = v.startsWith('#') ? v : `#${v}`
            if (hexOk(full)) {
              setHex(full.toLowerCase())
              setHue(toHsl(full)[0])
            }
          }}
        />
      </div>
    </PaperSheet>
  )
}

/** pen colours / highlighter colours: tap to change, hold to move or remove, + and Reset */
export function PenColors({ kind, title, changed }: { kind: 'ink' | 'highlighter'; title: string; changed: () => void }) {
  const o = loadToolOptions()
  const colors = o.paletteSets[kind].find((x) => x.id === o.activeSet[kind])?.colors ?? o.palettes[kind]
  const [picking, setPicking] = useState<number | null>(null)
  const save = (next: string[] | null) => {
    setPenColors(kind, next)
    changed()
  }
  return (
    <div className="set-block" data-testid={`pen-colors-${kind}`}>
      <div className="set-block-head">
        <span className="set-label">{title}</span>
        <button type="button" className="set-reset" onClick={() => save(null)}>
          Reset
        </button>
      </div>
      <div className="set-dots">
        {colors.map((c, i) => (
          <PenDot
            key={`${c}-${i}`}
            color={c}
            label={`${title} ${i + 1}`}
            onTap={() => setPicking(i)}
            onHold={(el) =>
              openMenu(el, [
                { label: 'Change colour', icon: <Palette size={18} />, onClick: () => setPicking(i) },
                {
                  label: 'Move left',
                  icon: <ArrowLeft size={18} />,
                  disabled: i === 0,
                  onClick: () => {
                    const n = [...colors]
                    ;[n[i - 1], n[i]] = [n[i], n[i - 1]]
                    save(n)
                  },
                },
                { label: 'Remove', icon: <Trash2 size={18} />, danger: true, disabled: colors.length <= 1, onClick: () => save(colors.filter((_, j) => j !== i)) },
              ])
            }
          />
        ))}
        <button type="button" className="set-dot set-plus" aria-label={`Add a colour to ${title}`} onClick={() => setPicking(colors.length)}>
          <Plus size={18} />
        </button>
      </div>
      {picking !== null && (
        <ColorSheet
          title={title}
          start={colors[picking] ?? '#1d1d1f'}
          onClose={() => setPicking(null)}
          onDone={(hex) => {
            const n = [...colors]
            n[picking] = hex
            save(n)
          }}
        />
      )}
    </div>
  )
}

function PenDot({ color, label, onTap, onHold }: { color: string; label: string; onTap: () => void; onHold: (el: HTMLElement) => void }) {
  const hold = useHold(({ el }) => onHold(el))
  return <button type="button" className="set-dot" style={{ background: color }} aria-label={label} onClick={onTap} {...hold} />
}

// ---- bar colours

const THEME_NAMES: Array<[string, string]> = [['theme:accent', 'Theme accent'], ['theme:accentText', 'Theme accent text'], ['theme:bg', 'Theme background'], ['theme:panel', 'Theme panel'], ['theme:text', 'Theme text'], ['theme:pDark', 'Theme dark'], ['theme:pMid', 'Theme mid'], ['theme:pLight', 'Theme light'], ['theme:pSand', 'Theme sand']]

/** a kept bar colour as CSS ('' = Auto → undefined) */
function css(v: string, ink: boolean, s: Settings): string | undefined {
  if (!v) return undefined
  const p = PAPER_PALETTES[s.paperPalette ?? 'muted'] ?? PAPER_PALETTES.muted
  if (v === 'theme') return ink ? 'var(--accent)' : 'color-mix(in srgb, var(--accent) 22%, var(--bg))'
  const t: Record<string, string> = { 'theme:accent': 'var(--accent)', 'theme:accentText': 'var(--accent-text)', 'theme:bg': 'var(--bg)', 'theme:panel': 'var(--glass-solid)', 'theme:text': 'var(--text)', 'theme:pDark': p.dark, 'theme:pMid': p.mid, 'theme:pLight': p.light, 'theme:pSand': p.sand }
  return t[v] ?? v
}
/** dark icons over a light bar, light over a dark one */
function inkOver(bg: string | undefined) {
  if (!bg || !hexOk(bg)) return 'var(--text)'
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(bg.slice(i, i + 2), 16))
  return 0.299 * r + 0.587 * g + 0.114 * b > 150 ? '#1d1d1f' : '#ffffff'
}

function Choices({ title, list, cur, s, onPick }: { title: string; list: Array<[string, string]>; cur: string; s: Settings; onPick: (hex: string) => void }) {
  const all: Array<[string, string]> = [...list.slice(0, 2), ...THEME_NAMES, ['|', ''], ...list.slice(2)]
  return (
    <div className="set-choices">
      <span className="set-sub">{title}</span>
      <div className="set-dots set-scroll">
        {all.map(([hex, name]) =>
          hex === '|' ? (
            <span key="|" className="set-gap" />
          ) : (
            <button key={hex || 'auto'} type="button" className={`set-dot${hex === cur ? ' set-on' : ''}`} aria-pressed={hex === cur} aria-label={`${title} ${name}`} style={{ background: hex === '' ? '#4d4550' : hex === 'theme' ? 'var(--accent)' : css(hex, false, s) }} onClick={() => onPick(hex)}>
              {hex === '' ? <Sparkles size={13} color="#fff" /> : hex === 'theme' ? <Palette size={13} color="#fff" /> : null}
            </button>
          ),
        )}
      </div>
    </div>
  )
}

type Target = { title: string; items: Array<[string, string]> } | null

/** the bars' colours: preview, ready-made styles, notebook tabs, whole bars, single parts */
export function useBarRows(s: Settings, changed: () => void): { rows: Row[]; sheet: React.ReactNode } {
  const [target, setTarget] = useState<Target>(null)
  const [item, setItem] = useState('')
  const o = loadToolOptions()
  const items = o.barItems ?? {}
  const act = (fn: () => void) => {
    fn()
    changed()
  }
  const headerBg = css(o.headerColor ?? '', false, s) ?? 'var(--bg)'
  const part = (key: string) => {
    const bg = css(items[key]?.bg ?? '', false, s) ?? headerBg
    return { background: bg, color: css(items[key]?.ink ?? '', true, s) ?? (items[key]?.bg ? inkOver(bg) : (css(o.headerInk ?? '', true, s) ?? inkOver(bg))) }
  }
  const barBg = css(o.toolbarColor ?? '', false, s)
  const barInk = css(o.toolbarInk ?? '', true, s) ?? inkOver(barBg)
  const p = PAPER_PALETTES[s.paperPalette ?? 'muted'] ?? PAPER_PALETTES.muted
  const tabs = ['#f0ece4', p.mid, p.dark, p.sand]
  const open = (title: string, list: Array<[string, string]>) => {
    setTarget({ title, items: list })
    setItem(list[0][0])
  }
  const style = o.barStyle || (o.toolbarColor || o.headerColor || o.toolbarInk || o.headerInk ? 'own' : uiStyleOf(s) === 'paper' ? 'paper' : 'auto')
  const whole = (title: string, bgKey: string, inkKey: string) => (
    <div className="set-block">
      <span className="set-label">{title}</span>
      <Choices title="Background" list={BAR_BACKGROUNDS} cur={(bgKey === 'headerColor' ? o.headerColor : o.toolbarColor) ?? ''} s={s} onPick={(h) => act(() => setBarColor(bgKey, h))} />
      <Choices title="Icons" list={BAR_INKS} cur={(inkKey === 'headerInk' ? o.headerInk : o.toolbarInk) ?? ''} s={s} onPick={(h) => act(() => setBarColor(inkKey, h))} />
    </div>
  )
  const tools: Array<[string, string]> = [...s.toolbar, ...(Object.keys(TOOLBAR_ITEM_LABEL) as ToolbarItem[]).filter((k) => !s.toolbar.includes(k))].map((k) => [`tool:${k}`, TOOLBAR_ITEM_LABEL[k]])
  const groups: Array<[string, string, Array<[string, string]>]> = [
    ['Top bar parts', 'Back, search, page counter, ⋯', [['bar:nav', 'Back, pages and title'], ['bar:view', 'Search and fit'], ['bar:pages', 'Page counter'], ['bar:more', '⋯ menu']]],
    ['Toolbar rows', 'Tools, options', [['row:tools', 'Tools row'], ['row:options', 'Options row (colours, sizes, styles)']]],
    ['Each tool', `${tools.length} tools`, tools],
  ]
  const rows: Row[] = [
    viewRow(
      'bar-preview',
      '',
      <div className="set-preview" aria-label="Preview of the bars">
        <div className="set-preview-top" style={{ background: headerBg }}>
          <button type="button" style={part('bar:nav')} onClick={() => open('Back, pages and title', [['bar:nav', 'Back, pages and title']])} aria-label="Back, pages and title">‹</button>
          {tabs.map((c, i) => {
            const bg = o.tabMode === 'paper' ? c : o.tabMode === 'one' ? (css('theme', false, s) as string) : headerBg
            return (
              <span key={i} className="set-tab" style={{ background: bg, color: o.tabMode === 'paper' ? inkOver(c) : part('bar:nav').color }}>
                Note {i + 1}
              </span>
            )
          })}
          <button type="button" style={part('bar:view')} onClick={() => open('Search and fit', [['bar:view', 'Search and fit']])} aria-label="Search and fit">
            <Eye size={13} />
          </button>
          <button type="button" style={part('bar:more')} onClick={() => open('⋯ menu', [['bar:more', '⋯ menu']])} aria-label="⋯ menu">⋯</button>
        </div>
        <div className="set-preview-tools" style={{ background: barBg ?? 'transparent', color: barInk }}>
          {s.toolbar.slice(0, 7).map((k) => (
            <button key={k} type="button" style={{ background: css(items[`tool:${k}`]?.bg ?? '', false, s), color: css(items[`tool:${k}`]?.ink ?? '', true, s) ?? barInk }} onClick={() => open(TOOLBAR_ITEM_LABEL[k], [[`tool:${k}`, TOOLBAR_ITEM_LABEL[k]]])}>
              {TOOLBAR_ITEM_LABEL[k].split(' ')[0]}
            </button>
          ))}
        </div>
      </div>,
    ),
    viewRow(
      'bar-styles',
      '',
      <div className="set-block">
        <div className="set-styles" role="radiogroup" aria-label="Bar style">
          {[['paper', 'Paper theme'], ['accent', 'Theme accent'], ['auto', 'Clear (Auto)'], ['own', 'My own']].map(([k, label]) => (
            <button key={k} type="button" role="radio" aria-checked={style === k} className={`set-style${style === k ? ' set-on' : ''}`} onClick={() => act(() => setBarStyle(k))}>
              {label}
            </button>
          ))}
        </div>
      </div>,
    ),
    viewRow(
      'bar-tabs',
      '',
      <div className="set-block">
        <span className="set-label">Notebook tabs</span>
        <div className="set-styles" role="radiogroup" aria-label="Notebook tabs">
          {[['', 'Auto'], ['paper', 'Paper theme, in turn'], ['one', 'One colour']].map(([k, label]) => (
            <button key={k || 'auto'} type="button" role="radio" aria-checked={(o.tabMode ?? '') === k} className={`set-style${(o.tabMode ?? '') === k ? ' set-on' : ''}`} onClick={() => act(() => setTabMode(k))}>
              {label}
            </button>
          ))}
        </div>
      </div>,
    ),
    viewRow('bar-top', '', whole('Whole top bar', 'headerColor', 'headerInk')),
    viewRow('bar-tool', '', whole('Whole toolbar', 'toolbarColor', 'toolbarInk')),
    ...groups.map(([title, hint, list]) => linkRow(title, hint, () => open(title, list))),
    buttonRow('Reset bar colours', 'Back to how Samut comes', 'Reset', () => act(() => setBarStyle('paper'))),
  ]
  const sheet = target && (
    <PaperSheet open onClose={() => setTarget(null)} title={target.title} testid="bar-part-sheet">
      <div className="set-part-sheet">
        {target.items.length > 1 && (
          <div className="set-styles">
            {target.items.map(([k, label]) => (
              <button key={k} type="button" className={`set-style${item === k ? ' set-on' : ''}`} onClick={() => setItem(k)}>
                {label}
              </button>
            ))}
          </div>
        )}
        <Choices title="Background" list={BAR_BACKGROUNDS} cur={items[item]?.bg ?? ''} s={s} onPick={(h) => act(() => setBarItemColor(item, 'bg', h))} />
        <Choices title="Icons" list={BAR_INKS} cur={items[item]?.ink ?? ''} s={s} onPick={(h) => act(() => setBarItemColor(item, 'ink', h))} />
        <PaperButton onClick={() => act(() => (setBarItemColor(item, 'bg', ''), setBarItemColor(item, 'ink', '')))}>Back to Auto</PaperButton>
      </div>
    </PaperSheet>
  )
  return { rows, sheet }
}
