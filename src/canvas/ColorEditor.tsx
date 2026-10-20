import { useEffect, useRef, useState } from 'react'
import { clamp } from '../lib/util'

/* Colour maths (HSV ↔ hex) */
export function hexToHsv(hex: string): [number, number, number] {
  const m = /^#?([0-9a-f]{6})$/i.exec(hex.trim())
  const n = m ? parseInt(m[1], 16) : 0
  const r = ((n >> 16) & 255) / 255
  const g = ((n >> 8) & 255) / 255
  const b = (n & 255) / 255
  const max = Math.max(r, g, b)
  const min = Math.min(r, g, b)
  const d = max - min
  let h = 0
  if (d) {
    if (max === r) h = ((g - b) / d) % 6
    else if (max === g) h = (b - r) / d + 2
    else h = (r - g) / d + 4
    h *= 60
    if (h < 0) h += 360
  }
  return [h, max ? d / max : 0, max]
}

export function hsvToHex(h: number, s: number, v: number) {
  const c = v * s
  const x = c * (1 - Math.abs(((h / 60) % 2) - 1))
  const m = v - c
  const [r, g, b] = h < 60 ? [c, x, 0] : h < 120 ? [x, c, 0] : h < 180 ? [0, c, x] : h < 240 ? [0, x, c] : h < 300 ? [x, 0, c] : [c, 0, x]
  const to = (n: number) => Math.round((n + m) * 255).toString(16).padStart(2, '0')
  return `#${to(r)}${to(g)}${to(b)}`
}

function useDrag(onMove: (fx: number, fy: number) => void) {
  const ref = useRef<HTMLDivElement>(null)
  const handlers = {
    onPointerDown: (e: React.PointerEvent) => {
      e.preventDefault()
      e.currentTarget.setPointerCapture(e.pointerId)
      const r = ref.current!.getBoundingClientRect()
      onMove(clamp((e.clientX - r.left) / r.width, 0, 1), clamp((e.clientY - r.top) / r.height, 0, 1))
    },
    onPointerMove: (e: React.PointerEvent) => {
      if (!e.buttons && e.pointerType === 'mouse') return
      if (!e.currentTarget.hasPointerCapture(e.pointerId)) return
      const r = ref.current!.getBoundingClientRect()
      onMove(clamp((e.clientX - r.left) / r.width, 0, 1), clamp((e.clientY - r.top) / r.height, 0, 1))
    },
  }
  return { ref, handlers }
}

/**
 * Touch-friendly colour picker (works the same on iPad; doesn't rely on the
 * browser's native colour input).
 */
export function ColorEditor({ value, onChange }: { value: string; onChange: (hex: string) => void }) {
  const [hsv, setHsv] = useState(() => hexToHsv(value))
  const [hexText, setHexText] = useState(value)
  useEffect(() => {
    setHexText(hsvToHex(...hsv))
  }, [hsv])
  const emit = (h: number, s: number, v: number) => {
    setHsv([h, s, v])
    onChange(hsvToHex(h, s, v))
  }
  const sv = useDrag((fx, fy) => emit(hsv[0], fx, 1 - fy))
  const hue = useDrag((fx) => emit(fx * 360, hsv[1], hsv[2]))
  const [h, s, v] = hsv
  return (
    <div className="flex flex-col gap-3" data-testid="color-editor">
      <div
        ref={sv.ref}
        {...sv.handlers}
        className="relative h-40 w-full cursor-crosshair touch-none rounded-[12px]"
        style={{ background: `linear-gradient(to top, #000, transparent), linear-gradient(to right, #fff, transparent), hsl(${h} 100% 50%)` }}
        aria-label="Saturation and brightness"
      >
        <span
          className="pointer-events-none absolute h-5 w-5 -translate-x-1/2 -translate-y-1/2 rounded-full border-2 border-white shadow-[0_0_0_1px_rgba(0,0,0,0.3)]"
          style={{ left: `${s * 100}%`, top: `${(1 - v) * 100}%`, background: hsvToHex(h, s, v) }}
        />
      </div>
      <div
        ref={hue.ref}
        {...hue.handlers}
        className="relative h-7 w-full cursor-pointer touch-none rounded-full"
        style={{ background: 'linear-gradient(to right, #f00, #ff0, #0f0, #0ff, #00f, #f0f, #f00)' }}
        aria-label="Hue"
      >
        <span
          className="pointer-events-none absolute top-1/2 h-7 w-7 -translate-x-1/2 -translate-y-1/2 rounded-full border-[3px] border-white shadow-[0_0_0_1px_rgba(0,0,0,0.3)]"
          style={{ left: `${(h / 360) * 100}%`, background: `hsl(${h} 100% 50%)` }}
        />
      </div>
      <div className="flex items-center gap-2">
        <span className="h-9 w-9 shrink-0 rounded-full border border-black/10" style={{ background: hsvToHex(h, s, v) }} />
        <input
          className="field h-9 min-h-9 flex-1 py-1 font-mono text-[14px] uppercase"
          value={hexText}
          aria-label="Hex colour"
          onChange={(e) => {
            setHexText(e.target.value)
            if (/^#?[0-9a-f]{6}$/i.test(e.target.value.trim())) {
              const hex = e.target.value.trim().startsWith('#') ? e.target.value.trim() : `#${e.target.value.trim()}`
              setHsv(hexToHsv(hex))
              onChange(hex.toLowerCase())
            }
          }}
        />
      </div>
    </div>
  )
}
