import { expect, test, type Page } from '@playwright/test'
import { freshApp, settled, table } from './helpers'

async function notebook(page: Page) {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  const list = page.getByTestId('page-sidebar')
  if (!(await list.isVisible())) await page.getByRole('button', { name: 'Page thumbnails' }).click()
  return list
}
const pageNo = (page: Page) => page.getByTestId('page-input').inputValue()

test('adding pages takes you to the new page (after this page, and at the end)', async ({ page }) => {
  const list = await notebook(page)
  const n0 = (await table<{ pages: unknown[] }>(page, 'documents'))[0].pages.length
  await page.getByTestId('page-input').fill('3')
  await page.getByTestId('page-input').press('Enter')
  await expect.poll(() => pageNo(page)).toBe('3')
  // after this page → page 4 is the new one
  await page.getByRole('button', { name: 'Add page' }).first().click()
  await page.getByRole('radio', { name: 'After this page' }).click().catch(() => page.getByText('After this page').click())
  await page.getByTestId('add-pages-confirm').click()
  await expect.poll(() => pageNo(page)).toBe('4')
  // at the end → the last page, and the sidebar shows it
  await page.getByRole('button', { name: 'Add page' }).first().click()
  await page.getByText('At the end').click()
  await page.getByTestId('add-pages-confirm').click()
  await expect.poll(() => pageNo(page)).toBe(String(n0 + 2))
  const cur = list.locator('[aria-current=true]')
  await expect(cur).toHaveAttribute('aria-label', `Go to page ${n0 + 2}`)
  await expect.poll(async () => {
    const [a, b] = await Promise.all([list.boundingBox(), cur.boundingBox()])
    return !!a && !!b && b.y >= a.y - 1 && b.y + b.height <= a.y + a.height + 1
  }).toBe(true)
})

test('removing a page keeps the page list where it was (does not jump to page 1)', async ({ page }) => {
  const list = await notebook(page)
  await page.getByTestId('page-input').fill('8')
  await page.getByTestId('page-input').press('Enter')
  await expect.poll(() => list.evaluate((e) => e.scrollTop)).toBeGreaterThan(300)
  await list.getByRole('button', { name: 'Page options' }).first().click()
  await page.getByRole('button', { name: 'Remove page' }).click()
  await page.getByRole('button', { name: 'Remove page', exact: true }).last().click()
  await page.waitForTimeout(1200)
  expect(await list.evaluate((e) => e.scrollTop)).toBeGreaterThan(300)
  expect(Number(await pageNo(page))).toBeGreaterThan(5)
})

test('toolbar settings: drag a tool to a new place in the order', async ({ page }) => {
  await notebook(page)
  await page.getByTestId('toolbar-settings-button').click()
  await settled(page)
  const rows = page.getByTestId('toolbar-setting-row')
  const before = await rows.allInnerTexts()
  const grip = page.getByTestId('toolbar-setting-grip').nth(0)
  const b = (await grip.boundingBox())!
  await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2)
  await page.mouse.down()
  await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2 + 44 * 2 + 4, { steps: 8 })
  await page.mouse.up()
  await expect.poll(async () => (await rows.allInnerTexts())[2]).toBe(before[0])
  await expect.poll(async () => (await rows.allInnerTexts())[0]).toBe(before[1])
  // saved: still in the new order after reopening
  await page.reload()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.getByTestId('toolbar-settings-button').click()
  await expect.poll(async () => (await page.getByTestId('toolbar-setting-row').allInnerTexts())[2]).toBe(before[0])
})
