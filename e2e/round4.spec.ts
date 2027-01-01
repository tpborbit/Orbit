import fs from 'fs'
import { PDFDocument } from 'pdf-lib'
import { expect, test, type Page } from '@playwright/test'
import { collectErrors, freshApp, installPointer, table, waitSaved, settled } from './helpers'

type Obj = { id: string; ownerId: string; type: string; x: number; y: number; width: number; height: number; link?: { url?: string; pageId?: string }; groupId?: string; data: Record<string, unknown> }
type Doc = { id: string; title: string; fileId?: string; pages: Array<{ id: string; source: { kind: string; index?: number; fileId?: string } }> }

const toClient = (page: Page, x: number, y: number, si = 0) =>
  page.evaluate(([si, x, y]) => (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient(si, x, y), [si, x, y] as const)

/** Dispatch a pointer sequence (client coords); optionally hold before lifting. */
async function pointer(page: Page, type: 'pen' | 'touch', pts: number[][], holdMs = 0, id = 11) {
  await page.evaluate(
    ([type, pts, id]) => {
      const els = document.querySelectorAll('[data-testid=canvas] canvas')
      const el = els[els.length - 1]
      const f = (n: string, [x, y]: number[]) => el.dispatchEvent(new PointerEvent(n, { bubbles: true, cancelable: true, pointerId: id as number, pointerType: type as string, clientX: x, clientY: y, pressure: 0.6, buttons: 1, isPrimary: true }))
      f('pointerdown', (pts as number[][])[0])
      for (const p of (pts as number[][]).slice(1)) f('pointermove', p)
      ;(window as unknown as { __last: number[] }).__last = (pts as number[][])[(pts as number[][]).length - 1]
    },
    [type, pts, id] as const,
  )
  if (holdMs) await page.waitForTimeout(holdMs)
  await page.evaluate(
    ([type, id]) => {
      const els = document.querySelectorAll('[data-testid=canvas] canvas')
      const el = els[els.length - 1]
      const [x, y] = (window as unknown as { __last: number[] }).__last
      el.dispatchEvent(new PointerEvent('pointerup', { bubbles: true, pointerId: id as number, pointerType: type as string, clientX: x, clientY: y, buttons: 0 }))
    },
    [type, id] as const,
  )
}
const local = async (page: Page, pts: Array<[number, number]>, si = 0) => Promise.all(pts.map(([x, y]) => toClient(page, x, y, si)))
/** finger press-and-hold at a surface-local point */
const longPress = async (page: Page, x: number, y: number, si = 0) => pointer(page, 'touch', await local(page, [[x, y]], si), 700, 21)
/** finger tap: down and up in one go, so a busy test machine can't stretch it into a long-press */
const fingerTap = async (page: Page, x: number, y: number, si = 0) => {
  const [[cx, cy]] = await local(page, [[x, y]], si)
  await page.evaluate(
    ([cx, cy]) => {
      const els = document.querySelectorAll('[data-testid=canvas] canvas')
      const el = els[els.length - 1]
      const o = { bubbles: true, cancelable: true, pointerId: 22, pointerType: 'touch', clientX: cx, clientY: cy, isPrimary: true }
      el.dispatchEvent(new PointerEvent('pointerdown', { ...o, buttons: 1 }))
      el.dispatchEvent(new PointerEvent('pointerup', { ...o, buttons: 0 }))
    },
    [cx, cy] as const,
  )
}

async function newBoard(page: Page) {
  await freshApp(page, '/workspace')
  await page.getByRole('button', { name: 'New board' }).first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
}

async function importPlanner(page: Page) {
  await page.goto('/#/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await installPointer(page)
}

test('typing in a dialog keeps focus (iPad keyboard stays open)', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByTestId('new-folder').click()
  const input = page.getByLabel('Folder name')
  await expect(input).toBeFocused()
  await page.keyboard.type('Semester One', { delay: 30 })
  await expect(input).toBeFocused()
  await expect(input).toHaveValue('Semester One')
})

test('ink: sparse fast samples become a round curve, not a polygon', async ({ page }) => {
  await newBoard(page)
  // 14 samples around a circle (what a fast Pencil stroke can look like)
  const pts: Array<[number, number]> = Array.from({ length: 14 }, (_, i) => [100 * Math.cos((i / 13) * Math.PI * 1.9), 200 + 100 * Math.sin((i / 13) * Math.PI * 1.9)])
  await pointer(page, 'pen', await local(page, pts))
  await waitSaved(page)
  const [s] = await table<Obj>(page, 'canvasObjects')
  const p = s.data.points as number[]
  expect(p.length / 3).toBeGreaterThan(80) // densely filled
  let maxDev = 0
  const n = p.length / 3
  for (let i = Math.floor(n * 0.1); i < Math.floor(n * 0.9); i++) maxDev = Math.max(maxDev, Math.abs(Math.hypot(s.x + p[i * 3], s.y + p[i * 3 + 1] - 200) - 100))
  expect(maxDev).toBeLessThan(2) // straight chords would be ~3+ off the circle
})

test('finger tap selects a shape while the pen is active; style bar edits it; pen goes back to writing', async ({ page }) => {
  const errors = await collectErrors(page)
  await newBoard(page)
  await page.keyboard.press('s')
  await pointer(page, 'pen', await local(page, [[-150, 100], [-50, 150], [50, 200]]))
  await waitSaved(page)
  await page.keyboard.press('p') // back to the pen
  await expect(page.getByTestId('canvas')).not.toHaveAttribute('data-tool', 'shape')
  const penTool = await page.getByTestId('canvas').getAttribute('data-tool')

  await fingerTap(page, -150, 150) // on the rectangle's left edge
  await expect(page.getByTestId('canvas')).toHaveAttribute('data-tool', 'select')
  await expect(page.getByTestId('style-bar')).toBeVisible()
  await page.getByRole('button', { name: 'Line width 8' }).click()
  await page.getByTestId('style-bar').getByRole('button', { name: 'Dashed line' }).click()
  await waitSaved(page)
  const shp = (await table<Obj>(page, 'canvasObjects')).find((o) => o.type === 'shape')!
  expect(shp.data.strokeWidth).toBe(8)
  expect(shp.data.dash).toBe(true)

  // The Pencil touching empty paper returns to the previous pen and writes
  await pointer(page, 'pen', await local(page, [[-150, 400], [0, 420], [100, 400]]))
  await expect(page.getByTestId('canvas')).toHaveAttribute('data-tool', penTool!)
  await waitSaved(page)
  expect((await table<Obj>(page, 'canvasObjects')).filter((o) => o.type === 'stroke')).toHaveLength(1)
  expect(errors).toEqual([])
})

test('image: tap shows Crop / Replace / Opacity; crop keeps the visible scale', async ({ page }) => {
  await newBoard(page)
  // 200×100 PNG
  const png = await page.evaluate(async () => {
    const c = document.createElement('canvas')
    c.width = 200
    c.height = 100
    const g = c.getContext('2d')!
    g.fillStyle = '#f00'
    g.fillRect(0, 0, 100, 100)
    g.fillStyle = '#00f'
    g.fillRect(100, 0, 100, 100)
    return c.toDataURL('image/png').split(',')[1]
  })
  await page.getByRole('button', { name: 'Insert' }).click()
  const fc = page.waitForEvent('filechooser')
  await page.getByRole('button', { name: 'Image…' }).click()
  await (await fc).setFiles({ name: 'two.png', mimeType: 'image/png', buffer: Buffer.from(png, 'base64') })
  await expect(page.getByTestId('style-bar')).toBeVisible()
  await waitSaved(page)
  const before = (await table<Obj>(page, 'canvasObjects')).find((o) => o.type === 'image')!

  await page.getByTestId('crop-image').click()
  await settled(page)
  const h = (await page.getByTestId('crop-tr').boundingBox())!
  const area = (await page.getByTestId('crop-area').boundingBox())!
  await page.mouse.move(h.x + h.width / 2, h.y + h.height / 2)
  await page.mouse.down()
  await page.mouse.move(area.x + area.width / 2, h.y + h.height / 2, { steps: 6 }) // keep the left (red) half
  await page.mouse.up()
  await page.getByTestId('save-crop').click()
  await waitSaved(page)
  const after = (await table<Obj>(page, 'canvasObjects')).find((o) => o.type === 'image')!
  const crop = after.data.crop as { x: number; width: number }
  expect(crop.x).toBe(0)
  expect(crop.width).toBeGreaterThan(90)
  expect(crop.width).toBeLessThan(110)
  expect(after.width / crop.width).toBeCloseTo(before.width / 200, 2) // same scale
  expect(after.height).toBeCloseTo(before.height, 1)

  await page.getByTestId('style-bar').getByLabel('Opacity').fill('50')
  await waitSaved(page)
  expect((await table<Obj>(page, 'canvasObjects')).find((o) => o.type === 'image')!.data.opacity).toBe(0.5)
})

test('press and hold: item menu (link, comment, copy/paste) and empty-space menu', async ({ page }) => {
  await newBoard(page)
  await page.keyboard.press('s')
  await pointer(page, 'pen', await local(page, [[0, 100], [80, 140], [160, 180]]))
  await waitSaved(page)
  await page.keyboard.press('p')

  // hold on the shape → item menu
  await longPress(page, 0, 140)
  const menu = page.getByTestId('context-menu')
  await expect(menu).toBeVisible()
  await expect(menu.getByRole('menuitem')).toContainText(['Cut', 'Copy', 'Duplicate', 'Add link…', 'Comment', 'Delete'])
  await menu.getByRole('menuitem', { name: 'Add link…' }).click()
  await page.getByLabel('Link address').fill('example.com/notes')
  await page.getByTestId('save-link').click()
  await waitSaved(page)
  expect((await table<Obj>(page, 'canvasObjects')).find((o) => o.type === 'shape')!.link).toEqual({ url: 'https://example.com/notes' })

  // finger tap on the linked item (pen tool active) asks to open it
  await fingerTap(page, 0, 140)
  await expect(page.getByRole('dialog', { name: 'Open link?' })).toBeVisible()
  await page.getByRole('button', { name: 'Cancel' }).click()

  // copy via menu, then hold on empty space → Paste there
  await longPress(page, 0, 140)
  await menu.getByRole('menuitem', { name: 'Copy' }).click()
  await longPress(page, 400, 500)
  await expect(menu.getByRole('menuitem')).toContainText(['Paste', 'Add comment'])
  await menu.getByRole('menuitem', { name: 'Paste' }).click()
  await waitSaved(page)
  const shapes = (await table<Obj>(page, 'canvasObjects')).filter((o) => o.type === 'shape')
  expect(shapes).toHaveLength(2)
  const pasted = shapes.find((o) => o.x > 200)!
  expect(pasted.x + pasted.width / 2).toBeCloseTo(400, 0)

  // comment on empty space; tap the pin to read it back
  await longPress(page, -300, 300)
  await menu.getByRole('menuitem', { name: 'Add comment' }).click()
  await page.getByLabel('Comment text').fill('Check this formula')
  await page.getByTestId('save-comment').click()
  await waitSaved(page)
  const c = (await table<Obj>(page, 'canvasObjects')).find((o) => o.type === 'comment')!
  expect(c.data.text).toBe('Check this formula')
  await fingerTap(page, c.x + 15, c.y + 15)
  await expect(page.getByLabel('Comment text')).toHaveValue('Check this formula')
})

test('PDF text: hold to select a word, drag the handle, copy, paste as text; highlight', async ({ page }) => {
  const errors = await collectErrors(page)
  await freshApp(page, '/documents')
  await importPlanner(page)
  // Thumb press right away (text layer may still be loading), a little below the word:
  // "Planner page 1" occupies y≈62–94, x 60–250
  const [, y0] = await toClient(page, 85, 94)
  const [, y1] = await toClient(page, 85, 95 + 12 / ((await toClient(page, 0, 1))[1] - (await toClient(page, 0, 0))[1]))
  expect(y1 - y0).toBeGreaterThan(10) // ≈12 screen px below the text
  await longPress(page, 85, 95 + 12 / ((await toClient(page, 0, 1))[1] - (await toClient(page, 0, 0))[1]))
  await expect(page.getByTestId('text-sel-menu')).toBeVisible()
  // extend the end handle to the end of "page"
  const hb = (await page.getByTestId('text-handle-b').boundingBox())!
  const [ex, ey] = await toClient(page, 225, 80)
  await page.mouse.move(hb.x + hb.width / 2, hb.y + hb.height / 2)
  await page.mouse.down()
  await page.mouse.move(ex, ey + 6, { steps: 8 })
  await page.mouse.up()
  await page.getByTestId('text-sel-menu').getByRole('menuitem', { name: 'Copy' }).click()
  await expect(page.getByText('Text copied')).toBeVisible()
  await expect(page.getByTestId('text-sel-menu')).toHaveCount(0)

  // paste on the page (empty area) → text box with the copied words
  await longPress(page, 300, 500)
  await expect(page.getByTestId('context-menu').getByRole('menuitem')).toHaveText(['Paste', 'Add comment']) // no page items here
  await page.getByTestId('context-menu').getByRole('menuitem', { name: 'Paste' }).click()
  await waitSaved(page)
  const t = (await table<Obj>(page, 'canvasObjects')).find((o) => o.type === 'text')!
  expect(t.data.text).toBe('Planner page')

  // highlight a word
  await page.keyboard.press('Escape')
  await longPress(page, 85, 80)
  await page.getByTestId('text-sel-menu').getByRole('menuitem', { name: 'Highlight' }).click()
  await waitSaved(page)
  const hl = (await table<Obj>(page, 'canvasObjects')).filter((o) => o.type === 'shape')
  expect(hl).toHaveLength(1)
  expect(hl[0].x).toBeLessThan(62)
  expect(hl[0].x + hl[0].width).toBeGreaterThan(120)
  expect(hl[0].x + hl[0].width).toBeLessThan(170)
  expect(errors).toEqual([])
})

test('PDF text: select all on a page, across pages by dragging a handle, and every page; highlight them all', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  await importPlanner(page)
  const pages = (await table<{ pages: unknown[] }>(page, 'documents'))[0].pages.length
  await longPress(page, 85, 80)
  await expect(page.getByTestId('text-sel-menu')).toBeVisible()
  await page.getByTestId('text-sel-menu').getByRole('menuitem', { name: 'Select All' }).click()
  await expect(page.getByTestId('text-selection')).toHaveAttribute('data-pages', '1')
  await expect(page.getByTestId('text-sel-menu').getByRole('menuitem', { name: 'Select All' })).toHaveCount(0) // already the whole page
  // drag the end handle down onto page 2
  const hb = (await page.getByTestId('text-handle-b').boundingBox())!
  await page.mouse.move(hb.x + hb.width / 2, hb.y + hb.height / 2)
  await page.mouse.down()
  // hold near the bottom edge: the pages scroll up and the selection runs onto page 2
  await page.mouse.move(hb.x + hb.width / 2, 790, { steps: 10 })
  await expect(page.getByTestId('text-selection')).toHaveAttribute('data-pages', '2', { timeout: 8000 })
  await page.mouse.up()
  await expect(page.getByTestId('text-sel-menu')).toContainText(/[2-9] pages/)
  // every page
  await page.getByTestId('text-sel-menu').getByRole('menuitem', { name: 'All Pages' }).click()
  await expect(page.getByTestId('text-selection')).toHaveAttribute('data-pages', String(pages))
  await page.getByTestId('text-sel-menu').getByRole('menuitem', { name: 'Highlight' }).click()
  await waitSaved(page)
  const owners = new Set((await table<Obj>(page, 'canvasObjects')).filter((o) => o.type === 'shape').map((o) => (o as unknown as { ownerId: string }).ownerId))
  expect(owners.size).toBe(pages)
})

