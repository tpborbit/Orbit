/* The iPad app's native document editor (beta).
 * Writing, scrolling and zooming run natively at the display's full rate (120 Hz on ProMotion),
 * with Orbit's own pens ported to Swift (native/orbit-ink — tested against src/canvas/ink.ts).
 * This file hands a document to it and stores what comes back, exactly like the classic editor
 * would (same objects in db.canvasObjects), so sync, Android and the web see the changes. */
import { db } from '../../db/db'
import type { CanvasObject, InkTool, OrbitDocument } from '../../db/types'
import { OrbitNative, isIosApp } from '../../native'
import { ensureCopied } from '../../pdf/nativePdf'
import { pageFileId, pageLinks } from '../../pdf/pdf'
import { loadToolOptions } from '../../canvas/store'
import { NATIVE_TYPES, renderSnapshots } from './snapshots'
import type { NativeRequest } from './NativePicker'
import { usePlayback, useRecorder } from '../recording/recorder'
import { measureTextHeight } from '../../canvas/text'

const KEY = 'orbit-native-editor'

/** test hook (development builds): pretend to be the iPad's native editor */
export interface NativeEditorMock {
  open: (
    config: NativeEditorConfig,
    save: (json: string) => void,
    close: (r: { reason: string; pageId?: string; tools?: Record<string, unknown> }) => void,
    request: (json: string) => void,
  ) => void
  snapshots?: (json: string) => void
  /** test hook: send a command as the native editor would (record, play…) */
  command?: (json: string) => void
  /** the native editor comes back after a picker, with the new items */
  resume?: (json: string) => void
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
      text: o.text,
      shape: o.shape,
    },
  }
}

