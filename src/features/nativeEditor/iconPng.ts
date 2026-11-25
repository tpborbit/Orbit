/* A custom icon (Settings: a built-in icon, an emoji or your picture) as a PNG for the native toolbar. */
import { db } from '../../db/db'
import type { IconChoice } from '../../db/types'
import { BUILTIN } from '../icons/customIcons'
import { svgDataUrl } from '../stickers/packs'

const load = (src: string) =>
  new Promise<HTMLImageElement>((res, rej) => {
    const img = new Image()
    img.onload = () => res(img)
    img.onerror = () => rej(new Error('icon'))
    img.src = src
  })

export async function iconPng(choice: IconChoice, size = 72): Promise<string | null> {
  const cv = document.createElement('canvas')
  cv.width = cv.height = size
  const ctx = cv.getContext('2d')!
  if (choice.kind === 'builtin') {
    const b = BUILTIN.get(choice.id)
    if (!b) return null
    if (b.emoji) {
      ctx.textAlign = 'center'
      ctx.textBaseline = 'middle'
      ctx.font = `${Math.round(size * 0.82)}px "Apple Color Emoji", "Segoe UI Emoji", sans-serif`
      ctx.fillText(b.emoji, size / 2, size / 2 + size * 0.04)
    } else ctx.drawImage(await load(svgDataUrl(b.svg!)), 0, 0, size, size)
  } else {
    const f = await db.files.get(choice.fileId)
    if (!f) return null
    const url = URL.createObjectURL(f.blob)
    try {
      const img = await load(url)
      const k = Math.min(size / img.width, size / img.height)
      const w = img.width * k, h = img.height * k
      if (!choice.shape) {
        // older imports get rounded corners, like the web
        ctx.beginPath()
        ctx.roundRect((size - w) / 2, (size - h) / 2, w, h, Math.min(w, h) * 0.22)
        ctx.clip()
      }
      ctx.drawImage(img, (size - w) / 2, (size - h) / 2, w, h)
    } finally {
      URL.revokeObjectURL(url)
    }
  }
  return cv.toDataURL('image/png').split(',')[1] ?? null
}

/** every customised toolbar icon ("tool:…") */
export async function toolIconPngs(icons: Record<string, IconChoice> | undefined): Promise<Record<string, string>> {
  const out: Record<string, string> = {}
  for (const [k, c] of Object.entries(icons ?? {})) {
    if (!k.startsWith('tool:')) continue
    try {
      const p = await iconPng(c)
      if (p) out[k] = p
    } catch {
      /* skip a broken icon */
    }
  }
  return out
}
