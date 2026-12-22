// Handwriting onto a page: saved as ink, sitting on the ruled lines, continuing on new pages when long.
import 'fake-indexeddb/auto'
import { describe, expect, it } from 'vitest'
import { db } from '../../db/db'
import type { OrbitDocument } from '../../db/types'
import { placeHandwriting } from './place'
import { testHandwriting } from './testHand'
import { deleteHandwriting, handwritingFor, saveHandwriting, summary } from './store'

const now = '2026-12-21T00:00:00.000Z'
async function notebook(template: 'lined' | 'blank' = 'lined'): Promise<OrbitDocument> {
  const d = { id: `nb-${Math.random()}`, title: 'Notes', kind: 'notebook', pages: [{ id: 'p1', source: { kind: 'template', template }, width: 612, height: 792, rotation: 0 }], favorite: false, paper: 'white', isPlanner: false, createdAt: now, updatedAt: now } as unknown as OrbitDocument
  await db.documents.put(d)
  return d
}

describe('placeHandwriting', () => {
  it('writes ink on the page, grouped, sitting on the lined paper', async () => {
    const d = await notebook()
    const r = await placeHandwriting(d, { pageId: 'p1', x: 40, y: 80, text: 'hello world', size: 18, color: '#123', messiness: 0, seed: 3 }, testHandwriting())
    const items = r.byPage.get('p1')!
    expect(items.length).toBeGreaterThan(5)
    expect(new Set(items.map((o) => o.groupId)).size).toBe(1)
    const saved = await db.canvasObjects.where('ownerId').equals(`${d.id}:p1`).count()
    expect(saved).toBe(items.length)
    // tidy writing: the lowest point of letters without tails is on a ruled line (72 + 24k)
    const bottoms = items.map((o) => o.y + o.height)
    const onLine = bottoms.filter((b) => Math.abs(((b - 72) % 24 + 24) % 24) < 0.6 || Math.abs(((b - 72) % 24 + 24) % 24 - 24) < 0.6)
    expect(onLine.length).toBeGreaterThan(items.length / 2)
    expect(r.newPages).toEqual([])
  })
  it('long text continues on new pages after this one', async () => {
    const d = await notebook()
    const text = Array.from({ length: 60 }, (_, i) => `line ${i} of the lecture summary`).join('\n')
    const r = await placeHandwriting(d, { pageId: 'p1', x: 40, y: 80, text, size: 18, color: '#000', messiness: 0.3, seed: 1 }, testHandwriting())
    expect(r.newPages.length).toBeGreaterThan(0)
    const doc = await db.documents.get(d.id)
    expect(doc!.pages.map((p) => p.id)).toEqual(['p1', ...r.newPages.map((p) => p.id)])
    for (const p of r.newPages) expect(r.byPage.get(p.id)?.length).toBeGreaterThan(0)
    // nothing below the page's bottom margin
    for (const list of r.byPage.values()) for (const o of list) expect(o.y + o.height).toBeLessThan(792 - 20)
  })
  it('without a handwriting, says so and writes nothing', async () => {
    const d = await notebook('blank')
    await db.handwritings.clear()
    const r = await placeHandwriting(d, { pageId: 'p1', x: 40, y: 80, text: 'hi', size: 18, color: '#000' })
    expect(r.noHandwriting).toBe(true)
    expect(r.byPage.size).toBe(0)
  })
  it('keeps handwritings: save, default, summary, delete', async () => {
    const id = await saveHandwriting({ ...testHandwriting(), id: '' as unknown as string, name: ' Neat ' })
    const h = await handwritingFor()
    expect(h?.id).toBe(id)
    expect(h?.name).toBe('Neat')
    const s = summary(h!)
    expect(s.english).toBe(s.englishOf)
    expect(s.thai).toBe(s.thaiOf)
    expect(s.isDefault).toBe(true)
    await deleteHandwriting(id)
    expect(await db.handwritings.get(id)).toBeUndefined()
  })
})

describe('ink in place of a typed text box', () => {
  const box = { pad: 4, firstBaseline: 24, lineHeight: 26, lines: ['mast cells', 'hold it'] }
  const req = { pageId: 'p1', x: 100, y: 200, width: 220, text: 'mast cells hold it', size: 20, color: '#000', messiness: 0, seed: 2 }
  const lowest = (l: Array<{ y: number; height: number }>) => l.map((o) => o.y + o.height)
  it('starts where the text started, on its baselines, with its line breaks', async () => {
    const d = await notebook('blank')
    const items = (await placeHandwriting(d, { ...req, box }, testHandwriting())).byPage.get('p1')!
    expect(Math.min(...items.map((o) => o.x))).toBeGreaterThanOrEqual(103)
    expect(Math.min(...items.map((o) => o.x))).toBeLessThan(108)
    const near = (y: number) => lowest(items).filter((b) => Math.abs(b - y) < 0.6).length
    expect(near(224)).toBeGreaterThan(3)
    expect(near(250)).toBeGreaterThan(2)
  })
  it('on ruled paper goes to the nearest line, never a whole line away', async () => {
    const d = await notebook('lined')
    const items = (await placeHandwriting(d, { ...req, box }, testHandwriting())).byPage.get('p1')!
    // typed at 224; ruled lines at 216 and 240
    expect(lowest(items).filter((b) => Math.abs(b - 216) < 0.6).length).toBeGreaterThan(3)
  })
  it('keeps right alignment', async () => {
    const d = await notebook('blank')
    const items = (await placeHandwriting(d, { ...req, box: { ...box, align: 'right' as const } }, testHandwriting())).byPage.get('p1')!
    const end = Math.max(...items.map((o) => o.x + o.width))
    expect(end).toBeLessThanOrEqual(317)
    expect(end).toBeGreaterThan(308)
  })
})
