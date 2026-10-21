/** Paper sizes in PDF points (1/72 in), portrait. */
export interface PaperSize {
  id: string
  label: string
  /** shown under the name */
  hint: string
  w: number
  h: number
}

export const PAPER_SIZES: PaperSize[] = [
  { id: 'a4', label: 'A4', hint: '210 × 297 mm', w: 595.28, h: 841.89 },
  { id: 'a5', label: 'A5', hint: '148 × 210 mm', w: 419.53, h: 595.28 },
  { id: 'b5', label: 'B5', hint: '176 × 250 mm', w: 498.9, h: 708.66 },
  { id: 'letter', label: 'US Letter', hint: '8.5 × 11 in', w: 612, h: 792 },
  { id: 'legal', label: 'US Legal', hint: '8.5 × 14 in', w: 612, h: 1008 },
  { id: 'tablet', label: 'Tablet', hint: '4 : 3', w: 600, h: 800 },
  { id: 'slide', label: 'Slide', hint: '16 : 9', w: 540, h: 960 },
  { id: 'square', label: 'Square', hint: '1 : 1', w: 640, h: 640 },
]

export const paperSize = (id: string) => PAPER_SIZES.find((s) => s.id === id) ?? PAPER_SIZES[0]

/** Name a page size if it matches a known paper (either orientation, ±1 pt). */
export function describeSize(w: number, h: number): string {
  const near = (a: number, b: number) => Math.abs(a - b) <= 1.5
  for (const s of PAPER_SIZES) {
    if (near(s.w, w) && near(s.h, h)) return s.label
    if (near(s.w, h) && near(s.h, w)) return `${s.label} landscape`
  }
  return `${Math.round((w / 72) * 25.4)} × ${Math.round((h / 72) * 25.4)} mm`
}
