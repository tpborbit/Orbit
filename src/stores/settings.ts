import { useLiveQuery } from 'dexie-react-hooks'
import { useEffect, useState } from 'react'
import { db } from '../db/db'
import { DEFAULT_SETTINGS, normalizeSettings } from '../db/repo'
import type { Settings } from '../db/types'
import { applyFonts } from '../lib/fonts'
import { ALWAYS_DARK, CUTE_ACCENTS, applyAccent, styleAccent, styleThemeColor, uiStyleOf } from '../lib/accent'

export function useSettings(): Settings {
  const s = useLiveQuery(() => db.settings.get('settings'), [])
  return s ? normalizeSettings(s) : DEFAULT_SETTINGS
}

function useSystemDark() {
  const [dark, setDark] = useState(() => window.matchMedia('(prefers-color-scheme: dark)').matches)
  useEffect(() => {
    const mq = window.matchMedia('(prefers-color-scheme: dark)')
    const on = () => setDark(mq.matches)
    mq.addEventListener('change', on)
    return () => mq.removeEventListener('change', on)
  }, [])
  return dark
}

/** Applies theme / accessibility classes to <html>. */
export function useApplyTheme() {
  const s = useSettings()
  const sysDark = useSystemDark()
  const style = uiStyleOf(s)
  const dark = ALWAYS_DARK.includes(style) || s.theme === 'dark' || (s.theme === 'system' && sysDark)
  useEffect(() => {
    const el = document.documentElement
    el.classList.toggle('dark', dark)
    el.classList.toggle('reduce-motion', s.reduceMotion)
    el.classList.toggle('reduce-transparency', s.reduceTransparency)
    el.classList.toggle('cute', style === 'cute')
    for (const k of ['minimal', 'paper', 'midnight']) el.classList.toggle('ui-' + k, style === k)
    el.dataset.uiStyle = style
    if (style === 'paper' && s.paperPalette) el.dataset.paper = s.paperPalette
    else delete el.dataset.paper
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', styleThemeColor(style, dark))
    // Cute and the other styles bring their own colour; Original uses your accent
    applyAccent(s.accent, dark, style === 'cute' ? CUTE_ACCENTS[s.cuteAccent ?? 'pink'] : styleAccent(style, dark, s.paperPalette))
  }, [dark, s.reduceMotion, s.reduceTransparency, s.accent, style, s.cuteAccent, s.paperPalette])
  useEffect(() => applyFonts(s.headingFont, s.bodyFont), [s.headingFont, s.bodyFont])
  return dark
}

export function useIsDark() {
  const s = useSettings()
  const sysDark = useSystemDark()
  return ALWAYS_DARK.includes(uiStyleOf(s)) || s.theme === 'dark' || (s.theme === 'system' && sysDark)
}
