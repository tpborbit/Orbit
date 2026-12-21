import { describe, expect, it } from 'vitest'
import { clozeCards, highlightRegions } from './fromHighlights'
import type { Glyph } from '../../pdf/textSelect'
import type { CanvasObject } from '../../db/types'

/** a line of text as glyphs, 6 points per character, starting at (x, y) */
function line(text: string, x: number, y: number, first: boolean): Glyph[] {
  return [...text].map((ch, i) => ({ ch, x: x + i * 6, y, w: 6, h: 10, sep: i === 0 && !first ? '\n' : '' }))
}

const text = 'Histamine is stored in mast cells. It acts on H1 receptors to cause itching.'
const glyphs = line(text, 0, 100, true)
const boxOver = (word: string) => {
  const i = text.indexOf(word)
  return { box: { x: i * 6, y: 100, w: word.length * 6, h: 10 } }
}

describe('flashcards from highlights', () => {
  it('blanks the highlighted words in their sentence', () => {
    const cards = clozeCards(glyphs, [boxOver('mast cells')], 3)
    expect(cards).toEqual([{ front: 'Histamine is stored in _____. (p. 3)', back: 'mast cells' }])
  })

  it('keeps to its own sentence', () => {
    const cards = clozeCards(glyphs, [boxOver('H1 receptors')])
    expect(cards[0]).toEqual({ front: 'It acts on _____ to cause itching.', back: 'H1 receptors' })
  })

  it('joins a highlight across two lines', () => {
    const two = [...line('Beta blockers lower the', 0, 100, true), ...line('heart rate and blood pressure.', 0, 120, false)]
    const cards = clozeCards(two, [{ box: { x: 20 * 6, y: 100, w: 18, h: 10 } }, { box: { x: 0, y: 120, w: 10 * 6, h: 10 } }])
    expect(cards[0].back).toBe('the heart rate')
    expect(cards[0].front).toBe('Beta blockers lower _____ and blood pressure.')
  })

  it('reads highlighter pen strokes over text', () => {
    const i = text.indexOf('mast cells')
    const o = { type: 'stroke', x: 0, y: 0, rotation: 0, data: { tool: 'highlighter', size: 12, points: [i * 6 + 2, 105, 0.5, (i + 10) * 6 - 2, 105, 0.5] } } as unknown as CanvasObject
    const cards = clozeCards(glyphs, highlightRegions([o]))
    expect(cards[0].back).toBe('mast cells')
  })

  it('skips a highlight with nothing around it', () => {
    const lone = line('Antihistamines', 0, 50, true)
    expect(clozeCards(lone, [{ box: { x: 0, y: 50, w: 84, h: 10 } }])).toEqual([])
  })

  it('ignores ordinary shapes', () => {
    const solid = { type: 'shape', x: 0, y: 0, width: 10, height: 10, rotation: 0, data: { kind: 'rect', fill: '#ff0000', stroke: '#000', opacity: 1 } } as unknown as CanvasObject
    expect(highlightRegions([solid])).toEqual([])
  })
})
