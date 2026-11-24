import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

/* Zoomed far into a PDF page, the part on screen is drawn again at screen resolution
 * (the whole-page image alone would look grainy). */
test('zoomed in, the visible part of a PDF page is drawn sharp at screen resolution', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  const tiles = () =>
    page.evaluate(() => {
      const K = (window as unknown as { Konva?: { stages: Array<{ find: (s: string) => Array<{ image: () => HTMLCanvasElement; width: () => number }> }> } }).Konva
      return (K?.stages ?? []).flatMap((s) => s.find('.pdf-sharp-tile')).map((n) => ({ px: n.image().width, w: n.width() }))
    })
  // at normal zoom the whole-page image is enough: no extra drawing
  await page.waitForTimeout(800)
  expect(await tiles()).toEqual([])
  // zoom to 800 %
  await page.evaluate(() => (window as unknown as { __orbit: { editor: () => { zoomTo: (s: number) => void } } }).__orbit.editor().zoomTo(8))
  await expect.poll(async () => (await tiles()).length, { timeout: 10000 }).toBeGreaterThan(0)
  const t = (await tiles())[0]
  // pixels per page point in the sharp part ≈ the zoom × the screen's pixel ratio
  const dpr = await page.evaluate(() => window.devicePixelRatio || 1)
  expect(t.px / t.w).toBeGreaterThan(8 * dpr * 0.95)
  // zoom back out: the extra drawing goes away
  await page.evaluate(() => (window as unknown as { __orbit: { editor: () => { zoomTo: (s: number) => void } } }).__orbit.editor().zoomTo(1))
  await expect.poll(async () => (await tiles()).length, { timeout: 10000 }).toBe(0)
})
