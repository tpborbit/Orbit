import { OrbitNative, isIosApp } from '../native'

/** Word and PowerPoint files: on iPad they're turned into a PDF (iPadOS's own Office viewer draws them),
 * then imported like any PDF. In a browser they can't be read — save them as PDF first. */
export const OFFICE_EXT = /\.(docx?|pptx?)$/i
export const isOfficeFile = (f: File) =>
  OFFICE_EXT.test(f.name) ||
  /^(application\/msword|application\/vnd\.ms-powerpoint|application\/vnd\.openxmlformats-officedocument\.(wordprocessingml|presentationml))/.test(f.type)

export const canConvertOffice = isIosApp

function toB64(bytes: Uint8Array) {
  let s = ''
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000))
  return btoa(s)
}

/** the Office file as a PDF file with the same name (….pdf) */
export async function officeToPdf(f: File): Promise<File> {
  if (!canConvertOffice) throw new Error('Word and PowerPoint files can be imported in the iPad app. Here, save them as PDF first.')
  const { data } = await OrbitNative.officeToPdf({ data: toB64(new Uint8Array(await f.arrayBuffer())), name: f.name })
  const bin = atob(data)
  const out = new Uint8Array(bin.length)
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i)
  return new File([out], f.name.replace(OFFICE_EXT, '.pdf'), { type: 'application/pdf' })
}
