import type { CanvasObject } from '../db/types'
import { newId, nowIso } from '../lib/util'
import type { EditorStore } from './store'
import type { Surface } from './surface'
import { isBounded } from './surface'
import { minOf, maxOf } from '../lib/arr'

/** In-memory clipboard shared by all editors in this tab. Holds either items or text (latest copy wins). */
let clipboard: CanvasObject[] = []
let textClip: string | null = null

/** Text copied inside Orbit (e.g. from a PDF). Also written to the system clipboard by the caller. */
export function setTextClipboard(text: string) {
  textClip = text
  clipboard = []
  imageClip = null
}
/** A picture copied inside Orbit (a screenshot): long-press → Paste puts it on any page. */
let imageClip: Blob | null = null
export function setImageClipboard(blob: Blob) {
  imageClip = blob
  clipboard = []
  textClip = null
}
export function imageClipboard() {
  return imageClip
}
export function textClipboard() {
  return textClip
}

const sel = (store: EditorStore) => {
  const s = store.getState()
  return s.selection.map((id) => s.objects[id]).filter(Boolean) as CanvasObject[]
}

/** Clone objects with new ids; connectors are kept only if both ends are cloned. */
function cloneSet(objs: CanvasObject[], dx: number, dy: number, ownerId?: (o: CanvasObject) => string, zStart = 0) {
  const idMap = new Map<string, string>()
  const groupMap = new Map<string, string>()
  objs.forEach((o) => idMap.set(o.id, newId()))
  const now = nowIso()
  const out: CanvasObject[] = []
  let z = zStart
  for (const o of [...objs].sort((a, b) => a.z - b.z)) {
    if (o.type === 'connector' && !(idMap.has(o.data.fromId) && idMap.has(o.data.toId))) continue
    let groupId = o.groupId
    if (groupId) {
      if (!groupMap.has(groupId)) groupMap.set(groupId, newId())
      groupId = groupMap.get(groupId)
    }
    const c = {
      ...o,
      id: idMap.get(o.id)!,
      ownerId: ownerId ? ownerId(o) : o.ownerId,
      x: o.x + dx,
      y: o.y + dy,
      z: z++,
      groupId,
      locked: false,
      createdAt: now,
      updatedAt: now,
      data: structuredClone(o.data),
    } as CanvasObject
    if (c.type === 'connector') {
      c.data.fromId = idMap.get(c.data.fromId)!
      c.data.toId = idMap.get(c.data.toId)!
      c.x = 0
      c.y = 0
    }
    out.push(c)
  }
  return out
}

export function duplicateSelection(store: EditorStore) {
  const objs = withConnectors(store, sel(store))
  if (!objs.length) return
  const z = store.getState().nextZ(objs[0].ownerId)
  const copies = cloneSet(objs, 24, 24, undefined, z)
  store.getState().commit(copies)
  store.getState().select(copies.filter((c) => c.type !== 'connector').map((c) => c.id))
}

/** Include connectors whose both ends are selected. */
function withConnectors(store: EditorStore, objs: CanvasObject[]) {
  const ids = new Set(objs.map((o) => o.id))
  const extra = Object.values(store.getState().objects).filter(
    (o) => o.type === 'connector' && ids.has(o.data.fromId) && ids.has(o.data.toId) && !ids.has(o.id),
  )
  return [...objs, ...extra]
}

export function deleteSelection(store: EditorStore) {
  const s = store.getState()
  const objs = sel(store).filter((o) => !o.locked)
  if (!objs.length) return
  const ids = new Set(objs.map((o) => o.id))
  // Connectors attached to deleted objects go too.
  for (const o of Object.values(s.objects)) if (o.type === 'connector' && (ids.has(o.data.fromId) || ids.has(o.data.toId))) ids.add(o.id)
  s.commit([...ids].map((id) => ({ id, delete: true as const })))
  s.select([])
}

export function toggleLock(store: EditorStore) {
  const objs = sel(store)
  if (!objs.length) return
  const lock = objs.some((o) => !o.locked)
  store.getState().commit(objs.map((o) => ({ ...o, locked: lock })))
}

