/**
 * The Cornell notes page (template 'cornell'), in page points. The same numbers are drawn by the iPad editor
 * (PageView.swift / EditorPages.swift / ShellNotebooks.swift) and Android (NotebookView.java):
 *  - frame (stronger): the title line at y 72, the cue column at x = round(w × 0.3) down to the summary line,
 *    and the summary line at y = 24 × round(h × 0.8 / 24)
 *  - rules (like Lined): every 24 pt in the notes area (cue + 8 … w − 24) and in the summary box (24 … w − 24)
 */
export type Seg = [number, number, number, number]

export function cornellLines(w: number, h: number): { frame: Seg[]; rules: Seg[] } {
  const top = 72
  const cue = Math.round(w * 0.3)
  const sum = 24 * Math.round((h * 0.8) / 24)
  const frame: Seg[] = [
    [24, top, w - 24, top],
    [cue, top, cue, sum],
    [24, sum, w - 24, sum],
  ]
  const rules: Seg[] = []
  for (let y = top + 24; y < sum; y += 24) rules.push([cue + 8, y, w - 24, y])
  for (let y = sum + 24; y < h - 24; y += 24) rules.push([24, y, w - 24, y])
  return { frame, rules }
}
