/**
 * Typed text → the person's handwriting as strokes. Owned by the handwriting-engine work (see docs/handwriting.md).
 * Thai: grapheme clusters; above-vowels, tone marks and below-vowels placed on their consonant (ป ฝ ฟ ฬ shift left,
 * ญ ฐ use their ".nofoot" glyph with ุ ู); variants chosen per letter by seed; messiness jitters size/slant/baseline.
 */
import type { Handwriting, HandwriteOptions, Handwritten } from './types'

export function handwrite(text: string, hw: Handwriting, opts: HandwriteOptions): Handwritten {
  void text
  void hw
  void opts
  throw new Error('handwrite: not built yet')
}
