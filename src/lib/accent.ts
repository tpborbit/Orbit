import type { AccentName, CuteAccentName } from '../db/types'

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
