/* Crop an imported icon image to a shape (square, rounded, circle, heart, star…).
 * The result is baked into a small transparent PNG, so it looks the same everywhere it's used. */
import { useEffect, useRef, useState } from 'react'
import { GlassButton } from '../../components/glass'
import { cx } from '../../lib/util'
import { CROP_SHAPES, DEFAULT_ROUND, roundedRectPolygon, shapeAspect, shapeIconPath, unitShape, type CropShape } from '../../canvas/cropShapes'

export type IconShape = 'square' | CropShape
type Frame = { x: number; y: number; size: number } // square, in natural pixels

const OUT = 256
const SHAPES: Array<{ id: IconShape; label: string }> = [{ id: 'square', label: 'Square' }, ...CROP_SHAPES]

/** the shape's outline inside a square box (keeps the shape's own proportions, centred) */
function shapeInSquare(shape: IconShape, box: number, round = DEFAULT_ROUND): number[] | null {
  if (shape === 'square') return null
  if (shape === 'rounded') return roundedRectPolygon({ x: 0, y: 0, width: box, height: box }, round)
  const a = shapeAspect(shape)
  const w = a >= 1 ? box : box * a
  const h = a >= 1 ? box / a : box
  const ox = (box - w) / 2
  const oy = (box - h) / 2
  return unitShape(shape).map((v, i) => (i % 2 ? oy + v * h : ox + v * w))
}

export async function bakeIcon(img: HTMLImageElement, f: Frame, shape: IconShape, round = DEFAULT_ROUND): Promise<Blob> {
  const c = document.createElement('canvas')
  c.width = c.height = OUT
  const g = c.getContext('2d')!
  const poly = shapeInSquare(shape, OUT, round)
  if (poly) {
    g.beginPath()
    for (let i = 0; i < poly.length; i += 2) (i ? g.lineTo : g.moveTo).call(g, poly[i], poly[i + 1])
    g.closePath()
    g.clip()
  }
  g.imageSmoothingQuality = 'high'
  g.drawImage(img, f.x, f.y, f.size, f.size, 0, 0, OUT, OUT)
  return await new Promise<Blob>((res, rej) => c.toBlob((b) => (b ? res(b) : rej(new Error('Couldn’t make the icon.'))), 'image/png'))
}

