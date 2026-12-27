// A whiteboard seen as a notebook: one big page. The native editor opens it that way, and backups keep it that way.
import { db } from './db'
import { nowIso } from '../lib/util'
import type { Board, CanvasObject, OrbitDocument } from './types'

const BOARD_MARGIN = 600
export function boardDoc(board: Board, size: { w: number; h: number }): OrbitDocument {
  const now = nowIso()
  const paper = board.background.color === 'dark' ? 'dark' : board.background.color === 'cream' ? 'cream' : 'white'
  return {
    id: board.id,
    title: board.name,
    kind: 'notebook',
    paper,
    pages: [{ id: '', source: { kind: 'template', template: board.background.pattern === 'none' ? 'blank' : board.background.pattern }, width: size.w, height: size.h, rotation: 0 }],
    favorite: board.favorite,
    createdAt: board.createdAt ?? now,
    updatedAt: board.updatedAt ?? now,
  } as unknown as OrbitDocument
}
/** the canvas size for these items (never smaller than a landscape iPad page, several times over) */
export function boardSize(objs: CanvasObject[]) {
  let w = 3200, h = 2400
  for (const o of objs) {
    w = Math.max(w, o.x + Math.abs(o.width) + BOARD_MARGIN)
    h = Math.max(h, o.y + Math.abs(o.height) + BOARD_MARGIN)
  }
  return { w: Math.ceil(w / 400) * 400, h: Math.ceil(h / 400) * 400 }
}

/** a whiteboard for a backup: a notebook with one page (it opens as one), and what is on it. (The page has a name of its own,
 *  so its items are told from the board's.) */
export async function boardAsNotebook(id: string): Promise<OrbitDocument | undefined> {
  const b = await db.boards.get(id)
  if (!b) return undefined
  const objs = (await db.canvasObjects.where('ownerId').equals(id).toArray()) as CanvasObject[]
  const doc = boardDoc(b, boardSize(objs))
  return { ...doc, title: b.name || 'Whiteboard', pages: [{ ...doc.pages[0], id: BOARD_PAGE }] }
}
const BOARD_PAGE = 'board'

/** everything written in a notebook (or on a whiteboard made into one) */
export async function inkOf(doc: OrbitDocument): Promise<CanvasObject[]> {
  if (doc.pages.length === 1 && doc.pages[0].id === BOARD_PAGE)
    return ((await db.canvasObjects.where('ownerId').equals(doc.id).toArray()) as CanvasObject[]).map((o) => ({ ...o, ownerId: `${doc.id}:${BOARD_PAGE}` }))
  return (await db.canvasObjects.where('ownerId').startsWith(`${doc.id}:`).toArray()) as CanvasObject[]
}
