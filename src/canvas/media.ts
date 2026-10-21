import { useEffect, useState } from 'react'
import { db } from '../db/db'
import { quantizeScale, renderPage } from '../pdf/pdf'

const imgCache = new Map<string, Promise<HTMLImageElement>>()

export function loadFileImage(fileId: string): Promise<HTMLImageElement> {
  let p = imgCache.get(fileId)
  if (!p) {
    p = (async () => {
      const f = await db.files.get(fileId)
      if (!f) throw new Error('missing image')
      const url = URL.createObjectURL(f.blob)
      const img = new Image()
      img.decoding = 'async'
      img.src = url
      await img.decode()
      return img
    })()
    imgCache.set(fileId, p)
    p.catch(() => imgCache.delete(fileId))
  }
  return p
}

export function useFileImage(fileId: string | undefined) {
  const [img, setImg] = useState<HTMLImageElement | null>(null)
  const [error, setError] = useState(false)
  useEffect(() => {
    if (!fileId) return
    let alive = true
    loadFileImage(fileId).then(
      (i) => alive && setImg(i),
      () => alive && setError(true),
    )
    return () => {
      alive = false
    }
  }, [fileId])
  return { img, error }
}

/**
 * Bitmap of a PDF page at a resolution suited to the current on-screen size.
 * Keeps showing the previous bitmap while a sharper one renders.
 * `pxPerPoint` = device pixels per PDF point at the current zoom.
 */
export function usePdfPageBitmap(fileId: string | undefined, index: number, pxPerPoint: number, enabled = true, invert = false) {
  const [bmp, setBmp] = useState<{ canvas: HTMLCanvasElement; scale: number } | null>(null)
  const [error, setError] = useState<string | null>(null)
  const q = quantizeScale(Math.max(0.2, pxPerPoint))
  useEffect(() => {
    if (!fileId || !enabled) return
    let alive = true
    // Render a fast low-resolution pass first if we have nothing yet.
    const first = !bmp && q > 0.5 ? renderPage(fileId, index, 0.5, invert).then((c) => alive && setBmp((b) => b ?? { canvas: c, scale: 0.5 })) : Promise.resolve()
    first
      .then(() => renderPage(fileId, index, q, invert))
      .then((c) => alive && setBmp({ canvas: c, scale: q }))
      .catch((e) => alive && setError(e instanceof Error ? e.message : String(e)))
    return () => {
      alive = false
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [fileId, index, q, enabled, invert])
  return { bmp, error }
}
