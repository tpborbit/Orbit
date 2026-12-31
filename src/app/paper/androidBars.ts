/* Android: the status and navigation bars take the colours of what's beside them (the desk behind the tabs, the
 * page, the bar along the bottom), with dark or light symbols to match. */
import { useEffect } from 'react'
import { OrbitNative, isAndroidApp } from '../../native'

let pixel: CanvasRenderingContext2D | null = null
/** a CSS colour variable as #rrggbb (the browser resolves color-mix and friends by drawing it) */
function hex(name: string): string {
  const el = document.createElement('div')
  el.style.color = `var(${name})`
  document.body.appendChild(el)
  const v = getComputedStyle(el).color
  el.remove()
  pixel ??= Object.assign(document.createElement('canvas'), { width: 1, height: 1 }).getContext('2d', { willReadFrequently: true })
  if (!pixel) return ''
  pixel.clearRect(0, 0, 1, 1)
  pixel.fillStyle = v
  pixel.fillRect(0, 0, 1, 1)
  return '#' + [...pixel.getImageData(0, 0, 1, 1).data.slice(0, 3)].map((n) => n.toString(16).padStart(2, '0')).join('')
}

export function useAndroidBars(immersive: boolean, tabs: boolean, bar: boolean) {
  useEffect(() => {
    // (inside a notebook the editor colours them itself)
    if (!isAndroidApp || immersive) return
    const send = () => {
      const el = document.documentElement
      const paper = el.classList.contains('ui-paper')
      const top = hex(tabs ? '--desk' : '--bg')
      const bottom = bar ? (paper ? (el.classList.contains('dark') ? '#1f1f1f' : '#f2efe8') : hex('--glass-solid')) : hex('--bg')
      void OrbitNative.shellStart({ json: JSON.stringify({ top, bottom, dark: el.classList.contains('dark') }) }).catch(() => {})
    }
    const soon = () => void requestAnimationFrame(send)
    soon()
    const mo = new MutationObserver(soon)
    mo.observe(document.documentElement, { attributes: true, attributeFilter: ['class', 'data-paper'] })
    return () => mo.disconnect()
  }, [immersive, tabs, bar])
}
