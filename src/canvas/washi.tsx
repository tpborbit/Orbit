/* Washi tape, drawn from the picture of it the iPad keeps with the item (pattern, edges, stickers). */
import { useEffect, useState } from 'react'
import { Image as KImage, Rect } from 'react-konva'
import type { CanvasObject } from '../db/types'

interface Washi {
  preview?: string
  base?: string
  opacity?: number
  revealed?: boolean
  /** a practice sheet: nothing shows through or at its cut edges */
  solid?: boolean
}
const pictures = new Map<string, HTMLImageElement>()

function load(preview: string): Promise<HTMLImageElement | null> {
  const had = pictures.get(preview)
  if (had) return Promise.resolve(had)
  return new Promise((res) => {
    const img = new Image()
    img.onload = () => {
      if (pictures.size > 200) pictures.clear()
      pictures.set(preview, img)
      res(img)
    }
    img.onerror = () => res(null)
    img.src = `data:image/png;base64,${preview}`
  })
}

/** ready before an export draws them */
export async function loadWashi(objs: CanvasObject[]) {
  await Promise.all(objs.map((o) => (o.type === 'shape' && o.data.kind === 'washi' ? (o.data as unknown as Washi).preview : undefined)).map((p) => (p ? load(p) : null)))
}

export function WashiNode({ o }: { o: Extract<CanvasObject, { type: 'shape' }> }) {
  const d = o.data as unknown as Washi
  const [, ready] = useState(0)
  const img = d.preview ? pictures.get(d.preview) : undefined
  useEffect(() => {
    if (!d.preview || img) return
    let alive = true
    void load(d.preview).then((i) => i && alive && ready((n) => n + 1))
    return () => {
      alive = false
    }
  }, [d.preview, img])
  const base = d.base || '#f9c6d6'
  if (d.revealed) return <Rect width={o.width} height={o.height} fill={base} opacity={0.3} stroke="#8c8c8c" strokeWidth={1.2} dash={[5, 4]} perfectDrawEnabled={false} />
  const opacity = d.opacity ?? 1
  return (
    <>
      {(d.solid || !img) && <Rect width={o.width} height={o.height} fill={base} opacity={opacity} perfectDrawEnabled={false} />}
      {img && <KImage image={img} width={o.width} height={o.height} opacity={opacity} perfectDrawEnabled={false} />}
    </>
  )
}
