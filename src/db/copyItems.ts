import type { CanvasObject } from './types'
import { newId } from '../lib/util'

/**
 * Items of one notebook copied into another (Duplicate, opening an Orbit file): every item gets a new id, and
 * what points at ids follows — connectors at their two items, "go to page" links and page pictures of the same
 * notebook at the copy's pages, pictures at their copied files.
 */
export function copyItems(
  objects: CanvasObject[],
  from: { docId: string },
  to: { docId: string; pageMap: Map<string, string>; fileMap?: Map<string, string> },
): CanvasObject[] {
  const ids = new Map(objects.map((o) => [o.id, newId()]))
  const groups = new Map<string, string>()
  return objects.map((o) => {
    const [, pageId] = o.ownerId.split(':')
    const d = { ...(o.data as unknown as Record<string, unknown>) }
    if (typeof d.fileId === 'string' && to.fileMap?.has(d.fileId)) d.fileId = to.fileMap.get(d.fileId)
    if (o.type === 'connector') {
      if (typeof d.fromId === 'string') d.fromId = ids.get(d.fromId) ?? d.fromId
      if (typeof d.toId === 'string') d.toId = ids.get(d.toId) ?? d.toId
    }
    if (o.type === 'pdfPage' && d.documentId === from.docId) {
      d.documentId = to.docId
      if (typeof d.pageId === 'string') d.pageId = to.pageMap.get(d.pageId) ?? d.pageId
    }
    const out = { ...o, id: ids.get(o.id)!, ownerId: `${to.docId}:${to.pageMap.get(pageId) ?? pageId}`, data: d } as CanvasObject
    if (o.link?.pageId) out.link = { ...o.link, pageId: to.pageMap.get(o.link.pageId) ?? o.link.pageId }
    // a group stays a group in the copy, under its own id
    if (o.groupId) {
      if (!groups.has(o.groupId)) groups.set(o.groupId, newId())
      out.groupId = groups.get(o.groupId)
    }
    return out
  })
}
