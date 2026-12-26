import { describe, expect, it, vi } from 'vitest'
import { pdfCards, tableCards, type PdfTable } from './pdfCards'
import { WORD_LIST_PDF } from './wordListPdf'

vi.mock('../../pdf/pdf', () => ({ pdfLib: () => import('pdfjs-dist/legacy/build/pdf.mjs') }))

const table = (...rows: string[][]): PdfTable => ({ rows: rows.map((r, i) => r.map((text) => ({ text, head: i === 0 }))) })
const plain = (...rows: string[][]): PdfTable => ({ rows: rows.map((r) => r.map((text) => ({ text, head: false }))) })

describe('cards from a PDF’s word tables', () => {
  it('“Prefix” with “Meaning of Prefix”, “Example Medical Term” with “Meaning of Medical Term”; the rest goes with its word', () => {
    const rows = tableCards([
      table(
        ['No.', 'Prefix', 'Meaning of\nPrefix', 'Example Medical\nTerm', 'Root', 'Meaning of Medical Term'],
        ['1', 'Angio-', 'Vessel', 'Angiography', 'angeion + -\nitis', 'Looking at\nblood vessels.'],
        ['2', '', '', 'Angioplasty', '', 'Widening a vessel.'],
      ),
      // the same table, going on over the page (no headings; a repeated row counts once)
      plain(['3', 'Cardio-', 'Heart', 'Cardiology', '', 'The heart’s medicine.'], ['3', 'Cardio-', 'Heart', '', '', '']),
    ])
    expect(rows).toEqual([
      ['Angio-', 'Vessel'],
      ['Angiography', 'Looking at blood vessels.\nRoot: angeion + -itis'],
      ['Angioplasty', 'Widening a vessel.'],
      ['Cardio-', 'Heart'],
      ['Cardiology', 'The heart’s medicine.'],
    ])
  })

  it('two columns without headings; Thai headings, the meaning first', () => {
    expect(tableCards([plain(['Dog', 'หมา'], ['Cat', 'แมว'])])).toEqual([['Dog', 'หมา'], ['Cat', 'แมว']])
    expect(tableCards([plain(['ความหมาย', 'คำศัพท์'], ['หมา', 'Dog'])])).toEqual([['Dog', 'หมา']])
  })

  it('a table with one column, or an empty one, makes nothing', () => {
    expect(tableCards([plain(['only'], ['one']), { rows: [] }, plain(['', ''])])).toEqual([])
  })

  it('reads the cells of a real (tagged) PDF', async () => {
    expect(await pdfCards(new TextEncoder().encode(WORD_LIST_PDF))).toEqual([['Cardio-', 'Heart'], ['Cardiology', 'Study of the heart'], ['Hepato-', 'Liver'], ['Hepatitis', 'Inflamed liver']])
  })
})