test('pages: copy a PDF page with its ink and paste it into another notebook; export includes it', async ({ page }) => {
  await freshApp(page, '/documents')
  await importPlanner(page)
  await pointer(page, 'pen', await local(page, [[100, 300], [200, 320], [300, 300]]))
  await waitSaved(page)
  await page.getByRole('button', { name: 'Document options' }).click()
  await page.getByRole('button', { name: 'Copy this page' }).click()
  await expect(page.getByText(/Page 1 copied/)).toBeVisible()

  // new notebook (3 pages) and paste after page 1
  await page.goto('/#/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByPlaceholder('Title', { exact: true }).fill('Target')
  await page.locator('input[type=number]').fill('3')
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.getByRole('button', { name: 'Document options' }).click()
  await page.getByRole('button', { name: /Paste page after this one/ }).click()
  await expect(page.getByText('Page pasted')).toBeVisible()
  await waitSaved(page)

  const docs = await table<Doc>(page, 'documents')
  const src = docs.find((d) => d.title !== 'Target')!
  const tgt = docs.find((d) => d.title === 'Target')!
  expect(tgt.pages).toHaveLength(4)
  expect(tgt.pages[1].source).toEqual({ kind: 'pdf', index: 0, fileId: src.fileId })
  const objs = await table<Obj>(page, 'canvasObjects')
  expect(objs.filter((o) => o.ownerId === `${tgt.id}:${tgt.pages[1].id}` && o.type === 'stroke')).toHaveLength(1)
  expect(objs.filter((o) => o.ownerId.startsWith(src.id) && o.type === 'stroke')).toHaveLength(1) // original untouched

  // export the notebook: 4 pages, page 2 is the PDF page (595×842)
  await page.getByRole('button', { name: 'Document options' }).click()
  await page.getByRole('button', { name: 'Export, share or print…' }).click()
  await page.getByRole('radio', { name: 'PDF', exact: true }).click()
  await page.getByTestId('export-run').click()
  const dl = page.waitForEvent('download')
  await page.getByTestId('export-download').click()
  const out = await PDFDocument.load(fs.readFileSync((await (await dl).path())!))
  expect(out.getPageCount()).toBe(4)
  expect(Math.round(out.getPage(1).getHeight())).toBe(842)
})
