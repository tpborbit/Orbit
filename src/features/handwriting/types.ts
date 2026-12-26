/**
 * "My handwriting": the person's own letters, written once in a grid, used to write typed text as real ink.
 * Shared contract between the engine (web), the iPad grid / Text tool (Swift) and Android (Java). See docs/handwriting.md.
 */
import type { BaseRecord } from '../../db/types'

/**
 * One written version of one character. Coordinates are in "em" units of the writing box:
 * x from 0 (left) to `advance` (right edge, where the next letter starts); y = 0 on the BASELINE, negative
 * upwards (cap height ≈ -0.7, x-height ≈ -0.48), positive downwards (descenders ≈ +0.25).
 * Thai marks (above / below vowels, tone marks) are drawn around x = 0 (the consonant's right edge sits at 0
 * for marks, see docs) and are placed by the engine.
 */
export interface Glyph {
  /** strokes, each flat [x, y, pressure, x, y, pressure, …] in em units */
  strokes: number[][]
  /** horizontal advance in em (letter width + its own spacing); 0 for combining Thai marks */
  advance: number
}

export interface Handwriting extends BaseRecord {
  name: string
  /** key: one character (a grapheme as typed, e.g. "a", "ก", "ี", "่"); also "ญ.nofoot" / "ฐ.nofoot" */
  glyphs: Record<string, Glyph[]>
  /** pen look it was written with (the ink keeps the person's own pen colour/size when used) */
  thickness?: number
  /** learned from written words (learn.ts), in em: between letters, between words, between a consonant and its marks */
  letterGap?: number
  wordGap?: number
  markGap?: number
}

export interface HandwriteOptions {
  /** em size in page points (the Text tool's font size) */
  size: number
  color: string
  /** wrap width in page points (Infinity = no wrapping) */
  width: number
  /** distance between baselines in page points (ruled pages: the paper's line spacing) */
  lineHeight: number
  /** 0 (tidy) … 1 (like I really wrote it): jitter of size, slant, baseline and spacing */
  messiness: number
  /** extra room between letters, in em (0 = natural; below 0 = tighter) */
  spacing?: number
  /** same seed → same result (so a text box re-renders the same way) */
  seed: number
  tool?: 'ballpoint' | 'fountain' | 'pencil'
  /** where the first line's baseline sits, from the top (default 0.8 × size); line n is at firstBaseline + n × lineHeight */
  firstBaseline?: number
  /** width of text in the plain font, in em (a canvas measure); estimated when not given */
  measure?: (text: string) => number
  /** also say where each letter and the caret go (typing in the handwriting) */
  places?: boolean
}

/** one written letter with its marks */
export interface LetterPlace {
  /** its characters in the text: from `at` to before `end` (UTF-16) */
  at: number
  end: number
  line: number
  /** its origin: left edge and baseline, in page points like the strokes */
  x: number
  y: number
  /** two letters with the same look (and size, seed…) have the same strokes around their origins */
  look: string
  /** its strokes: from `from` to before `to` */
  from: number
  to: number
}

export interface Places {
  /** where the caret goes before each UTF-16 unit of the text, and after the last: line and x */
  carets: Array<[line: number, x: number]>
  /** where each line ends, with the spaces typed at its end */
  lineEnds: number[]
  letters: LetterPlace[]
}

/** the result: strokes in page points relative to the text's top-left, and what couldn't be drawn */
export interface Handwritten {
  /** `line`: which line (from 0) the stroke belongs to */
  strokes: Array<{ points: number[]; size: number; color: string; line: number }>
  width: number
  height: number
  /** characters drawn with the fallback font because the handwriting doesn't have them yet */
  missing: string[]
  /** each line's width in page points (for centred and right-aligned text) */
  lineWidths?: number[]
  /** those characters, ready to draw in the plain font: x and y (the baseline) in page points, like the strokes */
  texts?: Array<{ text: string; x: number; y: number; size: number; color: string; line: number; width: number; at: number; end: number }>
  /** how many lines it took */
  lines: number
  /** only when asked for (`places`) */
  places?: Places
}
