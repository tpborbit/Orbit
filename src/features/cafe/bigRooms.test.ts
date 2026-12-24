import { describe, expect, it } from 'vitest'
import { bigRoomSvg, dayPart, ovenPlaces, type BigRoom } from './bigRooms'

describe('big rooms', () => {
  for (const room of ['timer', 'cookie', 'cafe', 'study'] as BigRoom[])
    for (const [w, h, base] of [[1024, 1366, 1040], [1366, 1024, 700], [744, 1133, 800], [600, 1000, 690]])
      it(`${room} at ${w}×${h}: a whole, well-formed picture, the same each time`, () => {
        for (const part of ['morning', 'day', 'sunset', 'night'] as const) {
          const svg = bigRoomSvg({ room, w, h, base, part, rain: part === 'night' })
          expect(svg).toBe(bigRoomSvg({ room, w, h, base, part, rain: part === 'night' }))
          expect(svg).not.toMatch(/NaN|undefined|Infinity/)
          expect((svg.match(/<g[ >]/g) ?? []).length).toBe((svg.match(/<\/g>/g) ?? []).length)
        }
      })
  it('the oven stays on the screen, its window over the line it stands on', () => {
    const o = ovenPlaces(1366, 1024, 700, 1.024)
    expect(o.top).toBeGreaterThan(200)
    expect(o.win.y + o.win.h).toBe(700)
  })
  it('parts of the day', () => expect([6, 12, 18, 23].map(dayPart)).toEqual(['morning', 'day', 'sunset', 'night']))
})
