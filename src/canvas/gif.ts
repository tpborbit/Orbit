import { decompressFrames, parseGIF } from 'gifuct-js'
import type Konva from 'konva'
import { db } from '../db/db'

/**
 * Animated GIFs on the canvas. A <canvas> image never animates by itself, so frames are
 * decoded once and composed into a canvas that one shared loop advances in time; the
 * layers showing a GIF are redrawn only when one of their GIFs changes frame.
 */
export interface GifPlayer {
  canvas: HTMLCanvasElement
  width: number
  height: number
  /** advance to the frame for `now`; true if the picture changed */
  update: (now: number) => boolean
}

const cache = new Map<string, Promise<GifPlayer | null>>()

export function loadGif(fileId: string): Promise<GifPlayer | null> {
  let p = cache.get(fileId)
  if (!p) {
    p = (async () => {
      const f = await db.files.get(fileId)
      if (!f || f.type !== 'image/gif') return null
      const gif = parseGIF(await f.blob.arrayBuffer())
      const frames = decompressFrames(gif, true)
      if (frames.length < 2) return null
      const width = gif.lsd.width
      const height = gif.lsd.height
      const canvas = document.createElement('canvas')
      canvas.width = width
      canvas.height = height
      const ctx = canvas.getContext('2d')!
      const patch = document.createElement('canvas')
      const pctx = patch.getContext('2d')!
      // browsers treat very short delays as 100 ms; do the same
      const delays = frames.map((fr) => (fr.delay && fr.delay > 10 ? fr.delay : 100))
      const total = delays.reduce((a, b) => a + b, 0)
      let shown = -1
      let start = 0
      const draw = (i: number) => {
        if (i === 0 || (i < shown && i !== shown + 1)) ctx.clearRect(0, 0, width, height)
        const prev = frames[shown]
        if (prev && prev.disposalType === 2) ctx.clearRect(prev.dims.left, prev.dims.top, prev.dims.width, prev.dims.height)
        const fr = frames[i]
        patch.width = fr.dims.width
        patch.height = fr.dims.height
        pctx.putImageData(new ImageData(new Uint8ClampedArray(fr.patch), fr.dims.width, fr.dims.height), 0, 0)
        ctx.drawImage(patch, fr.dims.left, fr.dims.top)
        shown = i
      }
      draw(0)
      return {
        canvas,
        width,
        height,
        update: (now: number) => {
          if (!start) start = now
          let t = (now - start) % total
          let i = 0
          while (t >= delays[i]) t -= delays[i++]
          if (i === shown) return false
          // compose any skipped frames so partial frames build up correctly
          if (i < shown) {
            shown = -1
            for (let k = 0; k <= i; k++) draw(k)
          } else for (let k = shown + 1; k <= i; k++) draw(k)
          return true
        },
      }
    })().catch(() => null)
    cache.set(fileId, p)
  }
  return p
}

/* one loop for all GIFs on screen */
const subs = new Map<Konva.Node, GifPlayer>()
let raf = 0
function loop(now: number) {
  const layers = new Set<Konva.Layer>()
  const done = new Set<GifPlayer>()
  const changed = new Set<GifPlayer>()
  for (const [node, gif] of subs) {
    if (!done.has(gif)) {
      done.add(gif)
      if (gif.update(now)) changed.add(gif)
    }
    if (changed.has(gif)) {
      const l = node.getLayer()
      if (l) layers.add(l)
    }
  }
  layers.forEach((l) => l.batchDraw())
  raf = subs.size ? requestAnimationFrame(loop) : 0
}

export function animateGif(node: Konva.Node, gif: GifPlayer) {
  subs.set(node, gif)
  if (!raf) raf = requestAnimationFrame(loop)
  return () => {
    subs.delete(node)
  }
}
