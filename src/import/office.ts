import { OrbitNative, isIosApp } from '../native'

/** Word and PowerPoint files: turned into a PDF on the device, then imported like any PDF. Samut's own
 * reader does it (officeWorker.ts). On iPad and iPhone Apple's Office viewer is there for a file it can't read: it draws
 * most, but without table colours, and Thai in other fonts that run out of their boxes. */
export const OFFICE_EXT = /\.(docx?|pptx?|txt)$/i
export const isTextFile = (f: File) => /\.txt$/i.test(f.name) || f.type === 'text/plain'
export const isOfficeFile = (f: File) =>
  OFFICE_EXT.test(f.name) ||
  f.type === 'text/plain' ||
  /^(application\/msword|application\/vnd\.ms-powerpoint|application\/vnd\.openxmlformats-officedocument\.(wordprocessingml|presentationml))/.test(f.type)

const appleViewer = isIosApp

function toB64(bytes: Uint8Array) {
  let s = ''
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000))
  return btoa(s)
}

/** the Office file as a PDF file with the same name (….pdf) */
export async function officeToPdf(f: File): Promise<File> {
  if (isTextFile(f)) return textToPdf(f)
  try {
    return asPdf(await ownReader(f), f)
  } catch (e) {
    if (!appleViewer || /password/.test(String(e))) throw e
    try {
      const { data } = await OrbitNative.officeToPdf({ data: toB64(new Uint8Array(await f.arrayBuffer())), name: f.name })
      return asPdf(fromB64(data), f)
    } catch {
      throw e
    }
  }
}

const asPdf = (bytes: Uint8Array, f: File) => new File([bytes as BlobPart], f.name.replace(OFFICE_EXT, '') + '.pdf', { type: 'application/pdf' })

function fromB64(data: string) {
  const bin = atob(data)
  const out = new Uint8Array(bin.length)
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i)
  return out
}

/** which reader a file needs, by its first bytes and then its name (a .doc may really be a .docx) */
export function officeKind(name: string, type = ''): 'word' | 'slides' {
  return /\.pp[a-z]{1,2}$/i.test(name) || /powerpoint|presentationml/.test(type) ? 'slides' : 'word'
}

/** what went wrong, in words that say what to do */
export function officeTrouble(raw: string): string {
  if (/password|encrypt/i.test(raw)) return 'This file is locked with a password. Take the password off in Word or PowerPoint, then import it again.'
  if (raw === 'offline') return 'Connect to the internet once to open Word and PowerPoint files here. After that it works offline too.'
  return 'This file couldn’t be read. Open it in Word or PowerPoint and save it as PDF, then import the PDF.'
}

const LONGEST = 120_000
async function ownReader(f: File): Promise<Uint8Array> {
  const bytes = await f.arrayBuffer()
  const start = performance.now()
  const test = (window as unknown as { __orbitSelfTest?: boolean }).__orbitSelfTest
  const worker = new Worker(new URL('./officeWorker.ts', import.meta.url), { type: 'module' })
  let timer = 0
  try {
    return await new Promise<Uint8Array>((done, fail) => {
      const no = (raw: string) => {
        console.warn('office:', raw)
        if (test) console.log(`ORBITTEST own reader ${f.name} FAIL (${raw})`)
        fail(new Error(officeTrouble(raw)))
      }
      timer = window.setTimeout(() => no('took too long'), LONGEST)
      worker.onmessage = (e: MessageEvent<{ pdf?: Uint8Array; error?: string }>) => {
        if (!e.data.pdf) return no(e.data.error ?? '')
        if (test) console.log(`ORBITTEST own reader ${f.name} PASS (${Math.round(e.data.pdf.length / 1024)} KB in ${Math.round(performance.now() - start)} ms)`)
        done(e.data.pdf)
      }
      worker.onerror = (e) => no(e.message || 'the reader stopped')
      worker.postMessage({ base: new URL('office/', document.baseURI.split('#')[0]).href, kind: officeKind(f.name, f.type), name: f.name, bytes }, [bytes])
    })
  } finally {
    clearTimeout(timer)
    worker.terminate()
  }
}

const esc = (t: string) => t.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
const pdfName = (n: string) => (/\.txt$/i.test(n) ? n.replace(/\.txt$/i, '.pdf') : `${n}.pdf`)

/** A plain-text file as a PDF: on iPad as a printed page (real, selectable text, Thai included);
 * elsewhere drawn onto A4 pages. Lines wrap; blank lines are kept. */
export async function textToPdf(f: File): Promise<File> {
  const text = (await f.text()).replace(/\r\n?/g, '\n')
  if (appleViewer) {
    const html = `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><style>body{margin:0;font:12pt -apple-system,'Thonburi',sans-serif;line-height:1.45;color:#111;white-space:pre-wrap;word-wrap:break-word}</style><body>${esc(text)}</body>`
    const bytes = new TextEncoder().encode(html)
    const { data } = await OrbitNative.officeToPdf({ data: toB64(bytes), name: 'file.html' })
    const bin = atob(data)
    const out = new Uint8Array(bin.length)
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i)
    return new File([out], pdfName(f.name), { type: 'application/pdf' })
  }
  return new File([(await textPagesPdf(text)) as BlobPart], pdfName(f.name), { type: 'application/pdf' })
}

/** text drawn on A4 canvases (2× for sharpness), each page embedded as a picture */
async function textPagesPdf(text: string): Promise<Uint8Array> {
  const { PDFDocument } = await import('pdf-lib')
  const W = 595
  const H = 842
  const M = 48
  const S = 2
  const size = 12
  const lh = size * 1.45
  const font = `${size * S}px -apple-system, 'Noto Sans Thai', 'Thonburi', 'Segoe UI', sans-serif`
  const c = document.createElement('canvas')
  c.width = W * S
  c.height = H * S
  const ctx = c.getContext('2d')!
  ctx.font = font
  // wrap every paragraph to the page width
  const lines: string[] = []
  const maxW = (W - M * 2) * S
  for (const para of text.split('\n')) {
    if (!para) {
      lines.push('')
      continue
    }
    let line = ''
    for (const ch of Array.from(para)) {
      if (ctx.measureText(line + ch).width > maxW && line) {
        const sp = line.lastIndexOf(' ')
        if (sp > 0 && sp > line.length - 24) {
          lines.push(line.slice(0, sp))
          line = line.slice(sp + 1) + ch
        } else {
          lines.push(line)
          line = ch
        }
      } else line += ch
    }
    lines.push(line)
  }
  const perPage = Math.max(1, Math.floor((H - M * 2) / lh))
  const pdf = await PDFDocument.create()
  for (let i = 0; i < Math.max(1, lines.length); i += perPage) {
    ctx.setTransform(1, 0, 0, 1, 0, 0)
    ctx.fillStyle = '#ffffff'
    ctx.fillRect(0, 0, c.width, c.height)
    ctx.fillStyle = '#111111'
    ctx.font = font
    ctx.textBaseline = 'top'
    lines.slice(i, i + perPage).forEach((l, k) => ctx.fillText(l, M * S, (M + k * lh) * S))
    const blob = await new Promise<Blob>((res) => c.toBlob((b) => res(b!), 'image/png'))
    const png = await pdf.embedPng(new Uint8Array(await blob.arrayBuffer()))
    const page = pdf.addPage([W, H])
    page.drawImage(png, { x: 0, y: 0, width: W, height: H })
  }
  return pdf.save()
}