export function IconCropper({ blob, onDone, onCancel }: { blob: Blob; onDone: (icon: Blob, shape: IconShape) => void; onCancel: () => void }) {
  const [img, setImg] = useState<HTMLImageElement | null>(null)
  const [shape, setShape] = useState<IconShape>('rounded')
  const [f, setF] = useState<Frame>({ x: 0, y: 0, size: 1 })
  const [busy, setBusy] = useState(false)
  const [round, setRound] = useState(DEFAULT_ROUND)
  useEffect(() => {
    const url = URL.createObjectURL(blob)
    const im = new Image()
    im.src = url
    let alive = true
    void im.decode().then(() => {
      if (!alive) return
      const s = Math.min(im.naturalWidth, im.naturalHeight)
      setF({ x: (im.naturalWidth - s) / 2, y: (im.naturalHeight - s) / 2, size: s })
      setImg(im)
    })
    return () => {
      alive = false
      URL.revokeObjectURL(url)
    }
  }, [blob])
  const nw = img?.naturalWidth ?? 1
  const nh = img?.naturalHeight ?? 1
  const k = Math.min(300 / nw, 300 / nh)
  const drag = useRef<{ kind: string; sx: number; sy: number; f0: Frame } | null>(null)
  const min = Math.max(8, Math.min(nw, nh) * 0.08)
  const down = (kind: string) => (e: React.PointerEvent) => {
    e.preventDefault()
    e.stopPropagation()
    ;(e.currentTarget as Element).setPointerCapture?.(e.pointerId)
    drag.current = { kind, sx: e.clientX, sy: e.clientY, f0: f }
  }
  const move = (e: React.PointerEvent) => {
    const d = drag.current
    if (!d) return
    const dx = (e.clientX - d.sx) / k
    const dy = (e.clientY - d.sy) / k
    const { x, y, size } = d.f0
    if (d.kind === 'move') return setF({ size, x: Math.max(0, Math.min(nw - size, x + dx)), y: Math.max(0, Math.min(nh - size, y + dy)) })
    // corners: resize the square from the opposite corner
    const left = d.kind.includes('l')
    const top = d.kind.includes('t')
    const ax = left ? x + size : x
    const ay = top ? y + size : y
    const grow = Math.max(left ? -dx : dx, top ? -dy : dy)
    const maxS = Math.min(left ? ax : nw - ax, top ? ay : nh - ay)
    const s = Math.max(min, Math.min(maxS, size + grow))
    setF({ size: s, x: left ? ax - s : ax, y: top ? ay - s : ay })
  }
  const up = () => (drag.current = null)
  const poly = shapeInSquare(shape, f.size * k, round)
  const pts = poly?.map((v, i) => (i % 2 ? v + f.y * k : v + f.x * k))
  const polyStr = pts ? pts.map((v) => v.toFixed(1)).join(' ') : ''
  const frameD = `M${f.x * k} ${f.y * k} h${f.size * k} v${f.size * k} h${-f.size * k} Z`
  let holeD = frameD
  if (pts) {
    holeD = ''
    for (let i = 0; i < pts.length; i += 2) holeD += `${i ? 'L' : 'M'}${pts[i].toFixed(1)} ${pts[i + 1].toFixed(1)} `
    holeD += 'Z'
  }
  const handle = (kind: string, left: number, top: number) => (
    <div
      key={kind}
      onPointerDown={down(kind)}
      aria-label={`Icon crop handle ${kind}`}
      data-testid={`icon-crop-${kind}`}
      className="absolute h-6 w-6 touch-none rounded-full border-2 border-white bg-[var(--accent)] shadow"
      style={{ left, top, transform: 'translate(-50%,-50%)' }}
    />
  )
  return (
    <div data-testid="icon-cropper">
      <div className="mb-3 flex flex-wrap justify-center gap-1" role="radiogroup" aria-label="Icon shape">
        {SHAPES.map((s) => (
          <button
            key={s.id}
            type="button"
            role="radio"
            aria-checked={shape === s.id}
            aria-label={s.label}
            title={s.label}
            onClick={() => setShape(s.id)}
            className={cx('flex h-11 w-11 items-center justify-center rounded-[12px] hover:bg-[var(--hover)]', shape === s.id && 'bg-[var(--accent-soft)] text-[var(--accent-text)]')}
          >
            <svg width={24} height={24} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.8} strokeLinejoin="round">
              {s.id === 'square' ? <rect x={3} y={3} width={18} height={18} rx={1} /> : <path d={shapeIconPath(s.id, 24, 3)} />}
            </svg>
          </button>
        ))}
      </div>
      {shape === 'rounded' && (
        <label className="mb-3 flex items-center justify-center gap-2 text-[13px] text-[var(--text-2)]">
          Corners
          <input type="range" min={0} max={50} value={Math.round(round * 100)} onChange={(e) => setRound(Number(e.target.value) / 100)} aria-label="Corner roundness" className="w-44 accent-[var(--accent)]" />
        </label>
      )}
      <div className="flex justify-center">
        <div className="relative touch-none select-none" style={{ width: nw * k, height: nh * k }} onPointerMove={move} onPointerUp={up} onPointerCancel={up} data-testid="icon-crop-area">
          {img && <img src={img.src} alt="" draggable={false} className="pointer-events-none absolute inset-0 h-full w-full" />}
          <svg className="pointer-events-none absolute inset-0 h-full w-full overflow-visible">
            <path d={`M0 0 H${nw * k} V${nh * k} H0 Z ${holeD}`} fill="rgba(0,0,0,0.5)" fillRule="evenodd" />
            {pts ? (
              <>
                <polygon points={polyStr} fill="none" stroke="#fff" strokeWidth={2.5} strokeLinejoin="round" />
                <polygon points={polyStr} fill="none" stroke="#1d1d1f" strokeWidth={2} strokeDasharray="6 5" strokeLinejoin="round" className="crop-ants" />
              </>
            ) : (
              <path d={frameD} fill="none" stroke="#fff" strokeWidth={2} />
            )}
          </svg>
          <div
            onPointerDown={down('move')}
            className="absolute touch-none border border-dashed border-white/70"
            style={{ left: f.x * k, top: f.y * k, width: f.size * k, height: f.size * k, cursor: 'move' }}
            data-testid="icon-crop-frame"
          />
          {handle('tl', f.x * k, f.y * k)}
          {handle('tr', (f.x + f.size) * k, f.y * k)}
          {handle('bl', f.x * k, (f.y + f.size) * k)}
          {handle('br', (f.x + f.size) * k, (f.y + f.size) * k)}
        </div>
      </div>
      <p className="mt-3 text-center text-[12px] text-[var(--text-2)]">Pick a shape, drag it over the part you want, drag a corner to resize.</p>
      <div className="mt-3 flex justify-end gap-2">
        <GlassButton onClick={onCancel}>Back</GlassButton>
        <GlassButton
          variant="primary"
          disabled={!img || busy}
          data-testid="icon-crop-done"
          onClick={async () => {
            if (!img) return
            setBusy(true)
            try {
              onDone(await bakeIcon(img, f, shape, round), shape)
            } finally {
              setBusy(false)
            }
          }}
        >
          Use icon
        </GlassButton>
      </div>
    </div>
  )
}
