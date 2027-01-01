import { expect, test, type Page } from '@playwright/test'
import { drawLocal, freshApp, installPointer, table, waitSaved } from './helpers'

type Doc = { id: string; title: string; pages: Array<{ id: string; flagged?: boolean }> }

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

test('page grid: tiles in rows and columns; hold and drag across pages selects them; tap opens a page', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  await importPlanner(page)
  const doc = (await table<Doc>(page, 'documents'))[0]
  await page.getByTestId('expand-pages').click()
  const tiles = page.getByTestId('grid-page')
  await expect(tiles).toHaveCount(doc.pages.length)
  // several columns
  const a = await tiles.nth(0).boundingBox()
  const b = await tiles.nth(1).boundingBox()
  expect(Math.abs(a!.y - b!.y)).toBeLessThan(2)
  expect(b!.x).toBeGreaterThan(a!.x)
  // hold page 1, drag over to page 3 → pages 1–3 selected
  const c = await tiles.nth(2).boundingBox()
  await page.mouse.move(a!.x + a!.width / 2, a!.y + a!.height / 3)
  await page.mouse.down()
  await page.waitForTimeout(500)
  await page.mouse.move(b!.x + b!.width / 2, b!.y + b!.height / 3, { steps: 4 })
  await page.mouse.move(c!.x + c!.width / 2, c!.y + c!.height / 3, { steps: 4 })
  await page.mouse.up()
  await expect(page.getByTestId('page-grid')).toContainText('3 selected')
  await expect(tiles.nth(2)).toHaveAttribute('aria-pressed', 'true')
  await expect(tiles.nth(3)).toHaveAttribute('aria-pressed', 'false')
  // tap removes one; flag the rest
  await page.waitForTimeout(300)
  await tiles.nth(1).click()
  await expect(page.getByTestId('page-grid')).toContainText('2 selected')
  await page.getByTestId('page-grid-actions').getByRole('button', { name: 'Flag' }).click()
  await expect.poll(async () => (await table<Doc>(page, 'documents'))[0].pages.map((p) => !!p.flagged).slice(0, 3)).toEqual([true, false, true])
  // flagging ends the selection; now tapping a page goes there and closes the grid
  await expect(page.getByTestId('page-grid-select')).toHaveText('Select')
  await tiles.nth(3).click()
  await expect(page.getByTestId('page-grid')).toHaveCount(0)
  await expect(page.getByLabel('Page number')).toHaveValue('4')
  // the side panel's selection also has Select all
  await page.getByTestId('select-pages').click()
  await page.getByTestId('select-all-pages').click()
  await expect(page.locator('[aria-label="Pages"]')).toContainText(`${doc.pages.length} selected`)
})

test('Open tab: stays open when switching documents, keeps its order, and reorders only by dragging', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  for (const name of ['Alpha', 'Beta']) {
    await page.goto('/#/documents')
    await page.getByRole('button', { name: 'New notebook' }).first().click()
    await page.getByLabel('Title').fill(name)
    await page.getByRole('button', { name: 'Create' }).click()
    await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  }
  if (!(await page.getByTestId('side-tab-open').isVisible())) await page.getByRole('button', { name: 'Page thumbnails' }).click()
  await page.getByTestId('side-tab-open').click()
  const panel = page.locator('[aria-label="Pages"]')
  const names = () => panel.getByTestId('open-doc').allInnerTexts()
  await expect.poll(names).toEqual(['Alpha', 'Beta'])
  // switching to Alpha: the Open tab stays, the order does not change
  await panel.getByTestId('open-doc').filter({ hasText: 'Alpha' }).getByRole('button').first().click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await expect(page.getByTestId('side-tab-open')).toHaveAttribute('aria-selected', 'true')
  await expect.poll(names).toEqual(['Alpha', 'Beta'])
  // hold Beta and drag it above Alpha
  await expect(panel.getByTestId('open-doc')).toHaveCount(2)
  await page.waitForTimeout(300)
  const first = await panel.getByTestId('open-doc').nth(0).boundingBox()
  const second = await panel.getByTestId('open-doc').nth(1).boundingBox()
  await page.mouse.move(second!.x + 30, second!.y + second!.height / 2)
  await page.mouse.down()
  await page.waitForTimeout(500)
  await page.mouse.move(first!.x + 30, first!.y + 2, { steps: 6 })
  await page.mouse.up()
  await expect.poll(names).toEqual(['Beta', 'Alpha'])
})

test('select menu: select everything on this page, or in the whole document', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  await importPlanner(page)
  await drawLocal(page, 0, [100, 300], [300, 320])
  await drawLocal(page, 0, [100, 400], [300, 420])
  await drawLocal(page, 1, [100, 300], [300, 320])
  await waitSaved(page)
  await page.getByTestId('select-button').click()
  await page.getByTestId('select-button').click()
  await page.getByTestId('select-all-page').click()
  await expect(page.getByText('2 selected')).toBeVisible()
  await page.getByTestId('select-button').click()
  await page.getByTestId('select-all-all').click()
  await expect(page.getByText('3 selected')).toBeVisible()
})
