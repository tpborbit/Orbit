/** A handwriting as a .ttf file, for the iPad's share sheet, the Android app and the website. */
import { downloadBlob } from '../../lib/util'
import { handwritingFor } from './store'
import { handwritingFont, type FontFile } from './ttf'

export async function fontFor(id?: string): Promise<FontFile | null> {
  const h = await handwritingFor(id)
  if (!h || !Object.entries(h.glyphs).some(([k, v]) => k !== ' ' && v.length)) return null
  return handwritingFont(h)
}

export function base64(b: Uint8Array): string {
  let s = ''
  for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode(...b.subarray(i, i + 0x8000))
  return btoa(s)
}

/** makes the file and hands it over: the share sheet where files can be shared, else a download. False: nothing written yet */
export async function exportHandwritingFont(id?: string): Promise<boolean> {
  const f = await fontFor(id)
  if (!f) return false
  const file = new File([f.bytes as BlobPart], f.file, { type: 'font/ttf' })
  if (navigator.canShare?.({ files: [file] })) {
    try {
      await navigator.share({ files: [file], title: f.family })
      return true
    } catch (e) {
      if ((e as Error).name === 'AbortError') return true
    }
  }
  // (the Android app's web view has no share of files and downloads nothing: downloadBlob uses the phone's share sheet)
  downloadBlob(file, f.file)
  return true
}
