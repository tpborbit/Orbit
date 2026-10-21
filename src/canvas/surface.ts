import type { DocPage } from '../db/types'

/**
 * A surface is a coordinate space objects live in.
 * - Board: one unbounded surface at the world origin.
 * - Document: one bounded surface per page, laid out vertically.
 * Objects store coordinates local to their surface, so page annotations are
 * independent of layout, zoom and screen size.
 */
export interface Surface {
  id: string // == CanvasObject.ownerId
  x: number
  y: number
  width?: number
  height?: number
  page?: DocPage
  index?: number
}

export const isBounded = (s: Surface) => s.width !== undefined && s.height !== undefined

/** space between pages in a document (page units); kept tight like Goodnotes */
export const PAGE_GAP = 10

export function layoutPages(documentId: string, pages: DocPage[]): Surface[] {
  let y = 0
  return pages.map((p, index) => {
    const s: Surface = { id: `${documentId}:${p.id}`, x: -p.width / 2, y, width: p.width, height: p.height, page: p, index }
    y += p.height + PAGE_GAP
    return s
  })
}
