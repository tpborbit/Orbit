import { useEffect, useState } from 'react'
import { nanoid } from 'nanoid'
import { format } from 'date-fns'

export const newId = () => nanoid(12)
export const nowIso = () => new Date().toISOString()

/** Local calendar date string (yyyy-MM-dd) for an instant. */
export const toDateKey = (d: Date | number = new Date()) => format(d, 'yyyy-MM-dd')

/** Parse a yyyy-MM-dd string as a *local* date (not UTC). */
export const fromDateKey = (key: string) => {
  const [y, m, d] = key.split('-').map(Number)
  return new Date(y, m - 1, d)
}

export const clamp = (v: number, min: number, max: number) => Math.min(max, Math.max(min, v))

export const cx = (...parts: Array<string | false | null | undefined>) => parts.filter(Boolean).join(' ')

export function formatMinutes(min: number) {
  const m = Math.round(min)
  if (m < 60) return `${m}m`
  const h = Math.floor(m / 60)
  const r = m % 60
  return r ? `${h}h ${r}m` : `${h}h`
}

export function formatClock(ms: number) {
  const total = Math.max(0, Math.ceil(ms / 1000))
  const h = Math.floor(total / 3600)
  const m = Math.floor((total % 3600) / 60)
  const s = total % 60
  const mm = String(m).padStart(2, '0')
  const ss = String(s).padStart(2, '0')
  return h > 0 ? `${h}:${mm}:${ss}` : `${mm}:${ss}`
}

export function formatBytes(n: number) {
  if (n < 1024) return `${n} B`
  if (n < 1024 * 1024) return `${(n / 1024).toFixed(1)} KB`
  if (n < 1024 * 1024 * 1024) return `${(n / 1024 / 1024).toFixed(1)} MB`
  return `${(n / 1024 / 1024 / 1024).toFixed(2)} GB`
}

export function downloadBlob(blob: Blob, filename: string) {
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = filename
  document.body.appendChild(a)
  a.click()
  a.remove()
  setTimeout(() => URL.revokeObjectURL(url), 10_000)
}

export function debounce<A extends unknown[]>(fn: (...args: A) => void, ms: number) {
  let t: ReturnType<typeof setTimeout> | undefined
  let last: A | null = null
  const d = (...args: A) => {
    last = args
    if (t) clearTimeout(t)
    t = setTimeout(() => {
      t = undefined
      const a = last
      last = null
      if (a) fn(...a)
    }, ms)
  }
  /** Run a pending call now (no-op if nothing is pending). */
  d.flush = () => {
    if (t) clearTimeout(t)
    t = undefined
    const a = last
    last = null
    if (a) fn(...a)
  }
  d.cancel = () => {
    if (t) clearTimeout(t)
    t = undefined
    last = null
  }
  return d
}

export const PALETTE = [
  '#1d1d1f',
  '#ff3b30',
  '#ff9500',
  '#ffcc00',
  '#34c759',
  '#00c7be',
  '#0a84ff',
  '#5e5ce6',
  '#bf5af2',
  '#ff2d55',
  '#8e8e93',
  '#ffffff',
]

export const PROJECT_COLORS = ['#0a84ff', '#5e5ce6', '#bf5af2', '#ff2d55', '#ff9500', '#34c759', '#00c7be', '#8e8e93']

/** true on phones / narrow windows (< 700 px), where the editor uses its two-row toolbar */
export function useNarrow() {
  const q = '(max-width: 699px)'
  const [narrow, setNarrow] = useState(() => typeof window !== 'undefined' && window.matchMedia(q).matches)
  useEffect(() => {
    const m = window.matchMedia(q)
    const on = () => setNarrow(m.matches)
    m.addEventListener('change', on)
    return () => m.removeEventListener('change', on)
  }, [])
  return narrow
}
