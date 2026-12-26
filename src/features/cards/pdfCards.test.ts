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

  it('a drug table: the drug asks, merged classes go on, headings needn’t be marked', () => {
    expect(
      tableCards([plain(['Class', 'Drug', 'MOA', 'Side effects'], ['Autonomic drugs'], ['β-blocker', 'Atenolol', 'blocks β1', 'slow heart'], ['Propranolol', 'blocks β1 and β2', 'wheeze'])]),
    ).toEqual([
      ['Atenolol', 'blocks β1\nClass: β-blocker\nSide effects: slow heart'],
      ['Propranolol', 'blocks β1 and β2\nClass: β-blocker\nSide effects: wheeze'],
    ])
  })

  it('merged cells go in the column they stand under; a list that starts like a heading keeps its first word', () => {
    const at = (r: Array<[string, number]>) => r.map(([text, x]) => ({ text, x, head: false }))
    expect(tableCards([{ rows: [at([['Drug', 10], ['MOA', 100], ['Use', 200]]), at([['Atenolol', 10], ['blocks β1', 100], ['BP', 200]]), at([['Esmolol', 10], ['short β1', 101]])] }])).toEqual([
      ['Atenolol', 'blocks β1\nUse: BP'],
      ['Esmolol', 'short β1\nUse: BP'],
    ])
    expect(tableCards([plain(['disease', 'โรค'], ['heart', 'หัวใจ'])])).toHaveLength(2)
  })

  it('a table with one column, or an empty one, makes nothing', () => {
    expect(tableCards([plain(['only'], ['one']), { rows: [] }, plain(['', ''])])).toEqual([])
  })

  it('reads the cells of a real (tagged) PDF', async () => {
    expect(await pdfCards(new TextEncoder().encode(WORD_LIST_PDF))).toEqual([['Cardio-', 'Heart'], ['Cardiology', 'Study of the heart'], ['Hepato-', 'Liver'], ['Hepatitis', 'Inflamed liver']])
  })
})
