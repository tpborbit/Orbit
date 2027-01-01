import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

const accent = (page: import('@playwright/test').Page) => page.evaluate(() => document.documentElement.style.getPropertyValue('--accent').trim())

test('Cute mode: rounded font, chunky icons, pill buttons, pastel accent; off restores the usual accent', async ({ page }) => {
  await freshApp(page, '/settings')
  const normal = await accent(page)
  await page.getByTestId('style-picker').getByRole('radio', { name: 'Cute' }).click()
  await expect(page.locator('html')).toHaveClass(/\bcute\b/)
  expect(await accent(page)).toBe('#ff9ec7') // default pastel pink
  await page.getByRole('radio', { name: 'Mint' }).click()
  await expect.poll(() => accent(page)).toBe('#8ee0c0')
  const look = await page.evaluate(() => {
    const icon = document.querySelector('svg.lucide')!
    const btn = document.querySelector('.set-pill, .pp-btn')!
    return {
      font: getComputedStyle(document.body).fontFamily,
      stroke: getComputedStyle(icon).strokeWidth,
      radius: parseFloat(getComputedStyle(btn).borderTopLeftRadius),
    }
  })
  expect(look.font).toMatch(/Nunito/)
  expect(look.stroke).toBe('2.5px')
  expect(look.radius).toBeGreaterThan(100) // pill
  // persists after reload
  await page.reload()
  await expect(page.locator('html')).toHaveClass(/\bcute\b/)
  // off: normal look and accent come back
  await page.getByTestId('style-picker').getByRole('radio', { name: 'Original' }).click()
  await expect(page.locator('html')).not.toHaveClass(/\bcute\b/)
  expect(await accent(page)).toBe(normal)
  await expect(page.getByRole('radiogroup', { name: 'Accent colour' })).toBeVisible()
})
