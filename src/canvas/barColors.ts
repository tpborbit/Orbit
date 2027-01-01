/* Settings › Toolbar & bars: the notebook bars' colours and the pen palettes. The iPhone's native Settings asks the
 * web app for these changes (features/nativeShell), Android and the website make them themselves: one place. */
import { DEFAULT_TOOL_OPTIONS, PAPER_BARS, loadToolOptions, type ToolOptions } from './store'

export const BAR_BACKGROUNDS: Array<[string, string]> = [['', 'Auto'], ['theme', 'Theme'], ['#ffffff', 'White'], ['#f2efe9', 'Cream'], ['#e6e8ec', 'Mist'], ['#fde2ea', 'Blush'], ['#dcefe3', 'Mint'], ['#dde8f7', 'Sky'], ['#2c2c2e', 'Graphite'], ['#1f3a5f', 'Navy'], ['#24493a', 'Forest'], ['#4b2a4f', 'Plum'], ['#7a2e4a', 'Berry'], ['#000000', 'Black']]
export const BAR_INKS: Array<[string, string]> = [['', 'Auto'], ['theme', 'Theme'], ['#111111', 'Black'], ['#ffffff', 'White'], ['#5b5b66', 'Grey'], ['#1f3a5f', 'Navy'], ['#2563eb', 'Blue'], ['#16a34a', 'Green'], ['#e11d48', 'Red'], ['#ff5fa2', 'Pink'], ['#7c3aed', 'Purple'], ['#b45309', 'Amber']]

function keep(o: ToolOptions) {
  localStorage.setItem('orbit-tool-options', JSON.stringify(o))
}

/** the toolbar's background (default), its icons, or the top bar's background / icons */
export function setBarColor(key: string, hex: string) {
  const o = loadToolOptions()
  const k = key === 'toolbarInk' || key === 'headerColor' || key === 'headerInk' ? key : 'toolbarColor'
  o[k] = hex
  o.barStyle = 'own'
  keep(o)
}

export function setTabMode(m: string) {
  const o = loadToolOptions()
  o.tabMode = m === 'paper' || m === 'one' ? m : ''
  o.barStyle = 'own'
  keep(o)
}

/** a ready-made bar style sets everything at once */
export function setBarStyle(style: string) {
  const o = loadToolOptions()
  const looks: Record<string, Partial<ToolOptions>> = {
    auto: { toolbarColor: '', toolbarInk: '', headerColor: '', headerInk: '', tabMode: '', barItems: {}, barStyle: 'auto' },
    paper: { ...PAPER_BARS, barItems: {} },
    accent: { toolbarColor: 'theme', toolbarInk: '', headerColor: 'theme', headerInk: 'theme:accentText', tabMode: 'one', barItems: {}, barStyle: 'accent' },
    own: { barStyle: 'own' },
  }
  Object.assign(o, looks[style] ?? {})
  keep(o)
}

/** one bar item's own background or icon colour ('' = back to Auto) */
export function setBarItemColor(item: string, part: string, hex: string) {
  const o = loadToolOptions()
  const p = part === 'ink' ? 'ink' : 'bg'
  const items = { ...(o.barItems ?? {}) }
  const cur = { ...(items[item] ?? {}) }
  if (hex) cur[p] = hex
  else delete cur[p]
  if (cur.bg || cur.ink) items[item] = cur
  else delete items[item]
  o.barItems = items
  o.barStyle = 'own'
  keep(o)
}

/** the pen or highlighter colours (`null`: back to how they came) */
export function setPenColors(kind: string, colors: string[] | null) {
  const k = kind === 'highlighter' ? 'highlighter' : 'ink'
  const o = loadToolOptions()
  const next = colors ? colors.slice(0, 24) : DEFAULT_TOOL_OPTIONS.palettes[k]
  o.palettes = { ...o.palettes, [k]: next }
  o.paletteSets = { ...o.paletteSets, [k]: o.paletteSets[k].map((x) => (x.id === o.activeSet[k] ? { ...x, colors: next } : x)) }
  keep(o)
}
