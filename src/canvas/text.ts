import Konva from 'konva'
import type { FontKey, TextData, TextSpan } from '../db/types'

export const FONT_FAMILY =
  "-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, 'Segoe UI', Roboto, 'Noto Sans Thai', 'Helvetica Neue', Arial, sans-serif"

const THAI = "'Thonburi', 'Noto Sans Thai', 'Sukhumvit Set'"
/** Fonts available on iPad/Mac without downloading anything; other systems fall back gracefully. */
export const FONTS: Record<FontKey, { label: string; stack: string }> = {
  sans: { label: 'System', stack: FONT_FAMILY },
  serif: { label: 'Serif', stack: `ui-serif, 'New York', Georgia, 'Times New Roman', ${THAI}, serif` },
  rounded: { label: 'Rounded', stack: `ui-rounded, 'SF Pro Rounded', 'Arial Rounded MT Bold', ${THAI}, sans-serif` },
  mono: { label: 'Mono', stack: `ui-monospace, 'SF Mono', Menlo, Consolas, ${THAI}, monospace` },
  hand: { label: 'Handwritten', stack: `'Noteworthy', 'Chalkboard SE', 'Bradley Hand', 'Comic Sans MS', ${THAI}, cursive` },
  marker: { label: 'Marker', stack: `'Marker Felt', 'Chalkboard SE', 'Comic Sans MS', ${THAI}, fantasy` },
  elegant: { label: 'Elegant', stack: `Didot, 'Bodoni 72', Baskerville, Georgia, ${THAI}, serif` },
  // Thai documents: TH Sarabun New where it's installed, else Sarabun (its open redesign, bundled with Orbit)
  sarabun: { label: 'TH Sarabun New', stack: `'TH Sarabun New', 'THSarabunNew', 'Sarabun', 'Orbit Sarabun', ${THAI}, sans-serif` },
  times: { label: 'Times New Roman', stack: `'Times New Roman', Times, ${THAI}, serif` },
}

/** fonts that come with Orbit (downloaded once, kept for offline): loaded before text in them is drawn */
export async function loadTextFonts(keys: Iterable<FontKey | undefined>) {
  const want = new Set(keys)
  if (!want.has('sarabun')) return
  await Promise.all([import('@fontsource/sarabun/400.css'), import('@fontsource/sarabun/700.css')])
  await Promise.all(['400 16px Sarabun', '700 16px Sarabun', '400 16px Sarabun ก'].map((f) => document.fonts.load(f, 'Aกข').catch(() => [])))
}
export const fontStack = (k?: FontKey) => FONTS[k ?? 'sans']?.stack ?? FONT_FAMILY
export const fontStyle = (d: Pick<TextData, 'bold' | 'italic' | 'variant'>) =>
  [d.italic ? 'italic' : '', d.bold || d.variant === 'heading' ? 'bold' : ''].filter(Boolean).join(' ') || 'normal'

export const TEXT_PAD = {
  text: 4,
  heading: 4,
  sticky: 16,
  callout: 14,
  checklist: 10,
} as const

export const LINE_HEIGHT = 1.3
export const CHECK_ROW = 1.7 // checklist row height multiplier of fontSize

let measurer: Konva.Text | null = null

/** Height that a text object needs for its content at a given width. */
export function measureTextHeight(d: TextData, width: number): number {
  const pad = TEXT_PAD[d.variant]
  if (d.variant === 'checklist') {
    const n = Math.max(1, d.items?.length ?? 0)
    return Math.ceil(pad * 2 + n * d.fontSize * CHECK_ROW)
  }
  if (d.spans?.length && d.text) {
    const h = layoutRich(d, Math.max(10, width - pad * 2)).height + pad * 2
    return Math.ceil(d.variant === 'sticky' ? Math.max(h, width * 0.75) : h)
  }
  measurer ??= new Konva.Text({ fontFamily: FONT_FAMILY, lineHeight: LINE_HEIGHT, wrap: 'word' })
  measurer.setAttrs({
    text: d.text || ' ',
    fontSize: d.fontSize,
    fontFamily: fontStack(d.font),
    fontStyle: fontStyle(d),
    width: Math.max(10, width - pad * 2),
  })
  const h = measurer.height() + pad * 2
  return Math.ceil(d.variant === 'sticky' ? Math.max(h, width * 0.75) : h)
}

export function textDefaults(variant: TextData['variant'], color: string, fontSize: number, font?: FontKey): TextData {
  return { ...textDefaultsBase(variant, color, fontSize), font }
}

