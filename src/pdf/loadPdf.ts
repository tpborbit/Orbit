import { PDFDocument } from 'pdf-lib'
import { OrbitNative, isIosApp } from '../native'

/** a PDF locked against changes (it opens without a password), which pdf-lib can't take pages from */
export class ProtectedPdf extends Error {
  constructor() {
    super('This PDF is protected against changes.')
  }
}

/** (the whole file goes across as text: bigger ones are drawn as pictures instead) */
const MOST = 60_000_000

/**
 * A stored PDF for exports, handouts and turned pages. Lecture slides are often protected against editing: they open
 * like any other, but their pages stay scrambled when copied, so they came out empty and the writing on them was lost.
 * The iPad makes an open copy; where that isn't possible this throws ProtectedPdf, and the pages are drawn as pictures.
 */
export async function loadPdf(blob: Blob): Promise<PDFDocument> {
  const pdf = await PDFDocument.load(await blob.arrayBuffer(), { ignoreEncryption: true, updateMetadata: false })
  if (!pdf.isEncrypted) return pdf
  if (!isIosApp || blob.size > MOST) throw new ProtectedPdf()
  const bytes = new Uint8Array(await blob.arrayBuffer())
  let s = ''
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000))
  try {
    const { data } = await OrbitNative.unlockPdf({ data: btoa(s), password: '' })
    return await PDFDocument.load(data, { updateMetadata: false })
  } catch {
    throw new ProtectedPdf()
  }
}
