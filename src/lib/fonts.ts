/* App fonts (Settings → Appearance): one for headings, one for everything else.
 * Bundled fonts load only when chosen (and are then kept for offline use). Thai-capable fonts
 * cover English too; the others fall back to the system Thai font for Thai letters. */
import type { FontChoice } from '../db/types'

const THAI = "'Noto Sans Thai', 'Thonburi', 'Leelawadee UI', sans-serif"

export const FONT_CHOICES: Array<{ id: FontChoice; label: string; stack: string; thai: boolean; load?: () => Promise<unknown> }> = [
  { id: 'default', label: 'Style default', stack: '', thai: true },
  { id: 'system', label: 'System', stack: `-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, 'Segoe UI', Roboto, ${THAI}`, thai: true },
  { id: 'rounded', label: 'Rounded', stack: `ui-rounded, 'SF Pro Rounded', 'Nunito Variable', Nunito, ${THAI}`, thai: false },
  {
    id: 'serif',
    label: 'Serif',
    stack: "'Iowan Old Style', Palatino, Charter, Georgia, 'Noto Serif Thai Variable', 'Noto Serif Thai', serif",
    thai: true,
    load: () => import('@fontsource-variable/noto-serif-thai/index.css'),
  },
  { id: 'inter', label: 'Inter', stack: `'Inter Variable', Inter, ${THAI}`, thai: false, load: () => import('@fontsource-variable/inter/index.css') },
  { id: 'kanit', label: 'Kanit', stack: `'Kanit', ${THAI}`, thai: true, load: () => Promise.all([import('@fontsource/kanit/400.css'), import('@fontsource/kanit/600.css')]) },
  { id: 'prompt', label: 'Prompt', stack: `'Prompt', ${THAI}`, thai: true, load: () => Promise.all([import('@fontsource/prompt/400.css'), import('@fontsource/prompt/600.css')]) },
  { id: 'sarabun', label: 'Sarabun', stack: `'Sarabun', ${THAI}`, thai: true, load: () => Promise.all([import('@fontsource/sarabun/400.css'), import('@fontsource/sarabun/600.css')]) },
  {
    id: 'plex-thai',
    label: 'IBM Plex Thai',
    stack: `'IBM Plex Sans Thai', ${THAI}`,
    thai: true,
    load: () => Promise.all([import('@fontsource/ibm-plex-sans-thai/400.css'), import('@fontsource/ibm-plex-sans-thai/600.css')]),
  },
  { id: 'mono', label: 'Mono', stack: `ui-monospace, 'SF Mono', Menlo, Consolas, monospace, ${THAI}`, thai: false },
]

const loaded = new Map<FontChoice, Promise<unknown>>()
export function loadFont(id: FontChoice | undefined): Promise<unknown> {
  const f = FONT_CHOICES.find((x) => x.id === id)
  if (!f?.load) return Promise.resolve()
  let p = loaded.get(f.id)
  if (!p) {
    p = f.load().catch(() => loaded.delete(f.id))
    loaded.set(f.id, p)
  }
  return p
}

export function fontStackOf(id: FontChoice | undefined): string | null {
  const f = FONT_CHOICES.find((x) => x.id === id)
  return f && f.stack ? f.stack : null
}

/** put the chosen fonts on the page (default = whatever the style uses) */
export function applyFonts(heading: FontChoice | undefined, body: FontChoice | undefined) {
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
