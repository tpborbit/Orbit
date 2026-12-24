/* A big room (bigRooms.ts) as a picture for the iPad. */
import { loadSvg } from '../nativeEditor/svgImage'
import { bigRoomSvg, dayPart, type BigRoom } from './bigRooms'

export async function bigRoomJpeg(o: { room: BigRoom; w: number; h: number; base: number; hour: number; rain?: boolean; scale?: number }): Promise<string> {
  const img = await loadSvg(bigRoomSvg({ room: o.room, w: o.w, h: o.h, base: o.base, part: dayPart(o.hour), rain: o.rain }))
  // (an iPad's web view refuses canvases over about 16 million points)
  const scale = Math.min(o.scale ?? 2, Math.sqrt(15_000_000 / (o.w * o.h)))
  const cv = document.createElement('canvas')
  cv.width = Math.round(o.w * scale)
  cv.height = Math.round(o.h * scale)
  cv.getContext('2d')!.drawImage(img, 0, 0, cv.width, cv.height)
  const out = cv.toDataURL('image/jpeg', 0.92).split(',')[1] ?? ''
  cv.width = cv.height = 0
  return out
}
