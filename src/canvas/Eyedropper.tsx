/* Eye dropper: pick any colour visible on the page (ink, PDF, photos).
 * The palette asks for a colour (requestEyedropper); the editor shows a full-screen picker over
 * the canvas with a magnifying loupe. Drag to aim, let go to pick. Works with finger, Pencil, mouse. */
import { useEffect, useRef, useState } from 'react'
import { create } from 'zustand'
import { Pipette, X } from 'lucide-react'
import type Konva from 'konva'

export const useEyedropper = create<{ onPick: ((hex: string) => void) | null }>(() => ({ onPick: null }))
export const requestEyedropper = (onPick: (hex: string) => void) => useEyedropper.setState({ onPick })

const hex = (r: number, g: number, b: number) => '#' + [r, g, b].map((v) => v.toString(16).padStart(2, '0')).join('')
const ZOOM = 11 // loupe shows 11×11 page pixels
const LOUPE = 110

export function EyedropperOverlay({ stage }: { stage: () => Konva.Stage | null }) {
  const onPick = useEyedropper((s) => s.onPick)
  const host = useRef<HTMLDivElement>(null)
  const loupe = useRef<HTMLCanvasElement>(null)
  const snap = useRef<{ canvas: HTMLCanvasElement; ctx: CanvasRenderingContext2D; left: number; top: number; ratio: number } | null>(null)
  const [aim, setAim] = useState<{ x: number; y: number; color: string } | null>(null)
  const down = useRef<number | null>(null)
  const stageRef = useRef(stage)
  stageRef.current = stage

  // take one snapshot of what's on screen when the picker opens
  useEffect(() => {
    if (!onPick) return
    const st = stageRef.current()
    if (!st) return
    const ratio = Math.min(2, window.devicePixelRatio || 1)
    const canvas = st.toCanvas({ pixelRatio: ratio })
    const r = st.container().getBoundingClientRect()
    snap.current = { canvas, ctx: canvas.getContext('2d', { willReadFrequently: true })!, left: r.left, top: r.top, ratio }
    return () => {
      snap.current = null
      setAim(null)
    }
  }, [onPick])

  useEffect(() => {
    if (!onPick) return
    const key = (e: KeyboardEvent) => e.key === 'Escape' && useEyedropper.setState({ onPick: null })
    window.addEventListener('keydown', key)
    return () => window.removeEventListener('keydown', key)
  }, [onPick])

  if (!onPick) return null

  const sample = (cx: number, cy: number) => {
    const s = snap.current
    if (!s) return null
    const x = Math.round((cx - s.left) * s.ratio)
    const y = Math.round((cy - s.top) * s.ratio)
    if (x < 0 || y < 0 || x >= s.canvas.width || y >= s.canvas.height) return null
    const d = s.ctx.getImageData(x, y, 1, 1).data
    // transparent = the empty canvas background
    const color = d[3] < 10 ? '#ffffff' : hex(d[0], d[1], d[2])
    // magnified view
    const l = loupe.current
    if (l) {
      const lc = l.getContext('2d')!
      lc.imageSmoothingEnabled = false
      lc.fillStyle = '#fff'
      lc.fillRect(0, 0, LOUPE, LOUPE)
      const half = Math.floor(ZOOM / 2)
      lc.drawImage(s.canvas, x - half, y - half, ZOOM, ZOOM, 0, 0, LOUPE, LOUPE)
      const cell = LOUPE / ZOOM
      lc.strokeStyle = 'rgba(0,0,0,0.6)'
      lc.lineWidth = 1.5
      lc.strokeRect(half * cell, half * cell, cell, cell)
    }
    return color
  }
  const aimAt = (e: React.PointerEvent) => {
    const color = sample(e.clientX, e.clientY)
    if (color) setAim({ x: e.clientX, y: e.clientY, color })
    return color
  }
  const finish = (color: string | null) => {
    const cb = onPick
    useEyedropper.setState({ onPick: null })
    if (color) cb(color)
  }

  return (
    <div
      ref={host}
      className="fixed inset-0 z-[95] cursor-crosshair touch-none select-none"
      data-testid="eyedropper"
      onPointerDown={(e) => {
        down.current = e.pointerId
        try {
          ;(e.currentTarget as Element).setPointerCapture(e.pointerId)
        } catch {
          /* ignore */
        }
        aimAt(e)
      }}
      onPointerMove={(e) => {
        if (down.current === e.pointerId || e.pointerType === 'mouse') aimAt(e)
      }}
      onPointerUp={(e) => {
        if (down.current !== e.pointerId) return
        down.current = null
        finish(aimAt(e))
      }}
    >
      <div className="pointer-events-none absolute inset-x-0 top-3 flex justify-center">
        <div className="glass glass-strong pointer-events-auto flex items-center gap-2 rounded-full py-1.5 pr-1.5 pl-3.5 text-[13px] font-medium shadow-lg" onPointerDown={(e) => e.stopPropagation()}>
          <Pipette size={16} className="text-[var(--accent-text)]" />
          Drag to a colour on the page, then let go
          <button className="flex h-8 w-8 items-center justify-center rounded-full hover:bg-[var(--hover)]" onClick={() => finish(null)} aria-label="Cancel eye dropper" data-testid="eyedropper-cancel">
            <X size={16} />
          </button>
        </div>
      </div>
      <div
        className="pointer-events-none absolute flex flex-col items-center gap-1"
        style={{ left: (aim?.x ?? -999) - LOUPE / 2, top: (aim?.y ?? -999) - LOUPE - 46, visibility: aim ? 'visible' : 'hidden' }}
      >
        <div className="overflow-hidden rounded-full border-[5px] shadow-[0_6px_20px_rgba(0,0,0,0.3)]" style={{ width: LOUPE, height: LOUPE, borderColor: aim?.color ?? '#fff' }}>
          <canvas ref={loupe} width={LOUPE} height={LOUPE} className="block" />
        </div>
        <span className="rounded-full bg-black/70 px-2 py-0.5 font-mono text-[12px] text-white" data-testid="eyedropper-hex">
          {aim?.color}
        </span>
      </div>
    </div>
  )
}