export function reorder(store: EditorStore, how: 'front' | 'back' | 'forward' | 'backward') {
  const s = store.getState()
  const chosen = sel(store)
  if (!chosen.length) return
  const updates: CanvasObject[] = []
  // Work per surface (z is per owner)
  const owners = new Set(chosen.map((o) => o.ownerId))
  for (const owner of owners) {
    const all = Object.values(s.objects)
      .filter((o) => o.ownerId === owner)
      .sort((a, b) => a.z - b.z)
    const ids = new Set(chosen.filter((o) => o.ownerId === owner).map((o) => o.id))
    let order = all.map((o) => o.id)
    if (how === 'front') order = [...order.filter((id) => !ids.has(id)), ...order.filter((id) => ids.has(id))]
    else if (how === 'back') order = [...order.filter((id) => ids.has(id)), ...order.filter((id) => !ids.has(id))]
    else if (how === 'forward') {
      for (let i = order.length - 2; i >= 0; i--) if (ids.has(order[i]) && !ids.has(order[i + 1])) [order[i], order[i + 1]] = [order[i + 1], order[i]]
    } else {
      for (let i = 1; i < order.length; i++) if (ids.has(order[i]) && !ids.has(order[i - 1])) [order[i], order[i - 1]] = [order[i - 1], order[i]]
    }
    order.forEach((id, i) => {
      const o = s.objects[id]
      if (o.z !== i + 1) updates.push({ ...o, z: i + 1 })
    })
  }
  s.commit(updates)
}

export function groupSelection(store: EditorStore) {
  const objs = sel(store).filter((o) => o.type !== 'connector')
  if (objs.length < 2) return
  const owner = objs[0].ownerId
  if (objs.some((o) => o.ownerId !== owner)) return
  const g = newId()
  store.getState().commit(objs.map((o) => ({ ...o, groupId: g })))
}

export function ungroupSelection(store: EditorStore) {
  const objs = sel(store).filter((o) => o.groupId)
  if (!objs.length) return
  store.getState().commit(objs.map((o) => ({ ...o, groupId: undefined })))
}

export function copySelection(store: EditorStore) {
  const objs = withConnectors(store, sel(store))
  if (objs.length) {
    clipboard = objs.map((o) => structuredClone(o))
    textClip = null
    imageClip = null
  }
  return objs.length
}

export function cutSelection(store: EditorStore) {
  if (copySelection(store)) deleteSelection(store)
}

export function hasClipboard() {
  return clipboard.length > 0
}

/**
 * Paste into `target` surface (or each object's own surface if it exists here).
 * With `at` (surface-local point on `target`), the pasted items are centred there.
 */
export function paste(store: EditorStore, surfaces: Surface[], target: Surface | null, at?: { x: number; y: number }) {
  if (!clipboard.length) return
  const ids = new Set(surfaces.map((s) => s.id))
  const fallback = target ?? surfaces[0]
  if (!fallback) return
  const allSame = !at && clipboard.every((o) => ids.has(o.ownerId))
  const owner = (o: CanvasObject) => (allSame ? o.ownerId : fallback.id)
  const z = store.getState().nextZ(fallback.id)
  let dx = 24
  let dy = 24
  if (at) {
    const items = clipboard.filter((o) => o.type !== 'connector')
    const x1 = minOf(items.map((o) => o.x))
    const y1 = minOf(items.map((o) => o.y))
    const x2 = maxOf(items.map((o) => o.x + o.width))
    const y2 = maxOf(items.map((o) => o.y + o.height))
    dx = at.x - (x1 + x2) / 2
    dy = at.y - (y1 + y2) / 2
  }
  let copies = cloneSet(clipboard, dx, dy, owner, z)
  // Keep pasted content inside bounded pages
  if ((!allSame || at) && isBounded(fallback)) {
    copies = copies.map((c) => ({ ...c, x: Math.min(Math.max(0, c.x), fallback.width! - 20), y: Math.min(Math.max(0, c.y), fallback.height! - 20) }) as CanvasObject)
  }
  store.getState().commit(copies)
  store.getState().select(copies.filter((c) => c.type !== 'connector').map((c) => c.id))
  // shift again for repeated pastes
  if (!at) clipboard = clipboard.map((o) => ({ ...o, x: o.x + 24, y: o.y + 24 }) as CanvasObject)
}

export function nudge(store: EditorStore, dx: number, dy: number) {
  const objs = sel(store).filter((o) => !o.locked && o.type !== 'connector')
  if (objs.length) store.getState().commit(objs.map((o) => ({ ...o, x: o.x + dx, y: o.y + dy })))
}

export function selectAll(store: EditorStore, ownerIds?: Set<string>) {
  const s = store.getState()
  s.select(
    Object.values(s.objects)
      .filter((o) => o.type !== 'connector' && (!ownerIds || ownerIds.has(o.ownerId)))
      .map((o) => o.id),
  )
}
