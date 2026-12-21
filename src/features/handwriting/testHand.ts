/**
 * The grid's keys (shared with the iPad and Android grids: same order) and a synthetic handwriting for tests:
 * every key drawn as one simple stroke of the right height, so the whole pipeline can be checked without real writing.
 */
import type { Glyph, Handwriting } from './types'
import { ABOVE_VOWELS, BELOW_VOWELS, TONE_MARKS } from './engine'

export const ENGLISH_KEYS = [...'abcdefghijklmnopqrstuvwxyz', ...'ABCDEFGHIJKLMNOPQRSTUVWXYZ']
export const NUMBER_KEYS = [...'0123456789', ...'.,!?()-:;/%+=\'"&@#*_[]<>', '…', '–']
export const THAI_CONSONANTS = [...'กขฃคฅฆงจฉชซฌญฎฏฐฑฒณดตถทธนบปผฝพฟภมยรลวศษสหฬอฮ']
/** front vowels and other letters written on the line */
export const THAI_LETTERS = [...'ะาเแโใไๅฤฦฯๆ']
export const THAI_MARKS = ['\u0E31', '\u0E34', '\u0E35', '\u0E36', '\u0E37', '\u0E47', '\u0E4D', '\u0E48', '\u0E49', '\u0E4A', '\u0E4B', '\u0E4C', '\u0E38', '\u0E39']
export const THAI_DIGITS = [...'๐๑๒๓๔๕๖๗๘๙']
/** optional extra boxes: ญ ฐ without their foot (used with ุ ู) */
export const THAI_EXTRA = ['ญ.nofoot', 'ฐ.nofoot']
export const THAI_KEYS = [...THAI_CONSONANTS, ...THAI_LETTERS, ...THAI_MARKS, ...THAI_DIGITS]
export const ALL_KEYS = [...ENGLISH_KEYS, ...THAI_KEYS, ...NUMBER_KEYS]

const ASC = new Set([...'bdfhklt', ...'ABCDEFGHIJKLMNOPQRSTUVWXYZ', ...'0123456789', ...'!?()/%[]&@#"\''])
const DESC = new Set([...'gjpqy', ...'(),;[]_'])

/** one simple stroke: a loop for round letters, a zigzag for the rest; heights by letter kind */
function shape(key: string, variant: number): Glyph {
  const ch = key.replace('.nofoot', '')
  const w = /[mwMW]/.test(ch) ? 0.62 : /[il1.,!:;'|]/.test(ch) ? 0.2 : 0.46
  const v = variant * 0.03
  if (ABOVE_VOWELS.has(ch) || TONE_MARKS.has(ch)) {
    // a small mark above, ending at x = 0 (the consonant's right edge)
    const top = TONE_MARKS.has(ch) ? -0.82 : -0.62
    return { advance: 0, strokes: [[-0.26, top + 0.08, 0.5, -0.16, top - v, 0.6, -0.04, top + 0.06, 0.5]] }
  }
  if (BELOW_VOWELS.has(ch)) return { advance: 0, strokes: [[-0.2, 0.08, 0.5, -0.12, 0.26 + v, 0.6, -0.04, 0.1, 0.5]] }
  const top = ASC.has(ch) ? -0.72 : /[\u0E00-\u0E7F]/.test(ch) ? (key.endsWith('.nofoot') ? -0.5 : -0.5) : -0.48
  const bottom = DESC.has(ch) ? 0.26 : ch === 'ญ' || ch === 'ฐ' ? 0.22 : 0
  const pts: number[] = []
  const n = 12
  for (let i = 0; i <= n; i++) {
    const t = i / n
    const x = 0.04 + t * (w - 0.08)
    const y = top + (bottom - top) * (0.5 + 0.5 * Math.cos(t * Math.PI * (2 + (ch.charCodeAt(0) % 3)))) + v
    pts.push(+x.toFixed(4), +y.toFixed(4), 0.5)
  }
  return { advance: w + 0.06, strokes: [pts] }
}

/** a handwriting with every key; `versions` written versions each (ทดสอบ: different by a little) */
export function testHandwriting(opts: { versions?: number; skip?: string[]; nofoot?: boolean } = {}): Handwriting {
  const now = '2026-12-21T00:00:00.000Z'
  const glyphs: Record<string, Glyph[]> = {}
  const keys = [...ALL_KEYS, ...(opts.nofoot === false ? [] : THAI_EXTRA)]
  for (const k of keys) {
    if (opts.skip?.includes(k)) continue
    glyphs[k] = Array.from({ length: opts.versions ?? 2 }, (_, i) => shape(k, i))
  }
  glyphs[' '] = [{ advance: 0.3, strokes: [] }]
  return { id: 'test-hand', name: 'Test hand', glyphs, createdAt: now, updatedAt: now }
}
