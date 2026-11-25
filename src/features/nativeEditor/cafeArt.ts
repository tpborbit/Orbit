/* The Café's own drawings (art.tsx), turned into pictures for the iPad's native Café — same artwork. */
import { createElement, type ReactElement } from 'react'
import { CafeRoom, Cup, dayPart } from '../cafe/art'
import { Patrons } from '../cafe/CafeMode'
import type { DrinkId } from '../../stores/focus'

async function svgToPng(el: ReactElement, w: number, h: number, scale = 2): Promise<string> {
  const { renderToStaticMarkup } = await import('react-dom/server')
  let svg = renderToStaticMarkup(el)
  // the components size themselves with CSS classes; give the picture an explicit size
  const head = svg.slice(0, svg.indexOf('>'))
  svg = svg.replace('<svg', /\swidth=/.test(head) ? '<svg xmlns="http://www.w3.org/2000/svg"' : `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}"`)
  const url = URL.createObjectURL(new Blob([svg], { type: 'image/svg+xml' }))
  try {
    const img = new Image()
    img.src = url
    await img.decode()
    const cv = document.createElement('canvas')
    cv.width = Math.round(w * scale)
    cv.height = Math.round(h * scale)
    cv.getContext('2d')!.drawImage(img, 0, 0, cv.width, cv.height)
    return cv.toDataURL('image/png').split(',')[1] ?? ''
  } finally {
    URL.revokeObjectURL(url)
  }
}

/** the room (sky follows the time of day, rain on the window) and the regulars, for a box of this size */
export async function cafeRoomPngs(w: number, h: number, rain: boolean) {
  const part = dayPart(new Date().getHours())
  const room = await svgToPng(createElement(CafeRoom, { part, rain }), w, h)
  const people = await svgToPng(createElement(Patrons, { dim: false, aspect: w / Math.max(1, h) }), w, h)
  return { room, people, part }
}

/** a cup (fill 0–1, optional name on it) — no steam: the iPad animates its own */
export async function cafeCupPng(drink: DrinkId, fill: number, name: string | undefined, size: number) {
  return svgToPng(createElement(Cup, { drink, fill, name, size }), size, (size * 150) / 120)
}
