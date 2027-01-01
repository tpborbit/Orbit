import { expect, test } from '@playwright/test'
import { freshApp, installPointer } from './helpers'

test.use({ viewport: { width: 384, height: 854 }, hasTouch: true, isMobile: true })

test('phone portrait (S22 Ultra): tools are reachable, top bar does not overlap, page starts below the toolbar', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  // every tool button is a real, tappable size (not squeezed to nothing)
  for (const name of ['Pencil (B)', 'Highlighter (I)', 'Eraser (E)']) {
    const b = (await page.getByTestId('toolbar-tools').getByRole('button', { name }).boundingBox())!
    expect(b.width).toBeGreaterThanOrEqual(36) // default Medium phone size
  }
  // colours/sizes sit on their own row under the tools
  const tools = (await page.getByTestId('toolbar-tools').boundingBox())!
  const opts = (await page.getByTestId('tool-options-area').boundingBox())!
  expect(opts.y).toBeGreaterThanOrEqual(tools.y + tools.height - 1)
  // top bar: title box ends before the search button starts; nothing runs off screen
  const title = (await page.getByLabel('Document title').boundingBox())!
  const search = (await page.getByTestId('doc-search-button').boundingBox())!
  expect(title.x + title.width).toBeLessThanOrEqual(search.x)
  const more = (await page.getByRole('button', { name: 'Document options' }).boundingBox())!
  expect(more.x + more.width).toBeLessThanOrEqual(384)
  // the first page starts below the toolbar
  const bar = (await page.getByTestId('main-toolbar').boundingBox())!
  await installPointer(page)
  const firstPageTop = await page.evaluate(() => {
    const w = window as unknown as { __toClient: (s: number, x: number, y: number) => number[] }
    return w.__toClient(0, 0, 0)[1]
  })
  expect(firstPageTop).toBeGreaterThanOrEqual(bar.y + bar.height - 2)
})

test('phone toolbar size setting: Small / Medium / Large change the bars; page still starts below them', async ({ page }) => {
  await freshApp(page, '/settings')
  const heights: Record<string, number> = {}
  for (const size of ['Large', 'Medium', 'Small']) {
    await page.goto('/#/settings?section=bars')
    await page.getByRole('radio', { name: size, exact: true }).click()
    await page.goto('/#/documents')
    await page.getByRole('button', { name: 'New notebook' }).first().click()
    await page.getByRole('button', { name: 'Create' }).click()
    await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
    const bar = (await page.getByTestId('main-toolbar').boundingBox())!
    heights[size] = bar.height
    expect(bar.x).toBeGreaterThanOrEqual(0)
    expect(bar.x + bar.width).toBeLessThanOrEqual(384)
    await installPointer(page)
    const firstPageTop = await page.evaluate(() => (window as unknown as { __toClient: (s: number, x: number, y: number) => number[] }).__toClient(0, 0, 0)[1])
    expect(firstPageTop).toBeGreaterThanOrEqual(bar.y + bar.height - 2)
    expect(firstPageTop - (bar.y + bar.height)).toBeLessThan(40) // no big empty gap either
    if (process.env.SHOTS) await page.screenshot({ path: `${process.env.SHOTS}/phone-${size}.png` })
  }
  expect(heights.Small).toBeLessThan(heights.Medium)
  expect(heights.Medium).toBeLessThan(heights.Large)
})
