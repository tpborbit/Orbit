/* Locked (password-protected) PDFs: ask for the password, then (the apps) make an unlocked copy — the same
 * pages without the lock — so the editor, thumbnails and export all work as with any PDF. */
import { OrbitNative, isAndroidApp, isIosApp } from '../native'
import { PdfError } from '../pdf/pdf'

const toB64 = (bytes: Uint8Array) => {
  let s = ''
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000))
  return btoa(s)
}

export const isLockedError = (e: unknown) => e instanceof PdfError && e.code === 'encrypted'

/** the PDF without its password, or null when cancelled */
export async function unlockPdf(f: File): Promise<File | null> {
  if (!isIosApp && !isAndroidApp) throw new PdfError('encrypted', 'This PDF is password-protected. Open it in the Samut app to unlock it, or remove the password in another app first.')
  // asked on the device's own screen: the web dialog sat hidden under the library (or the open notebook), so a locked
  // PDF from another app never came in and nothing said why
  const { data } = await OrbitNative.unlockPdfAsk({ data: toB64(new Uint8Array(await f.arrayBuffer())), name: f.name })
  if (!data) return null
  const bin = atob(data)
  const out = new Uint8Array(bin.length)
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i)
  return new File([out], f.name, { type: 'application/pdf' })
}
