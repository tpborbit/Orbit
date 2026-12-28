// Tapes in an exported file: as they are, all covered (a practice sheet) or all removed (an answer sheet).
// Only the copies drawn into the file change; the notebook's own items are never touched.
import type { CanvasObject, DocLayer } from '../db/types'

export type TapeMode = 'as' | 'covered' | 'removed'
type Loose = { kind?: string; revealed?: boolean; layer?: string }
const loose = (o: CanvasObject) => o.data as unknown as Loose

export const isTape = (o: CanvasObject) => o.type === 'shape' && (loose(o).kind === 'tape' || loose(o).kind === 'washi')
export const covers = (o: CanvasObject) => isTape(o) && !loose(o).revealed

/** a page's items as the file shows them (new objects where something differs) */
export function withTapes(objs: CanvasObject[], mode: TapeMode, layers: DocLayer[] = []): CanvasObject[] {
  if (mode === 'as' || !objs.some(isTape)) return objs
  if (mode === 'removed') return objs.filter((o) => !isTape(o))
  // in the order the page draws them, layers first: what's under a tape on screen is under it in the file
  const rank = new Map(layers.map((l, i) => [l.id, i + 1]))
  const at = (o: CanvasObject) => rank.get(loose(o).layer ?? '') ?? 0
  return [...objs]
    .sort((a, b) => at(a) - at(b) || a.z - b.z)
    .map((o, i) => ({ ...o, z: i + 1, ...(isTape(o) ? { data: { ...o.data, revealed: false, opacity: 1, solid: true } } : {}) }) as CanvasObject)
}

/** a covered page is one picture: under a tape drawn on the PDF's own page, the words could still be selected and copied */
export const needsPicture = (objs: CanvasObject[], mode: TapeMode) => mode === 'covered' && objs.some(isTape)

/** washi pictures the iPad drew for this one file (sharper than the saved ones; the notebook isn't changed) */
export function withPictures(objs: CanvasObject[], pictures?: Record<string, string>): CanvasObject[] {
  if (!pictures) return objs
  return objs.map((o) => (isTape(o) && loose(o).kind === 'washi' && pictures[o.id] ? ({ ...o, data: { ...o.data, preview: pictures[o.id] } } as unknown as CanvasObject) : o))
}

/** for the file's name */
export const tapeLabel = (mode: TapeMode) => (mode === 'covered' ? ' (practice)' : mode === 'removed' ? ' (answers)' : '')
