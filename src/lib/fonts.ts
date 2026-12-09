/* App fonts (Settings → Appearance): one for headings, one for everything else.
 * Each choice is a clearly different kind of letter (modern, classic, rounded, techy, serif, slab,
 * handwritten, cute, script, brush, typewriter). All but Mono have Thai letters.
 * Bundled fonts load only when chosen (and are then kept for offline use). */
import type { FontChoice } from '../db/types'

const THAI = "'Noto Sans Thai', 'Thonburi', 'Leelawadee UI', sans-serif"
const pair = (a: () => Promise<unknown>, b?: () => Promise<unknown>) => () => Promise.all([a(), b?.()])

export interface FontDef {
  id: FontChoice
  label: string
  /** what kind of letter it is */
  kind: string
  stack: string
  thai: boolean
  /** decorative: lovely for titles, tiring for long text */
  display?: boolean
  load?: () => Promise<unknown>
}

export const FONT_CHOICES: FontDef[] = [
  { id: 'default', label: 'Style default', kind: 'Follows the style', stack: '', thai: true },
  { id: 'system', label: 'System', kind: 'Plain & neutral', stack: `-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, 'Segoe UI', Roboto, ${THAI}`, thai: true },
  { id: 'kanit', label: 'Kanit', kind: 'Modern, no loops', stack: `'Kanit', ${THAI}`, thai: true, load: pair(() => import('@fontsource/kanit/400.css'), () => import('@fontsource/kanit/600.css')) },
  { id: 'sarabun', label: 'Sarabun', kind: 'Classic Thai, easy reading', stack: `'Sarabun', ${THAI}`, thai: true, load: pair(() => import('@fontsource/sarabun/400.css'), () => import('@fontsource/sarabun/600.css')) },
  { id: 'mitr', label: 'Mitr', kind: 'Round & chunky', stack: `'Mitr', ${THAI}`, thai: true, load: pair(() => import('@fontsource/mitr/400.css'), () => import('@fontsource/mitr/600.css')) },
  { id: 'chakra', label: 'Chakra Petch', kind: 'Square & techy', stack: `'Chakra Petch', ${THAI}`, thai: true, load: pair(() => import('@fontsource/chakra-petch/400.css'), () => import('@fontsource/chakra-petch/600.css')) },
  { id: 'trirong', label: 'Trirong', kind: 'Elegant serif', stack: `'Trirong', Georgia, serif`, thai: true, load: pair(() => import('@fontsource/trirong/400.css'), () => import('@fontsource/trirong/600.css')) },
  { id: 'pridi', label: 'Pridi', kind: 'Slab serif, bookish', stack: `'Pridi', Georgia, serif`, thai: true, load: pair(() => import('@fontsource/pridi/400.css'), () => import('@fontsource/pridi/600.css')) },
  { id: 'itim', label: 'Itim', kind: 'Casual handwriting', stack: `'Itim', ${THAI}`, thai: true, load: () => import('@fontsource/itim/400.css') },
  { id: 'mali', label: 'Mali', kind: 'Cute handwriting', stack: `'Mali', ${THAI}`, thai: true, load: pair(() => import('@fontsource/mali/400.css'), () => import('@fontsource/mali/600.css')) },
  { id: 'charm', label: 'Charm', kind: 'Thai calligraphy', stack: `'Charm', ${THAI}`, thai: true, display: true, load: pair(() => import('@fontsource/charm/400.css'), () => import('@fontsource/charm/700.css')) },
  { id: 'pattaya', label: 'Pattaya', kind: 'Bold brush', stack: `'Pattaya', ${THAI}`, thai: true, display: true, load: () => import('@fontsource/pattaya/400.css') },
  { id: 'mono', label: 'Space Mono', kind: 'Typewriter', stack: `'Space Mono', ui-monospace, Menlo, monospace, ${THAI}`, thai: false, load: pair(() => import('@fontsource/space-mono/400.css'), () => import('@fontsource/space-mono/700.css')) },
]

/** choices from an earlier version of this list → the closest one now */
const RENAMED: Record<string, FontChoice> = { rounded: 'mitr', serif: 'trirong', inter: 'system', prompt: 'kanit', 'plex-thai': 'sarabun' }
export function fontDef(id: string | undefined): FontDef | undefined {
  const k = (id && RENAMED[id]) || id
  return FONT_CHOICES.find((x) => x.id === k)
}
export function normalizeFont(id: string | undefined): FontChoice {
  return fontDef(id)?.id ?? 'default'
}

const loaded = new Map<FontChoice, Promise<unknown>>()
export function loadFont(id: string | undefined): Promise<unknown> {
  const f = fontDef(id)
  if (!f?.load) return Promise.resolve()
  let p = loaded.get(f.id)
  if (!p) {
    p = f.load().catch(() => loaded.delete(f.id))
    loaded.set(f.id, p)
  }
  return p
}

export function fontStackOf(id: string | undefined): string | null {
  const f = fontDef(id)
  return f && f.stack ? f.stack : null
}

/** put the chosen fonts on the page (default = whatever the style uses) */
export function applyFonts(heading: string | undefined, body: string | undefined) {
  const st = document.documentElement.style
  const b = fontStackOf(body)
  const h = fontStackOf(heading)
  void loadFont(body)
  void loadFont(heading)
  if (b) st.setProperty('--font-sans', b)
  else st.removeProperty('--font-sans')
  if (h) st.setProperty('--font-heading', h)
  else st.removeProperty('--font-heading')
}

/* The iPad's native screens draw with the same fonts: they get each chosen font's files (latin and Thai,
 * regular and bold) as app-bundle paths, and load them themselves. */
const FONT_FILES = import.meta.glob('/node_modules/@fontsource/*/files/*-{latin,thai}-{400,600,700}-normal.woff', { query: '?url', import: 'default' }) as Record<string, () => Promise<string>>
const PACKAGE: Partial<Record<FontChoice, string>> = {
  kanit: 'kanit', sarabun: 'sarabun', mitr: 'mitr', chakra: 'chakra-petch', trirong: 'trirong', pridi: 'pridi',
  itim: 'itim', mali: 'mali', charm: 'charm', pattaya: 'pattaya', mono: 'space-mono',
}
/** { 'latin-400': path, 'thai-400': path, 'latin-bold': path, 'thai-bold': path } for a font, or null (the system font) */
export async function nativeFontFiles(id: string | undefined): Promise<Record<string, string> | null> {
  const pkg = PACKAGE[normalizeFont(id)]
  if (!pkg) return null
  const out: Record<string, string> = {}
  for (const sub of ['latin', 'thai']) {
    for (const [w, key] of [['400', '400'], ['600', 'bold'], ['700', 'bold']] as const) {
      if (out[`${sub}-${key}`]) continue
      const load = FONT_FILES[`/node_modules/@fontsource/${pkg}/files/${pkg}-${sub}-${w}-normal.woff`]
      if (load) out[`${sub}-${key}`] = await load()
    }
  }
  return Object.keys(out).length ? out : null
}
