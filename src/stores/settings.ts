import { useLiveQuery } from 'dexie-react-hooks'
import { useEffect, useState } from 'react'
import { db } from '../db/db'
import { DEFAULT_SETTINGS, normalizeSettings } from '../db/repo'
import type { Settings } from '../db/types'
import { CUTE_ACCENTS, applyAccent } from '../lib/accent'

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
  const dark = s.theme === 'dark' || (s.theme === 'system' && sysDark)
  useEffect(() => {
    const el = document.documentElement
    el.classList.toggle('dark', dark)
    el.classList.toggle('reduce-motion', s.reduceMotion)
    el.classList.toggle('reduce-transparency', s.reduceTransparency)
    el.classList.toggle('cute', !!s.cute)
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', dark ? '#0b0c10' : '#eef0f5')
    // Cute mode uses its own pastel accent, so switching it off brings your usual accent back
    applyAccent(s.accent, dark, s.cute ? CUTE_ACCENTS[s.cuteAccent ?? 'pink'] : undefined)
  }, [dark, s.reduceMotion, s.reduceTransparency, s.accent, s.cute, s.cuteAccent])
  return dark
}

export function useIsDark() {
  const s = useSettings()
  const sysDark = useSystemDark()
  return s.theme === 'dark' || (s.theme === 'system' && sysDark)
}
