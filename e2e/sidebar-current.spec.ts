import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

test('page sidebar shows the current page without scrolling', async ({ page }) => {
  await page.setViewportSize({ width: 1180, height: 820 })
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  const list = page.getByTestId('page-sidebar')
  if (!(await list.isVisible())) await page.getByRole('button', { name: 'Page thumbnails' }).click()
  const inView = async () => {
    const cur = list.locator('[aria-current=true]')
    const [a, b] = await Promise.all([list.boundingBox(), cur.boundingBox()])
    return !!a && !!b && b.y >= a.y - 1 && b.y + b.height <= a.y + a.height + 1
  }
  // jump far down with the page number box
  const box = page.getByLabel(/Page number|Go to page/).first()
  await box.fill('9')
  await box.press('Enter')
  await expect.poll(inView).toBe(true)
  // close and reopen the panel: opens at the current page
  await page.getByRole('button', { name: 'Page thumbnails' }).click()
  await page.getByRole('button', { name: 'Page thumbnails' }).click()
  await expect.poll(inView).toBe(true)
})
