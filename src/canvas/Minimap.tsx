import { useEffect, useRef } from 'react'
import type { CanvasObject, Viewport } from '../db/types'
import { objectBounds, unionRects, type Pt, type Rect } from './geometry'

const W = 200
const H = 140

/** Overview of all content with the current viewport; tap/drag to navigate. */
export function Minimap({
  objects,
  view,
  size,
  onNavigate,
  dark,
}: {
  objects: Record<string, CanvasObject>
  view: Viewport
  size: { width: number; height: number }
  onNavigate: (worldCenter: Pt) => void
  dark: boolean
}) {
  const ref = useRef<HTMLCanvasElement>(null)
  const mapRef = useRef<{ k: number; ox: number; oy: number } | null>(null)

  useEffect(() => {
    const c = ref.current
    if (!c) return
    const dpr = window.devicePixelRatio || 1
    c.width = W * dpr
    c.height = H * dpr
    const ctx = c.getContext('2d')!
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0)
    ctx.clearRect(0, 0, W, H)
    const vr: Rect = { x: -view.x / view.scale, y: -view.y / view.scale, width: size.width / view.scale, height: size.height / view.scale }
    const objs = Object.values(objects).filter((o) => o.type !== 'connector')
    const content = unionRects([...objs.map(objectBounds), vr])!
    const pad = 8
    const k = Math.min((W - pad * 2) / content.width, (H - pad * 2) / content.height)
    const ox = pad + (W - pad * 2 - content.width * k) / 2 - content.x * k
    const oy = pad + (H - pad * 2 - content.height * k) / 2 - content.y * k
    mapRef.current = { k, ox, oy }
    for (const o of objs) {
      const b = objectBounds(o)
      ctx.fillStyle =
        o.type === 'stroke' ? (dark ? 'rgba(255,255,255,0.55)' : 'rgba(0,0,0,0.45)') : o.type === 'pdfPage' || o.type === 'image' ? 'rgba(10,132,255,0.45)' : 'rgba(255,149,0,0.55)'
      ctx.fillRect(ox + b.x * k, oy + b.y * k, Math.max(1, b.width * k), Math.max(1, b.height * k))
    }
    ctx.strokeStyle = '#0a84ff'
    ctx.lineWidth = 1.5
    ctx.fillStyle = 'rgba(10,132,255,0.08)'
    ctx.fillRect(ox + vr.x * k, oy + vr.y * k, vr.width * k, vr.height * k)
    ctx.strokeRect(ox + vr.x * k, oy + vr.y * k, vr.width * k, vr.height * k)
  }, [objects, view, size, dark])

  const nav = (e: React.PointerEvent) => {
    const m = mapRef.current
    if (!m) return
    const r = ref.current!.getBoundingClientRect()
    onNavigate({ x: (e.clientX - r.left - m.ox) / m.k, y: (e.clientY - r.top - m.oy) / m.k })
  }

  return (
    <div className="glass glass-lg overflow-hidden rounded-[18px] p-1">
      <canvas
        ref={ref}
        style={{ width: W, height: H, touchAction: 'none' }}
        aria-label="Minimap"
        onPointerDown={(e) => {
          e.currentTarget.setPointerCapture(e.pointerId)
          nav(e)
        }}
        onPointerMove={(e) => e.buttons && nav(e)}
      />
    </div>
  )
}
