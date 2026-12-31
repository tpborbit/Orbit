/* Fast PDF pages in the iPad / Android apps.
 * The website draws PDF pages with pdf.js (JavaScript). In the apps the device's own PDF engine
 * does it instead — PDFKit on iPad, PdfRenderer on Android — which is much faster, and each drawn
 * page is kept on the device as an image, so reopening a notebook shows its pages at once.
 *  1. the PDF is copied once from Orbit's storage into the app's files (in pieces)
 *  2. pages are drawn natively into JPEG files (kept in the app's cache, oldest removed past 600 MB)
 * Anything that fails falls back to pdf.js, so a page always shows. */
import { Capacitor } from '@capacitor/core'
import { db } from '../db/db'
import { OrbitNative, isNativeApp } from '../native'
import { bringFile } from '../sync/bring'

/** test hook (development builds): pretend to be the native engine */
interface PdfMock {
  render: (fileId: string, index: number, scale: number) => Promise<{ url: string; width: number; height: number }>
  writes: number
}
const mock = (): PdfMock | null => (import.meta.env.DEV ? ((window as unknown as { __orbitPdfMock?: PdfMock }).__orbitPdfMock ?? null) : null)

let disabled = false
export const nativePdfAvailable = () => !disabled && (isNativeApp || !!mock())

const CHUNK = 3 * 1024 * 1024
const ready = new Map<string, Promise<void>>()

function toBase64(bytes: Uint8Array): string {
  let s = ''
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000))
  return btoa(s)
}

/** make sure the app has its own copy of this PDF (once per file and device) */
/** `first`: a notebook is waiting for it: when it isn't on this device yet, it comes before the others */
export function ensureCopied(fileId: string, first = false): Promise<void> {
  if (first) return bringFile(fileId).then(() => ensureCopied(fileId))
  let p = ready.get(fileId)
  if (!p) {
    p = (async () => {
      const f = await db.files.get(fileId)
      if (!f?.blob) throw new Error('missing')
      const m = mock()
      if (m) {
        m.writes++
        return
      }
      const { size } = await OrbitNative.pdfStatus({ fileId })
      if (size === f.blob.size) return
      for (let off = 0; off < f.blob.size; off += CHUNK) {
        const piece = new Uint8Array(await f.blob.slice(off, off + CHUNK).arrayBuffer())
        await OrbitNative.pdfWrite({ fileId, data: toBase64(piece), first: off === 0, last: off + CHUNK >= f.blob.size })
      }
    })()
    ready.set(fileId, p)
    p.catch(() => ready.delete(fileId))
  }
  return p
}

/** pictures copied to the native editor one at a time (several big photos at once ran the app out of memory) */
let pictureQueue: Promise<unknown> = Promise.resolve()
const PICTURE_CHUNK = 1024 * 1024

/** copy a picture into the native editor's picture files, in pieces; resolves with its type ('' when missing) */
export function copyPictureToNative(fileId: string): Promise<string> {
  const run = pictureQueue.then(async () => {
    const f = await db.files.get(fileId)
    if (!f?.blob) return ''
    for (let off = 0; off < f.blob.size || off === 0; off += PICTURE_CHUNK) {
      const piece = new Uint8Array(await f.blob.slice(off, off + PICTURE_CHUNK).arrayBuffer())
      await OrbitNative.pdfWrite({ fileId, data: toBase64(piece), first: off === 0, last: off + PICTURE_CHUNK >= f.blob.size, kind: 'picture' })
      if (f.blob.size === 0) break
    }
    return f.type
  })
  pictureQueue = run.catch(() => {})
  return run
}

function loadImage(url: string): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const img = new Image()
    img.decoding = 'async'
    img.onload = () => resolve(img)
    img.onerror = () => reject(new Error('image'))
    img.src = url
  })
}

/** one page drawn by the device's PDF engine, as a canvas (same contract as pdf.js rendering) */
export async function renderNativePage(fileId: string, index: number, scale: number): Promise<HTMLCanvasElement> {
  await ensureCopied(fileId)
  const m = mock()
  const r = m ? await m.render(fileId, index, scale) : await OrbitNative.pdfRender({ fileId, index, scale }).then((x) => ({ ...x, url: Capacitor.convertFileSrc(x.path) }))
  const img = await loadImage(r.url)
  await img.decode?.().catch(() => {})
  const canvas = document.createElement('canvas')
  canvas.width = img.naturalWidth || r.width
  canvas.height = img.naturalHeight || r.height
  canvas.getContext('2d')!.drawImage(img, 0, 0)
  return canvas
}

/** stop using the native engine for this session (e.g. it keeps failing) */
export function disableNativePdf() {
  disabled = true
}