function textDefaultsBase(variant: TextData['variant'], color: string, fontSize: number): TextData {
  switch (variant) {
    case 'heading':
      return { variant, text: '', fontSize: Math.max(fontSize, 32), color, fill: '', align: 'left', bold: true }
    case 'sticky':
      return { variant, text: '', fontSize, color: '#1d1d1f', fill: '#ffe680', align: 'left', bold: false }
    case 'callout':
      return { variant, text: '', fontSize, color: '#1d1d1f', fill: '#e6f0ff', align: 'left', bold: false }
    case 'checklist':
      return {
        variant,
        text: '',
        fontSize,
        color,
        fill: '',
        align: 'left',
        bold: false,
        items: [],
      }
    default:
      return { variant: 'text', text: '', fontSize, color, fill: '', align: 'left', bold: false }
  }
}

export const DEFAULT_TEXT_WIDTH: Record<TextData['variant'], number> = {
  text: 320,
  heading: 420,
  sticky: 220,
  callout: 340,
  checklist: 300,
}

/* ------------------------- styled parts of a box ------------------------- */

export interface RichPiece {
  x: number
  /** middle of the line (draw with textBaseline 'middle') */
  y: number
  text: string
  font: string
  size: number
  color: string
  underline: boolean
  width: number
}

let measureCtx: CanvasRenderingContext2D | null = null
const cssFont = (d: TextData, sp: TextSpan | undefined) => {
  const b = sp?.b ?? (d.bold || d.variant === 'heading')
  const i = sp?.i ?? !!d.italic
  const z = sp?.z ?? d.fontSize
  return { font: `${i ? 'italic ' : ''}${b ? 'bold ' : ''}${z}px ${fontStack(d.font)}`, size: z }
}

/** lays out text whose parts have their own bold / italic / underline / colour / size (word wrap, like the plain text) */
export function layoutRich(d: TextData, width: number, color = d.color): { pieces: RichPiece[]; height: number } {
  measureCtx ??= document.createElement('canvas').getContext('2d')
  const ctx = measureCtx!
  const text = d.text ?? ''
  const spans = [...(d.spans ?? [])].sort((a, b) => a.s - b.s)
  // style runs covering the whole text
  const runs: { t: string; sp?: TextSpan }[] = []
  let at = 0
  for (const sp of spans) {
    const s = Math.max(at, Math.min(text.length, sp.s)), e = Math.max(s, Math.min(text.length, sp.e))
    if (s > at) runs.push({ t: text.slice(at, s) })
    if (e > s) runs.push({ t: text.slice(s, e), sp })
    at = Math.max(at, e)
  }
  if (at < text.length) runs.push({ t: text.slice(at) })
  type Tok = { t: string; sp?: TextSpan; w: number; font: string; size: number; nl?: boolean; space?: boolean }
  const toks: Tok[] = []
  for (const r of runs) {
    const f = cssFont(d, r.sp)
    ctx.font = f.font
    for (const m of r.t.match(/\n|[^\S\n]+|[^\s]+/g) ?? []) {
      if (m === '\n') { toks.push({ t: '', w: 0, font: f.font, size: f.size, nl: true, sp: r.sp }); continue }
      const space = /^\s+$/.test(m)
      const w = ctx.measureText(m).width
      if (!space && w > width) {
        // a word longer than the line (or Thai, with no spaces): broken by letters
        let cur = ''
        for (const ch of Array.from(m)) {
          if (cur && ctx.measureText(cur + ch).width > width) { toks.push({ t: cur, sp: r.sp, w: ctx.measureText(cur).width, font: f.font, size: f.size }); cur = '' }
          cur += ch
        }
        if (cur) toks.push({ t: cur, sp: r.sp, w: ctx.measureText(cur).width, font: f.font, size: f.size })
      } else toks.push({ t: m, sp: r.sp, w, font: f.font, size: f.size, space })
    }
  }
  const lines: Tok[][] = [[]]
  let lw = 0
  for (const k of toks) {
    if (k.nl) { lines.push([]); lw = 0; continue }
    const line = lines[lines.length - 1]
    if (!k.space && lw + k.w > width && line.some((x) => !x.space)) {
      while (line.length && line[line.length - 1].space) line.pop()
      lines.push([k]); lw = k.w; continue
    }
    if (k.space && !line.length && lines.length > 1) continue
    line.push(k); lw += k.w
  }
  const pieces: RichPiece[] = []
  let y = 0
  for (const line of lines) {
    const lh = Math.max(d.fontSize, ...line.map((k) => k.size)) * LINE_HEIGHT
    const total = line.reduce((n, k) => n + k.w, 0)
    let x = d.align === 'center' ? (width - total) / 2 : d.align === 'right' ? width - total : 0
    for (const k of line) {
      if (k.t) pieces.push({ x, y: y + lh / 2, text: k.t, font: k.font, size: k.size, color: k.sp?.c ?? color, underline: k.sp?.u ?? !!d.underline, width: k.w })
      x += k.w
    }
    y += lh
  }
  return { pieces, height: y }
}
