// Notability and GoodNotes import, on small synthetic files (never real notes): where ink and pictures land.
import 'fake-indexeddb/auto'
import { describe, expect, it, vi } from 'vitest'
import { readFileSync } from 'node:fs'
import { zipSync } from 'fflate'

vi.mock('../lib/files', async () => {
  const { db } = await import('../db/db')
  return {
    MAX_IMAGE_BYTES: 25e6,
    // the web view's picture decoding isn't in Node: keep the bytes, report a known size
    storeImage: async (f: File, name: string) => {
      const id = 'img-' + Math.random().toString(36).slice(2)
      await db.files.add({ id, name, type: f.type, size: f.size, blob: f, createdAt: '' })
      return { id, width: 200, height: 100 }
    },
  }
})

const { importForeignNotebook } = await import('./notebookImport')
const { db } = await import('../db/db')

const objectsOf = async (docId: string) => db.canvasObjects.where('ownerId').startsWith(`${docId}:`).toArray()

describe('Notability', () => {
  it('places ink and pictures where Notability shows them, and keeps a picture crop', async () => {
    const file = new File([readFileSync(new URL('./__fixtures__/tiny.note', import.meta.url))], 'tiny.note')
    const doc = await importForeignNotebook(file)
    expect(doc.pages).toHaveLength(1)
    expect(doc.pages[0].width).toBe(612)
    const s = 612 / 574
    const objs = await objectsOf(doc.id)
    const stroke = objs.find((o) => o.type === 'stroke')!
    const pts = (stroke.data as { points: number[] }).points
    // the first point: document x 100 is 15.5 units right of the page's left edge (Notability's own layout)
    expect(stroke.x + pts[0]).toBeCloseTo((100 + 15.5) * s, 0)
    expect(stroke.y + pts[1]).toBeCloseTo(50 * s, 0)
    expect((stroke.data as { color: string }).color).toBe('#ff0000')
    const pic = objs.find((o) => o.type === 'image')!
    expect(pic.x).toBeCloseTo((10 + 15.5) * s, 1)
    expect(pic.width).toBeCloseTo(100 * s, 1)
    expect(pic.height).toBeCloseTo(25 * s, 1)
    // only the top half of the picture shows (cropped in Notability), instead of squeezing the whole picture
    expect((pic.data as { crop?: unknown }).crop).toEqual({ x: 0, y: 0, width: 200, height: 50 })
  })
})

// ---- a tiny protobuf writer for a synthetic GoodNotes file

const varint = (n: number) => {
  const out: number[] = []
  let v = n
  while (v > 127) {
    out.push((v & 127) | 128)
    v = Math.floor(v / 128)
  }
  out.push(v)
  return out
}
type F = [number, number | string | Uint8Array | { f32: number }]
const msg = (...fields: F[]): Uint8Array => {
  const out: number[] = []
  for (const [f, v] of fields) {
    if (typeof v === 'number') out.push(...varint(f * 8), ...varint(v))
    else if (typeof v === 'object' && 'f32' in v) {
      const b = new Uint8Array(4)
      new DataView(b.buffer).setFloat32(0, v.f32, true)
      out.push(...varint(f * 8 + 5), ...b)
    } else {
      const b = typeof v === 'string' ? new TextEncoder().encode(v) : v
      out.push(...varint(f * 8 + 2), ...varint(b.length), ...b)
    }
  }
  return new Uint8Array(out)
}
const records = (...rs: Uint8Array[]) => {
  const out: number[] = []
  for (const r of rs) out.push(...varint(r.length), ...r)
  return new Uint8Array(out)
}
const PNG = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 0])

describe('GoodNotes', () => {
  it('finds a picture through its image id (newer GoodNotes files)', async () => {
    const page = 'AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAA1'
    const notesName = 'AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAA2' // the page's content: its id + 1
    const paper = 'PAPER'
    const imageId = 'BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB'
    const file = 'CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC'
    const events = records(
      msg([1, 1], [2, msg([2, paper], [8, msg([1, { f32: 595 }], [2, { f32: 842 }])])]),
      msg([54, msg([2, page], [3, msg([1, paper])], [4, msg([1, 'a'])])]),
    )
    const rect = (x: number, y: number, w: number, h: number) => msg([1, msg([1, { f32: x }], [2, { f32: y }])], [2, msg([1, { f32: w }], [2, { f32: h }])])
    const notes = records(
      // ties the image id to its attachment file
      msg([1, 'DDDDDDDD-DDDD-DDDD-DDDD-DDDDDDDDDDDD'], [2, msg([1, 6], [2, 1])], [4, imageId], [7, file]),
      // the picture on the page
      msg([1, msg([1, 'EEEEEEEE-EEEE-EEEE-EEEE-EEEEEEEEEEEE'], [2, rect(40, 60, 120, 80)], [4, imageId])]),
    )
    const zip = zipSync({ 'Tiny/index.events.pb': events, [`Tiny/notes/${notesName}`]: notes, [`Tiny/attachments/${file}`]: PNG })
    const doc = await importForeignNotebook(new File([zip], 'tiny.goodnotes'))
    expect(doc.pages).toHaveLength(1)
    const pics = (await objectsOf(doc.id)).filter((o) => o.type === 'image')
    expect(pics).toHaveLength(1)
    expect([pics[0].x, pics[0].y, pics[0].width, pics[0].height].map(Math.round)).toEqual([40, 60, 120, 80])
  })
})

describe('Notability page heights', () => {
  it('PDF pages are a whole number of units tall, rounded up (no drift down the note)', async () => {
    const { nbPageHeight } = await import('./notebookImport')
    // 16:9 slides at Notability's iPad page width: 328.47 → 329
    expect(nbPageHeight(583.8, 959.7601, 540)).toBe(329)
    // already whole: unchanged
    expect(nbPageHeight(600, 600, 800)).toBe(800)
  })
})