/** store what the native editor changed (it sends small batches while you write); returns the stored items */
export async function applyNativeSave(json: string): Promise<CanvasObject[]> {
  const { put, del } = JSON.parse(json) as { put: CanvasObject[]; del: string[] }
  // a resized text box gets the height its text needs, like in the classic editor
  for (const o of put) if (o.type === 'text') o.height = measureTextHeight(o.data, o.width)
  await db.transaction('rw', db.canvasObjects, async () => {
    if (put.length) await db.canvasObjects.bulkPut(put)
    if (del.length) await db.canvasObjects.bulkDelete(del)
  })
  return put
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
    const text = { ...o.text, ...((tools.text ?? {}) as object) }
    const shape = { ...o.shape, ...((tools.shape ?? {}) as object) }
    localStorage.setItem('orbit-tool-options', JSON.stringify({ ...o, ink, eraser, penType, text, shape }))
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
export async function openNativeEditor(
  doc: OrbitDocument,
  startPageId?: string,
  /** show a web picker (photos, stickers, cards…) and resolve with the new items (stored here) */
  onRequest?: (req: NativeRequest) => Promise<CanvasObject[]>,
): Promise<{ reason: 'back' | 'classic'; pageId?: string }> {
  if (opening) return { reason: 'classic' }
  opening = true
  try {
    const config = await buildConfig(doc, startPageId)
    // saves can arrive until the moment it closes; store them in order
    let chain = Promise.resolve()
    // items the native editor changed but doesn't draw itself (moved, resized, recoloured text, cards…) are redrawn
    let redraw = new Map<string, CanvasObject>()
    let redrawTimer: ReturnType<typeof setTimeout> | undefined
    const save = (json: string) => {
      chain = chain
        .then(() => applyNativeSave(json))
        .then((stored) => {
          const rich = stored.filter((o) => !NATIVE_TYPES.has(o.type))
          if (!rich.length) return
          rich.forEach((o) => redraw.set(o.id, o))
          clearTimeout(redrawTimer)
          redrawTimer = setTimeout(() => {
            const list = [...redraw.values()]
            redraw = new Map()
            void renderSnapshots(doc, list, (snaps) => send({ snaps }), { cancelled: () => closed }).catch(() => {})
          }, 150)
        })
        .catch((e) => console.error('[orbit] native editor save failed', e))
    }
    let closed = false
    const send = (payload: Record<string, unknown>) => {
      if (closed) return
      const json = JSON.stringify(payload)
      const m = mock()
      if (m) m.snapshots?.(json)
      else void OrbitNative.editorSnapshots({ json }).catch(() => {})
    }
    const sendSnapshots = () => {
      // tappable links of PDF planners (same rules as the classic editor)
      void (async () => {
        const links: Record<string, Array<{ x: number; y: number; w: number; h: number; url?: string; pageId?: string }>> = {}
        for (const p of doc.pages) {
          if (closed) return
          const fileId = p.source.kind === 'pdf' ? pageFileId(doc, p) : undefined
          if (p.source.kind !== 'pdf' || !fileId) continue
          const found = await pageLinks(fileId, p.source.index).catch(() => [])
          const list = found.flatMap((l) => {
            const target = l.pageIndex !== undefined ? doc.pages.find((pg) => pg.source.kind === 'pdf' && pg.source.index === l.pageIndex && pageFileId(doc, pg) === fileId) : undefined
            if (!l.url && !target) return []
            return [{ x: l.x, y: l.y, w: l.width, h: l.height, ...(l.url ? { url: l.url } : {}), ...(target ? { pageId: target.id } : {}) }]
          })
          if (list.length) links[p.id] = list
        }
        if (Object.keys(links).length) send({ links })
      })().catch((e) => console.warn('[orbit] PDF links for the native editor failed', e))
      void renderSnapshots(doc, config.objects, (snaps) => send({ snaps }), { firstPageId: config.startPageId, cancelled: () => closed }).catch((e) =>
        console.warn('[orbit] item images for the native editor failed', e),
      )
    }
    // the native editor stepped aside for a picker: show it, store what was picked, hand it back
    const request = (json: string) => {
      void (async () => {
        let objs: CanvasObject[] = []
        try {
          const req = JSON.parse(json) as NativeRequest
          objs = (await onRequest?.(req)) ?? []
          if (objs.length) await db.canvasObjects.bulkPut(objs)
        } catch (e) {
          console.error('[orbit] native editor picker failed', e)
        }
        const out = JSON.stringify({ objects: objs })
        const m = mock()
        if (m) m.resume?.(out)
        else await OrbitNative.editorResume({ json: out }).catch(() => {})
        if (objs.length) void renderSnapshots(doc, objs, (snaps) => send({ snaps }), { cancelled: () => closed }).catch(() => {})
      })()
    }
    // voice recording while writing, and playback with the ink appearing in time (runs here; the
    // native editor shows the controls and fades ink written later than the playback position)
    const sendRecordings = async () => {
      const list = await db.recordings.where('ownerKey').equals(doc.id).toArray()
      send({ recordings: list.sort((a, b) => b.startedAt - a.startedAt).map((r) => ({ id: r.id, title: r.title, startedAt: r.startedAt, durationMs: r.durationMs })) })
    }
    let playTimer: ReturnType<typeof setInterval> | undefined
    const sendPlayback = () => {
      const p = usePlayback.getState()
      send({ playback: p.rec ? { id: p.rec.id, title: p.rec.title, startedAt: p.rec.startedAt, durationMs: p.rec.durationMs, at: p.at, playing: p.playing } : null })
    }
    const command = (json: string) => {
      void (async () => {
        const c = JSON.parse(json) as { cmd: string; id?: string; ms?: number }
        const rec = useRecorder.getState()
        const play = usePlayback.getState()
        switch (c.cmd) {
          case 'record-start':
            play.close()
            await rec.start(doc.id, doc.title)
            send({ recording: { status: useRecorder.getState().status, startedAt: useRecorder.getState().startedAt } })
            break
          case 'record-stop':
            await rec.stop()
            send({ recording: { status: 'idle' } })
            await sendRecordings()
            break
          case 'recordings':
            await sendRecordings()
            break
          case 'play': {
            const r = c.id ? await db.recordings.get(c.id) : undefined
            if (!r) break
            if (play.rec?.id !== r.id) await play.open(r, c.ms ?? 0)
            if (!usePlayback.getState().playing) usePlayback.getState().toggle()
            clearInterval(playTimer)
            playTimer = setInterval(sendPlayback, 200)
            break
          }
          case 'pause':
            if (play.playing) play.toggle()
            setTimeout(sendPlayback, 50)
            break
          case 'seek':
            play.seek(c.ms ?? 0)
            sendPlayback()
            break
          case 'stop-playback':
            play.close()
            clearInterval(playTimer)
            sendPlayback()
            break
        }
      })().catch((e) => console.error('[orbit] native editor command failed', e))
    }
    const result = await new Promise<{ reason: string; pageId?: string; tools?: Record<string, unknown> }>((resolve, reject) => {
      const m = mock()
      if (m) {
        m.command = command
        m.open(config, save, resolve, request)
        sendSnapshots()
        return
      }
      const handles: Array<Promise<{ remove: () => Promise<void> }>> = []
      handles.push(OrbitNative.addListener('editorSave', (d) => save(d.json)))
      handles.push(OrbitNative.addListener('editorRequest', (d) => request(d.json)))
      handles.push(OrbitNative.addListener('editorCommand', (d) => command(d.json)))
      handles.push(
        OrbitNative.addListener('editorClosed', (d) => {
          handles.forEach((h) => void h.then((x) => x.remove()))
          resolve(d)
        }),
      )
      OrbitNative.openEditor({ config: JSON.stringify(config) }).then(sendSnapshots, (e) => {
        handles.forEach((h) => void h.then((x) => x.remove()))
        reject(e)
      })
    })
    closed = true
    clearInterval(playTimer)
    usePlayback.getState().close()
    if (useRecorder.getState().status === 'recording') await useRecorder.getState().stop()
    await chain
    saveTools(result.tools)
    if (result.pageId) await db.documents.update(doc.id, { lastPageId: result.pageId })
    return { reason: result.reason === 'classic' ? 'classic' : 'back', pageId: result.pageId }
  } finally {
    opening = false
  }
}
