import { useEffect, useRef, useState } from 'react'
import { db } from '../db/db'
import { quantizeScale, renderPage, renderRegion } from '../pdf/pdf'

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

/* ---------------------------------------------------------------------------
 * Images on the canvas are drawn from a copy no larger than DISPLAY_MAX px.
 * iPad photos are ~12 MP; drawing (and keeping decoded) the full image on every
 * canvas redraw makes Safari stall — tapping a photo could freeze the page.
 * Export and crop still use the original file.
 * ------------------------------------------------------------------------- */
export const DISPLAY_MAX = 2560
export type DisplaySource = HTMLImageElement | HTMLCanvasElement
const displayCache = new Map<string, Promise<{ source: DisplaySource; scale: number }>>()

export function loadDisplayImage(fileId: string): Promise<{ source: DisplaySource; scale: number }> {
  let p = displayCache.get(fileId)
  if (!p) {
    p = (async () => {
      const f = await db.files.get(fileId)
      if (!f) throw new Error('missing image')
      const url = URL.createObjectURL(f.blob)
      try {
        const img = new Image()
        img.decoding = 'async'
        img.src = url
        await img.decode()
        const w = img.naturalWidth
        const h = img.naturalHeight
        const k = Math.min(1, DISPLAY_MAX / Math.max(w, h))
        // vector images stay sharp as they are
        if (f.type === 'image/svg+xml') return { source: img, scale: 1 }
        // Every photo is drawn once into a plain sRGB canvas: HDR photos (gain maps), unusual colour
        // profiles and very large images are never redrawn directly — iPadOS 27 Safari can stall
        // repainting such images every frame (tapping one froze the page).
        // halve in steps for a clean downscale, then one final resize
        let src: CanvasImageSource = img
        let cw = w
        let ch = h
        const tw = Math.max(1, Math.round(w * k))
        const th = Math.max(1, Math.round(h * k))
        while (k < 1 && cw / 2 >= tw) {
          const c = document.createElement('canvas')
          c.width = Math.round(cw / 2)
          c.height = Math.round(ch / 2)
          const ctx = c.getContext('2d')!
          ctx.imageSmoothingQuality = 'high'
          ctx.drawImage(src, 0, 0, c.width, c.height)
          if (src instanceof HTMLCanvasElement) src.width = src.height = 0 // free memory now (iOS)
          src = c
          cw = c.width
          ch = c.height
        }
        const out = document.createElement('canvas')
        // plain 8-bit sRGB output (an HDR source is tone-mapped once, here)
        out.width = tw
        out.height = th
        const octx = out.getContext('2d', { colorSpace: 'srgb' } as CanvasRenderingContext2DSettings)!
        octx.imageSmoothingQuality = 'high'
        octx.drawImage(src, 0, 0, tw, th)
        if (src instanceof HTMLCanvasElement) src.width = src.height = 0
        img.src = '' // drop the full-size decode
        return { source: out, scale: tw / w }
      } finally {
        URL.revokeObjectURL(url)
      }
    })()
    displayCache.set(fileId, p)
    p.catch(() => displayCache.delete(fileId))
  }
  return p
}

export function useDisplayImage(fileId: string | undefined) {
  const [state, setState] = useState<{ source: DisplaySource; scale: number } | null>(null)
  const [error, setError] = useState(false)
  useEffect(() => {
    if (!fileId) return
    let alive = true
    loadDisplayImage(fileId).then(
      (r) => alive && setState(r),
      () => alive && setError(true),
    )
    return () => {
      alive = false
    }
  }, [fileId])
  return { display: state, error }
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

/**
 * The visible part of a PDF page drawn sharp at the current zoom (see renderRegion), once the view
 * has settled. `rect` is in page points; null when the whole-page bitmap is already sharp enough.
 */
export function usePdfRegion(fileId: string | undefined, index: number, rect: { x: number; y: number; w: number; h: number } | null, pxPerPoint: number, enabled: boolean) {
  const [tile, setTile] = useState<{ canvas: HTMLCanvasElement; x: number; y: number; w: number; h: number } | null>(null)
  const ticket = useRef(0)
  const key = rect ? `${Math.round(rect.x)}:${Math.round(rect.y)}:${Math.round(rect.w)}:${Math.round(rect.h)}:${pxPerPoint.toFixed(2)}` : ''
  useEffect(() => {
    const my = ++ticket.current
    if (!fileId || !enabled || !rect) return
    const t = setTimeout(() => {
      void renderRegion(fileId, index, pxPerPoint, rect, () => ticket.current === my)
        .then((canvas) => {
          if (!canvas || ticket.current !== my) return
          setTile((old) => {
            if (old) old.canvas.width = old.canvas.height = 0 // free the old one straight away
            return { canvas, ...rect }
          })
        })
        .catch(() => {})
    }, 60)
    return () => clearTimeout(t)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [fileId, index, key, enabled])
  // forget the sharp part when it no longer applies (zoomed back out, page off screen)
  useEffect(() => {
    if (enabled && rect) return
    setTile((old) => {
      if (old) old.canvas.width = old.canvas.height = 0
      return null
    })
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [enabled, !!rect])
  return tile
}
