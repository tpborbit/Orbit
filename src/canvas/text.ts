import Konva from 'konva'
import type { TextData } from '../db/types'

export const FONT_FAMILY =
  "-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, 'Segoe UI', Roboto, 'Noto Sans Thai', 'Helvetica Neue', Arial, sans-serif"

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
  measurer ??= new Konva.Text({ fontFamily: FONT_FAMILY, lineHeight: LINE_HEIGHT, wrap: 'word' })
  measurer.setAttrs({
    text: d.text || ' ',
    fontSize: d.fontSize,
    fontStyle: d.bold || d.variant === 'heading' ? 'bold' : 'normal',
    width: Math.max(10, width - pad * 2),
  })
  const h = measurer.height() + pad * 2
  return Math.ceil(d.variant === 'sticky' ? Math.max(h, width * 0.75) : h)
}

export function textDefaults(variant: TextData['variant'], color: string, fontSize: number): TextData {
  switch (variant) {
    case 'heading':
      return { variant, text: '', fontSize: Math.max(fontSize, 32), color, fill: '', align: 'left', bold: true }
    case 'sticky':
      return { variant, text: '', fontSize: 18, color: '#1d1d1f', fill: '#ffe680', align: 'left', bold: false }
    case 'callout':
      return { variant, text: '', fontSize: 18, color: '#1d1d1f', fill: '#e6f0ff', align: 'left', bold: false }
    case 'checklist':
      return {
        variant,
        text: '',
        fontSize: 18,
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
