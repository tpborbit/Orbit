/* Locked (password-protected) PDFs: ask for the password, then (iPad app) make an unlocked copy — the same
 * pages without the lock — so the editor, thumbnails and export all work as with any PDF. */
import { OrbitNative, isIosApp } from '../native'
import { passwordDialog } from '../components/glass'
import { PdfError } from '../pdf/pdf'

const toB64 = (bytes: Uint8Array) => {
  let s = ''
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000))
  return btoa(s)
}

export const isLockedError = (e: unknown) => e instanceof PdfError && e.code === 'encrypted'

/** the PDF without its password, or null when cancelled */
export async function unlockPdf(f: File): Promise<File | null> {
  if (!isIosApp) throw new PdfError('encrypted', 'This PDF is password-protected. Open it in the Orbit iPad app to unlock it, or remove the password in another app first.')
  let body = `“${f.name}” is locked. Type its password to import it.`
  for (;;) {
    const password = await passwordDialog({ title: 'Locked PDF', body, confirmLabel: 'Unlock' })
    if (password === null) return null
    try {
      const { data } = await OrbitNative.unlockPdf({ data: toB64(new Uint8Array(await f.arrayBuffer())), password })
      const bin = atob(data)
      const out = new Uint8Array(bin.length)
      for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i)
      return new File([out], f.name, { type: 'application/pdf' })
    } catch (e) {
      if (String((e as Error)?.message ?? e).includes('wrong-password')) {
        body = 'That password didn’t work. Try again.'
        continue
      }
      throw e
    }
  }
}
