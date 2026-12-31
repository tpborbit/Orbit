/* A canvas drawn in code, sharp on any screen, and the steam that rises over a room. */
import { useLayoutEffect, useRef } from 'react'

export function Pic({ w, h, draw, className, style, label, testid }: { w: number; h: number; draw: (c: CanvasRenderingContext2D) => void; className?: string; style?: React.CSSProperties; label?: string; testid?: string }) {
  const ref = useRef<HTMLCanvasElement>(null)
  useLayoutEffect(() => {
    const cv = ref.current
    const c = cv?.getContext('2d')
    if (!cv || !c || w <= 0 || h <= 0) return
    const k = Math.min(3, window.devicePixelRatio || 1)
    const pw = Math.round(w * k), ph = Math.round(h * k)
    if (cv.width !== pw || cv.height !== ph) {
      cv.width = pw
      cv.height = ph
    }
    c.setTransform(k, 0, 0, k, 0, 0)
    c.clearRect(0, 0, w, h)
    c.save()
    draw(c)
    c.restore()
  })
  return <canvas ref={ref} className={className} style={{ width: w, height: h, ...style }} role={label ? 'img' : undefined} aria-label={label} aria-hidden={label ? undefined : true} data-testid={testid} />
}

/** three soft lines of steam from (x, y), `height` tall; `k` = the picture's thousandth */
export function Steam({ at, w, h }: { at: { x: number; y: number; height: number; k: number }; w: number; h: number }) {
  return (
    <svg className="fr-steam" width={w} height={h} viewBox={`0 0 ${w} ${h}`} style={{ overflow: 'visible' }} aria-hidden>
      {[0, 1, 2].map((i) => {
        const tall = at.height * (i === 1 ? 1 : 0.8)
        const x = at.x + (i - 1) * 70 * at.k
        const y = at.y - (i === 1 ? 30 * at.k : 0)
        const q = 34 * at.k
        return <path key={i} d={`M${x} ${y} C${x - q} ${y - tall * 0.33} ${x + q} ${y - tall * 0.66} ${x} ${y - tall}`} fill="none" stroke="#fff" strokeOpacity="0.6" strokeWidth={14 * at.k} strokeLinecap="round" style={{ animationDelay: `${i * 1.1}s` }} />
      })}
    </svg>
  )
}
