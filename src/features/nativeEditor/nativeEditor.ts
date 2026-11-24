/* The iPad app's native document editor (beta).
 * Writing, scrolling and zooming run natively at the display's full rate (120 Hz on ProMotion),
 * with Orbit's own pens ported to Swift (native/orbit-ink — tested against src/canvas/ink.ts).
 * This file hands a document to it and stores what comes back, exactly like the classic editor
 * would (same objects in db.canvasObjects), so sync, Android and the web see the changes. */
import { db } from '../../db/db'
import type { CanvasObject, InkTool, OrbitDocument } from '../../db/types'
import { OrbitNative, isIosApp } from '../../native'
import { ensureCopied } from '../../pdf/nativePdf'
import { loadToolOptions } from '../../canvas/store'

const KEY = 'orbit-native-editor'

/** test hook (development builds): pretend to be the iPad's native editor */
export interface NativeEditorMock {
  open: (config: NativeEditorConfig, save: (json: string) => void, close: (r: { reason: string; pageId?: string; tools?: Record<string, unknown> }) => void) => void
}
const mock = (): NativeEditorMock | null => (import.meta.env.DEV ? ((window as unknown as { __orbitNativeEditorMock?: NativeEditorMock }).__orbitNativeEditorMock ?? null) : null)

export const nativeEditorAvailable = () => isIosApp || !!mock()

export function nativeEditorEnabled(): boolean {
  try {
    return nativeEditorAvailable() && localStorage.getItem(KEY) === 'on'
  } catch {
    return false
  }
}

export function setNativeEditorEnabled(on: boolean) {
  try {
    localStorage.setItem(KEY, on ? 'on' : 'off')
  } catch {
    /* ignore */
  }
}

/** documents the native editor can't show yet open in the classic editor */
export function nativeEditorCanOpen(doc: OrbitDocument): boolean {
  return !doc.invert
}

export interface NativeEditorConfig {
  docId: string
  title: string
  paper: string
  startPageId?: string
  pages: Array<{ id: string; width: number; height: number; kind: 'pdf' | 'template'; template?: string; fileId?: string; index?: number }>
  objects: CanvasObject[]
  tools: Record<string, unknown>
}

async function buildConfig(doc: OrbitDocument, startPageId?: string): Promise<NativeEditorConfig> {
  const pages = doc.pages.map((p) =>
    p.source.kind === 'pdf'
      ? { id: p.id, width: p.width, height: p.height, kind: 'pdf' as const, fileId: p.source.fileId ?? doc.fileId, index: p.source.index }
      : { id: p.id, width: p.width, height: p.height, kind: 'template' as const, template: p.source.template },
  )
  // the device needs its own copy of each PDF (once per file)
  const files = [...new Set(pages.map((p) => p.fileId).filter(Boolean) as string[])]
  if (!mock()) await Promise.all(files.map((f) => ensureCopied(f)))
  const objects = (await db.canvasObjects.where('ownerId').startsWith(`${doc.id}:`).toArray()) as CanvasObject[]
  const o = loadToolOptions()
  let tool = 'fountain'
  try {
    tool = localStorage.getItem('orbit-last-tool') || o.penType
  } catch {
    /* ignore */
  }
  const colors = (k: 'ink' | 'highlighter') => o.paletteSets[k].find((s) => s.id === o.activeSet[k])?.colors ?? o.palettes[k]
  return {
    docId: doc.id,
    title: doc.title,
    paper: doc.paper,
    startPageId: startPageId ?? doc.lastPageId,
    pages,
    objects,
    tools: {
      tool,
      penType: o.penType,
      ink: o.ink,
      inkPalette: colors('ink'),
      highlighterPalette: colors('highlighter'),
      eraser: o.eraser,
      highlighterStraight: o.highlighterStraight,
    },
  }
}

/** store what the native editor changed (it sends small batches while you write) */
export async function applyNativeSave(json: string) {
  const { put, del } = JSON.parse(json) as { put: CanvasObject[]; del: string[] }
  await db.transaction('rw', db.canvasObjects, async () => {
    if (put.length) await db.canvasObjects.bulkPut(put)
    if (del.length) await db.canvasObjects.bulkDelete(del)
  })
}

/** remember the pens and colours chosen in the native editor for both editors */
function saveTools(tools: Record<string, unknown> | undefined) {
  if (!tools) return
  try {
    const o = loadToolOptions()
    const ink = { ...o.ink }
    const got = (tools.ink ?? {}) as Record<string, { color?: string; size?: number }>
    for (const k of Object.keys(ink) as InkTool[]) if (got[k]) ink[k] = { ...ink[k], ...got[k] }
    const eraser = { ...o.eraser, ...((tools.eraser ?? {}) as object) }
    const penType = (tools.penType as typeof o.penType) || o.penType
    localStorage.setItem('orbit-tool-options', JSON.stringify({ ...o, ink, eraser, penType }))
    const t = tools.tool as string | undefined
    if (t) localStorage.setItem('orbit-last-tool', t === 'lasso' ? 'lasso' : t)
  } catch {
    /* ignore */
  }
}

let opening = false

/**
 * Open a document in the native editor. Resolves when it closes: "back" (to the library) or
 * "classic" (open the same page in the classic editor, for text, shapes, pictures…).
 */
export async function openNativeEditor(doc: OrbitDocument, startPageId?: string): Promise<{ reason: 'back' | 'classic'; pageId?: string }> {
  if (opening) return { reason: 'classic' }
  opening = true
  try {
    const config = await buildConfig(doc, startPageId)
    // saves can arrive until the moment it closes; store them in order
    let chain = Promise.resolve()
    const save = (json: string) => {
      chain = chain.then(() => applyNativeSave(json)).catch((e) => console.error('[orbit] native editor save failed', e))
    }
    const result = await new Promise<{ reason: string; pageId?: string; tools?: Record<string, unknown> }>((resolve, reject) => {
      const m = mock()
      if (m) return m.open(config, save, resolve)
      const handles: Array<Promise<{ remove: () => Promise<void> }>> = []
      handles.push(OrbitNative.addListener('editorSave', (d) => save(d.json)))
      handles.push(
        OrbitNative.addListener('editorClosed', (d) => {
          handles.forEach((h) => void h.then((x) => x.remove()))
          resolve(d)
        }),
      )
      OrbitNative.openEditor({ config: JSON.stringify(config) }).catch((e) => {
        handles.forEach((h) => void h.then((x) => x.remove()))
        reject(e)
      })
    })
    await chain
    saveTools(result.tools)
    if (result.pageId) await db.documents.update(doc.id, { lastPageId: result.pageId })
    return { reason: result.reason === 'classic' ? 'classic' : 'back', pageId: result.pageId }
  } finally {
    opening = false
  }
}
