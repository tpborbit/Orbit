import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

const accent = (page: import('@playwright/test').Page) => page.evaluate(() => document.documentElement.style.getPropertyValue('--accent').trim())
const bg = (page: import('@playwright/test').Page) => page.evaluate(() => getComputedStyle(document.body).backgroundColor)

test('five app styles: each changes the look, Midnight is always dark, choice persists', async ({ page }) => {
  await freshApp(page, '/settings')
  const pick = (name: string) => page.getByTestId('style-picker').getByRole('radio', { name }).click()
  await expect(page.getByTestId('style-picker').getByRole('radio')).toHaveCount(5)
  await expect(page.getByTestId('style-picker').getByRole('radio', { name: 'Original' })).toHaveAttribute('aria-checked', 'true')

  await pick('Minimal')
  await expect(page.locator('html')).toHaveClass(/ui-minimal/)
  await expect.poll(() => accent(page)).toBe('#111111')
  expect(await bg(page)).toBe('rgb(255, 255, 255)')
  await expect(page.getByRole('radiogroup', { name: 'Accent colour' })).toHaveCount(0)

  await pick('Paper')
  await expect(page.locator('html')).toHaveClass(/ui-paper/)
  await expect(page.locator('html')).not.toHaveClass(/ui-minimal/)
  await expect.poll(() => accent(page)).toBe('#b5532d')
  expect(await page.evaluate(() => getComputedStyle(document.querySelector('h1')!).fontFamily)).toMatch(/Iowan|Palatino|Georgia/)

  await pick('Midnight')
  await expect(page.locator('html')).toHaveClass(/ui-midnight/)
  await expect(page.locator('html')).toHaveClass(/\bdark\b/) // even with Theme = Light
  expect(await bg(page)).toBe('rgb(9, 9, 11)')
  await expect(page.getByText('Midnight is always dark')).toBeVisible()
  await page.reload()
  await expect(page.locator('html')).toHaveClass(/ui-midnight/)

  await pick('Cute')
  await expect(page.locator('html')).toHaveClass(/\bcute\b/)
  await expect(page.locator('html')).not.toHaveClass(/\bdark\b/)
  await expect(page.getByTestId('desk-pets')).toBeVisible()

  await pick('Original')
  await expect(page.locator('html')).not.toHaveClass(/cute|ui-/)
  await expect(page.getByRole('radiogroup', { name: 'Accent colour' })).toBeVisible()
  expect(await accent(page)).toBe('#0a84ff')
})

test('style previews (screenshots)', async ({ page }) => {
  await freshApp(page, '/settings')
  await page.getByTestId('style-picker').screenshot({ path: 'test-results/styles/picker.png' })
  for (const name of ['Original', 'Cute', 'Minimal', 'Paper', 'Midnight']) {
    await page.goto('/#/settings')
    await page.getByTestId('style-picker').getByRole('radio', { name }).click()
    await page.goto('/#/')
    await page.waitForTimeout(700)
    await page.screenshot({ path: `test-results/styles/${name.toLowerCase()}.png` })
  }
})
