import type { AccentName, CuteAccentName, PaperPalette, Settings, UiStyle } from '../db/types'

export interface AccentDef {
  label: string
  accent: string
  /** text/icon colour on top of a filled accent button */
  on: string
  /** accent used for text on light / dark backgrounds (contrast-safe) */
  textLight: string
  textDark: string
}

export const ACCENTS: Record<AccentName, AccentDef> = {
  blue: { label: 'Blue', accent: '#0a84ff', on: '#ffffff', textLight: '#0066d6', textDark: '#4aa3ff' },
  pink: { label: 'Pastel pink', accent: '#f4a3c0', on: '#3d0f22', textLight: '#c03a72', textDark: '#ffb8d1' },
  lavender: { label: 'Lavender', accent: '#b9a3f5', on: '#1f1147', textLight: '#6a4fd6', textDark: '#cbbcff' },
  mint: { label: 'Mint', accent: '#7fd8b4', on: '#07301f', textLight: '#13835a', textDark: '#8fe6c2' },
  peach: { label: 'Peach', accent: '#ffb88c', on: '#3d1a05', textLight: '#b85a1b', textDark: '#ffc6a3' },
  teal: { label: 'Teal', accent: '#30b0c7', on: '#ffffff', textLight: '#167487', textDark: '#62d3e6' },
  graphite: { label: 'Graphite', accent: '#636366', on: '#ffffff', textLight: '#3a3a3c', textDark: '#d1d1d6' },
}

/** Soft pastels offered while Cute mode is on (text colours keep contrast on light/dark). */
export const CUTE_ACCENTS: Record<CuteAccentName, AccentDef> = {
  pink: { label: 'Bubblegum pink', accent: '#ff9ec7', on: '#4a0f2a', textLight: '#c2306f', textDark: '#ffb3d4' },
  lilac: { label: 'Lilac', accent: '#c3a6ff', on: '#24104f', textLight: '#7048d8', textDark: '#d3bfff' },
  mint: { label: 'Mint', accent: '#8ee0c0', on: '#08341f', textLight: '#14855b', textDark: '#9eebcd' },
  peach: { label: 'Peach', accent: '#ffb38a', on: '#401a04', textLight: '#b8571a', textDark: '#ffc4a4' },
  sky: { label: 'Sky', accent: '#8ccbff', on: '#06284a', textLight: '#1f6fbf', textDark: '#a6d6ff' },
  lemon: { label: 'Lemon', accent: '#ffd86b', on: '#3d2c00', textLight: '#8f6700', textDark: '#ffe08f' },
}

/** Apply an accent to the document as CSS variables (used by every glass component). */
export function applyAccent(name: AccentName, dark: boolean, def?: AccentDef) {
  const a = def ?? ACCENTS[name] ?? ACCENTS.blue
  const st = document.documentElement.style
  st.setProperty('--accent', a.accent)
  st.setProperty('--on-accent', a.on)
  st.setProperty('--accent-text', dark ? a.textDark : a.textLight)
  st.setProperty('--accent-soft', `color-mix(in srgb, ${a.accent} ${dark ? 26 : 18}%, transparent)`)
  st.setProperty('--bg-tint-1', `color-mix(in srgb, ${a.accent} ${dark ? 24 : 30}%, transparent)`)
}

/* ---------------------------------------------------------------------------
 * App styles (Settings → Appearance → Style). Original uses your accent colour, Cute its pastels;
 * the others have a signature colour that is part of the look.
 * ------------------------------------------------------------------------- */

/** Paper theme colours, taken from the 2027 planners: a dark cover ink plus soft tab colours */
export const PAPER_PALETTES: Record<PaperPalette, { label: string; dark: string; mid: string; light: string; sand: string; ink: string; inkDark: string }> = {
  muted: { label: 'Muted', dark: '#4a3b30', mid: '#b9c7cb', light: '#e7c9cb', sand: '#c9b08a', ink: '#2a2520', inkDark: '#d9c3ab' },
  sage: { label: 'Sage', dark: '#4e5a48', mid: '#9ca89c', light: '#dce6da', sand: '#ded8c6', ink: '#27301f', inkDark: '#b9c9b0' },
  blush: { label: 'Blush', dark: '#6c4848', mid: '#baa2a2', light: '#f0dada', sand: '#e4d2c6', ink: '#3a2424', inkDark: '#e2b9b9' },
  pink: { label: 'Pink', dark: '#b85c7e', mid: '#f0b9cc', light: '#fbe1ea', sand: '#f6d9d2', ink: '#4a2232', inkDark: '#f3b3c9' },
  ocean: { label: 'Ocean', dark: '#304254', mid: '#909ca8', light: '#d6e0ea', sand: '#ded8c6', ink: '#1c2834', inkDark: '#a9bfd6' },
}

/** which group a look belongs to: Orbit (Original, Cute, Minimal, Midnight) or Paper */
export const THEME_GROUP: Record<UiStyle, 'orbit' | 'paper'> = { original: 'orbit', cute: 'orbit', minimal: 'orbit', midnight: 'orbit', paper: 'paper' }

export const UI_STYLES: Array<{ id: UiStyle; label: string; hint: string }> = [
  { id: 'original', label: 'Original', hint: 'Frosted glass, soft colour glow' },
  { id: 'cute', label: 'Cute', hint: 'Rounded font, pills, pastels' },
  { id: 'minimal', label: 'Minimal', hint: 'Black & white, flat, thin lines' },
  { id: 'paper', label: 'Paper', hint: 'Calm planner look, serif titles' },
  { id: 'midnight', label: 'Midnight', hint: 'Always dark, glowing violet' },
]

export function uiStyleOf(s: Pick<Settings, 'uiStyle' | 'cute'>): UiStyle {
  return s.uiStyle ?? (s.cute ? 'cute' : 'original')
}

/** a style that is always dark, whatever the Theme setting says */
export const ALWAYS_DARK: UiStyle[] = ['midnight']

export function styleAccent(style: UiStyle, dark: boolean, paper?: PaperPalette): AccentDef | undefined {
  if (style === 'minimal')
    return dark
      ? { label: 'Ink', accent: '#f2f2f2', on: '#0a0a0a', textLight: '#111111', textDark: '#ffffff' }
      : { label: 'Ink', accent: '#111111', on: '#ffffff', textLight: '#111111', textDark: '#ffffff' }
  if (style === 'paper') {
    const p = paper && PAPER_PALETTES[paper]
    if (p) return { label: p.label, accent: dark ? p.inkDark : p.dark, on: dark ? '#1c1916' : '#ffffff', textLight: p.dark, textDark: p.inkDark }
    return { label: 'Terracotta', accent: '#b5532d', on: '#ffffff', textLight: '#9a4222', textDark: '#eb9a72' }
  }
  if (style === 'midnight') return { label: 'Violet', accent: '#8b5cf6', on: '#ffffff', textLight: '#6d3fe0', textDark: '#c4b0ff' }
  return undefined
}

/** browser / status bar colour per style */
export function styleThemeColor(style: UiStyle, dark: boolean): string {
  if (style === 'midnight') return '#09090b'
  if (style === 'minimal') return dark ? '#0a0a0a' : '#ffffff'
  if (style === 'paper') return dark ? '#1c1916' : '#f4efe4'
  return dark ? '#0b0c10' : '#eef0f5'
}
