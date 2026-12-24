import { expect, test } from '@playwright/test'
import fs from 'node:fs'
import { PDFDocument } from 'pdf-lib'
import { collectErrors, drawLocal, freshApp, installPointer, table, waitSaved } from './helpers'

type Obj = { type: string; ownerId: string; x: number; y: number }
type Doc = { id: string; pages: Array<{ id: string; width: number; height: number; rotation: number }> }

async function importFixture(page: import('@playwright/test').Page, file = 'e2e/fixtures/planner.pdf') {
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles(file)
}

test('unsupported / corrupt files fail gracefully', async ({ page }) => {
  await freshApp(page, '/documents')
  await importFixture(page, 'e2e/fixtures/not-a-pdf.pdf')
  await expect(page.getByRole('alert')).toBeVisible()
  expect(await table(page, 'documents')).toHaveLength(0)
})

test('PDF planner: import, preview, annotate pages, zoom alignment, links, persist, export', async ({ page }) => {
  const errors = await collectErrors(page)
  await freshApp(page, '/documents')
  await importFixture(page)
  await expect(page.getByTestId('page-count')).toHaveText('5')
  await expect(page.locator('[role=dialog] canvas')).toHaveCount(5)
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await expect(page.locator('[data-testid=canvas] canvas').first()).toBeVisible()
  await page.waitForTimeout(800)
  await installPointer(page)

  // Page sizes and rotation preserved (page 3 is a rotated landscape page)
  const [doc] = await table<Doc>(page, 'documents')
  expect(doc.pages.map((p) => [Math.round(p.width), Math.round(p.height), p.rotation])).toEqual([
    [595, 842, 0],
    [595, 842, 0],
    [595, 842, 90],
    [612, 792, 0],
    [595, 842, 0],
  ])

  // Annotate page 1 and page 3 (rotated)
  await drawLocal(page, 0, [100, 300], [450, 300])
  await page.getByTestId('page-input').fill('3')
  await page.getByTestId('page-input').press('Enter')
  await page.waitForTimeout(400)
  await drawLocal(page, 2, [100, 500], [450, 500])
  await waitSaved(page)
  const objs = await table<Obj>(page, 'canvasObjects')
  expect(objs.map((o) => o.ownerId).sort()).toEqual([`${doc.id}:${doc.pages[0].id}`, `${doc.id}:${doc.pages[2].id}`].sort())
  const coords = JSON.stringify(objs.map((o) => [o.x, o.y]))

  // Zooming never rewrites annotation coordinates
  await page.getByRole('button', { name: 'Zoom in' }).click()
  await page.getByRole('button', { name: 'Zoom in' }).click()
  await page.waitForTimeout(300)
  expect(JSON.stringify((await table<Obj>(page, 'canvasObjects')).map((o) => [o.x, o.y]))).toBe(coords)

  // Internal link on page 1 ("Go to p4") navigates with a finger tap
  await page.getByTestId('page-input').fill('1')
  await page.getByTestId('page-input').press('Enter')
  await page.waitForTimeout(500)
  const [lx, ly] = await page.evaluate(() => (window as unknown as { __toClient: (a: number, b: number, c: number) => number[] }).__toClient(0, 475, 77))
  await page.evaluate(([x, y]) => (window as unknown as { __ptr: (a: string, b: number, c: number[][]) => void }).__ptr('touch', 99, [[x, y, 0.5]]), [lx, ly])
  await expect(page.getByTestId('page-input')).toHaveValue('4')

  // Reload: annotations persist and the document reopens
  await page.reload()
  await expect(page.locator('[data-testid=canvas] canvas').first()).toBeVisible()
  expect(JSON.stringify((await table<Obj>(page, 'canvasObjects')).map((o) => [o.x, o.y]))).toBe(coords)

  // Export (standard) contains original pages + annotations
  await page.getByRole('button', { name: 'Document options' }).click()
  await page.getByRole('button', { name: 'Export, share or print…' }).click()
  await page.getByRole('radio', { name: 'PDF', exact: true }).click()
  await page.getByTestId('export-run').click()
  const dl = page.waitForEvent('download')
  await page.getByTestId('export-download').click()
  const file = await (await dl).path()
  const out = await PDFDocument.load(fs.readFileSync(file!))
  expect(out.getPageCount()).toBe(5)
  expect(out.getPage(2).getRotation().angle).toBe(90)
  expect(Math.round(out.getPage(3).getWidth())).toBe(612)

  // Render the export and confirm ink is where it was drawn (page 1 and rotated page 3)
  const pixels = await page.evaluate(async (b64) => {
    const pdfjs = await import(/* @vite-ignore */ '/node_modules/pdfjs-dist/legacy/build/pdf.mjs')
    pdfjs.GlobalWorkerOptions.workerSrc = '/node_modules/pdfjs-dist/legacy/build/pdf.worker.min.mjs'
    const data = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0))
    const d = await pdfjs.getDocument({ data }).promise
    const sample = async (n: number, x: number, y: number) => {
      const p = await d.getPage(n)
      const vp = p.getViewport({ scale: 1 })
      const c = document.createElement('canvas')
      c.width = vp.width
      c.height = vp.height
      const ctx = c.getContext('2d')!
      await p.render({ canvas: c, canvasContext: ctx, viewport: vp }).promise
      return Array.from(ctx.getImageData(x, y, 1, 1).data.slice(0, 3))
    }
    return { p1: await sample(1, 275, 300), p1blank: await sample(1, 275, 330), p3: await sample(3, 275, 500) }
  }, fs.readFileSync(file!).toString('base64'))
  expect(pixels.p1[0]).toBeLessThan(80)
  expect(pixels.p1blank[0]).toBeGreaterThan(200)
  expect(pixels.p3[0]).toBeLessThan(80)
  expect(errors).toEqual([])
})
