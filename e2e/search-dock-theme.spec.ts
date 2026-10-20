import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

test('PDF: search words, highlight & jump; page sidebar scrolls', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByTestId('import-pdf').click()
  const fc = page.waitForEvent('filechooser')
  await page.getByTestId('choose-pdf').click()
  await (await fc).setFiles('e2e/fixtures/planner.pdf')
  await page.getByTestId('import-confirm').click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')

  // sidebar scrolls
  const sb = page.getByTestId('page-sidebar')
  await sb.evaluate((el) => (el.scrollTop = 400))
  expect(await sb.evaluate((el) => el.scrollTop)).toBeGreaterThan(100)

  await page.getByTestId('doc-search-button').click()
  await page.getByTestId('doc-search-input').fill('page 4')
  await expect(page.getByTestId('doc-search-hit')).toHaveCount(1)
  await expect(page.getByTestId('page-input')).toHaveValue('4')
  await page.getByTestId('doc-search-input').fill('planner page')
  await expect(page.getByTestId('doc-search-hit')).toHaveCount(5)
  await expect(page.getByTestId('doc-search-status')).toHaveText('Found on 5 pages')
  await page.getByRole('button', { name: 'Next match' }).click()
  await expect(page.getByTestId('page-input')).toHaveValue('2')
  await page.getByTestId('doc-search-input').fill('zzzz')
  await expect(page.getByTestId('doc-search-status')).toContainText('No matches')
})

test('Study player collapses to a small pill on any screen', async ({ page }) => {
  await page.route(/youtube\.com|ytimg\.com|youtube-nocookie\.com/, (r) => r.abort())
  await freshApp(page, '/study')
  await page.getByRole('button', { name: 'Add a sample video' }).click()
  await page.getByRole('button', { name: /^Play / }).first().click()
  await page.getByRole('link', { name: 'Tasks' }).click()
  await page.getByRole('button', { name: 'Collapse player' }).click()
  const box = (await page.getByLabel('Study With Me player').boundingBox())!
  expect(box.height).toBeLessThan(80)
  expect(box.y + box.height).toBeGreaterThan(700) // stays at the bottom
  await page.getByRole('button', { name: 'Expand player' }).click()
  expect((await page.getByLabel('Study With Me player').boundingBox())!.height).toBeGreaterThan(200)
})

test('accent colour can be changed (pastel pink)', async ({ page }) => {
  await freshApp(page, '/settings')
  await page.getByRole('radio', { name: 'Pastel pink' }).click()
  await expect.poll(() => page.evaluate(() => getComputedStyle(document.documentElement).getPropertyValue('--accent').trim())).toBe('#f4a3c0')
  await page.reload()
  await expect.poll(() => page.evaluate(() => getComputedStyle(document.documentElement).getPropertyValue('--accent').trim())).toBe('#f4a3c0')
})
