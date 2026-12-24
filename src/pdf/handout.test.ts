import { describe, expect, it } from 'vitest'
import { PDFDocument, StandardFonts, degrees } from 'pdf-lib'
import { handoutBlock, handoutPdf } from './handout'

describe('handouts', () => {
  it('keeps every slide and its lines on the page, apart from the next one', () => {
    for (const per of [1, 2, 3] as const)
      for (const [w, h] of [[960, 540], [720, 540], [595, 842], [200, 1200]]) {
        let last = 0
        for (let k = 0; k < per; k++) {
          const b = handoutBlock(per, k, w, h)
          expect(b.w / b.h).toBeCloseTo(w / h, 4)
          expect(b.y).toBeGreaterThanOrEqual(last)
          const low = Math.max(b.y + b.h, ...b.lines.map((l) => l.y))
          expect(low).toBeLessThanOrEqual(842 - 35)
          expect(b.x + b.w).toBeLessThanOrEqual(595 - 33)
          expect(b.lines.length).toBeGreaterThan(4)
          for (const l of b.lines) if (l.y < b.y + b.h) expect(l.x1).toBeGreaterThan(b.x + b.w)
          last = low
        }
      }
  })
  it('puts all pages in, turned and empty ones too', async () => {
    const pdf = await PDFDocument.create()
    const f = await pdf.embedFont(StandardFonts.Helvetica)
    for (let i = 0; i < 7; i++) {
      const p = pdf.addPage([960, 540])
      if (i !== 3) { p.drawText(`Slide ${i + 1}: beta blockers`, { x: 60, y: 440, size: 44, font: f }); p.drawRectangle({ x: 0, y: 0, width: 960, height: 40 }) }
      if (i === 1) p.setRotation(degrees(90))
      if (i === 2) p.setCropBox(40, 100, 700, 420)
    }
    const bytes = await pdf.save()
    for (const per of [1, 2, 3] as const) {
      const out = await handoutPdf(bytes, per, 'T')
      expect((await PDFDocument.load(out)).getPageCount()).toBe(Math.ceil(7 / per))
      if (process.env.HANDOUT_OUT) (await import('node:fs')).writeFileSync(`${process.env.HANDOUT_OUT}/handout-${per}.pdf`, out)
    }
  })
})
