import type { PaperBackground, PaperColor, PaperPattern } from '../db/types'

export interface PaperStyle {
  bg: string
  line: string
  dot: string
  ink: string // default contrasting ink
  card: string
  cardBorder: string
  cardText: string
  cardText2: string
}

const LIGHT: Omit<PaperStyle, 'bg'> = {
  line: 'rgba(30,40,80,0.10)',
  dot: 'rgba(30,40,80,0.24)',
  ink: '#1d1d1f',
  card: '#ffffff',
  cardBorder: 'rgba(0,0,0,0.08)',
  cardText: '#1d1d1f',
  cardText2: 'rgba(29,29,31,0.6)',
}
const DARK: Omit<PaperStyle, 'bg'> = {
  line: 'rgba(255,255,255,0.08)',
  dot: 'rgba(255,255,255,0.22)',
  ink: '#f5f5f7',
  card: '#2a2b31',
  cardBorder: 'rgba(255,255,255,0.1)',
  cardText: '#f5f5f7',
  cardText2: 'rgba(245,245,247,0.6)',
}

export function paperStyle(color: PaperColor, appDark: boolean): PaperStyle {
  switch (color) {
    case 'white':
      return { bg: '#ffffff', ...LIGHT }
    case 'cream':
      return { bg: '#fbf6e9', ...LIGHT, line: 'rgba(120,90,40,0.13)', dot: 'rgba(120,90,40,0.28)' }
    case 'dark':
      return { bg: '#1c1d21', ...DARK }
    case 'transparent':
    default:
      return appDark ? { bg: 'transparent', ...DARK } : { bg: 'transparent', ...LIGHT }
  }
}

export const PAPER_COLORS: Array<{ value: PaperColor; label: string; swatch: string }> = [
  { value: 'white', label: 'White', swatch: '#ffffff' },
  { value: 'cream', label: 'Cream', swatch: '#fbf6e9' },
  { value: 'dark', label: 'Dark', swatch: '#1c1d21' },
  { value: 'transparent', label: 'Glass', swatch: 'linear-gradient(135deg,#cfe0ff,#ffd6e6)' },
]
export const PAPER_PATTERNS: Array<{ value: PaperPattern; label: string }> = [
  { value: 'none', label: 'Plain' },
  { value: 'lined', label: 'Lined' },
  { value: 'dotted', label: 'Dotted' },
  { value: 'grid', label: 'Grid' },
]

export const GRID = 24

/**
 * Draw a paper pattern into a 2D context for the given world rectangle.
 * `scale` is the current zoom so lines stay 1 screen pixel and patterns thin out when zoomed far out.
 */
export function drawPattern(
  ctx: CanvasRenderingContext2D,
  bg: PaperBackground,
  style: PaperStyle,
  rect: { x: number; y: number; width: number; height: number },
  scale: number,
) {
  if (bg.pattern === 'none') return
  let step = GRID
  while (step * scale < 10) step *= 2
  const x0 = Math.floor(rect.x / step) * step
  const y0 = Math.floor(rect.y / step) * step
  const x1 = rect.x + rect.width
  const y1 = rect.y + rect.height
  const lw = 1 / scale
  ctx.save()
  if (bg.pattern === 'dotted') {
    ctx.fillStyle = style.dot
    const r = Math.max(0.9 / scale, 0.6)
    for (let x = x0; x <= x1; x += step) {
      for (let y = y0; y <= y1; y += step) {
        ctx.beginPath()
        ctx.arc(x, y, r, 0, Math.PI * 2)
        ctx.fill()
      }
    }
  } else {
    ctx.strokeStyle = style.line
    ctx.lineWidth = lw
    ctx.beginPath()
    if (bg.pattern === 'grid') {
      for (let x = x0; x <= x1; x += step) {
        ctx.moveTo(x, rect.y)
        ctx.lineTo(x, y1)
      }
    }
    for (let y = y0; y <= y1; y += step) {
      ctx.moveTo(rect.x, y)
      ctx.lineTo(x1, y)
    }
    ctx.stroke()
  }
  ctx.restore()
}
