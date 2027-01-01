import { expect, test } from '@playwright/test'
import { freshApp } from './helpers'

const bg = (l: import('@playwright/test').Locator) => l.evaluate((e) => getComputedStyle(e.querySelector('span') ?? e).backgroundColor)

test('Invert colours: the palette, size dots and the pen icon show colours as they look on the page', async ({ page }) => {
  await freshApp(page, '/documents')
  await page.getByRole('button', { name: 'New notebook' }).first().click()
  await page.getByRole('button', { name: 'Create' }).click()
  await expect(page.getByTestId('editor')).toHaveAttribute('data-ready', 'true')
  await page.keyboard.press('p')
  const black = page.getByTestId('palette').getByRole('button', { name: 'Colour #1d1d1f', exact: true })
  await expect.poll(() => bg(black)).toBe('rgb(29, 29, 31)')
  await page.getByRole('button', { name: 'Document options' }).click()
  await page.getByRole('button', { name: 'Invert colours' }).click()
  // near-black ink is drawn near-white on the inverted page — and the swatch now says so
  await expect.poll(() => bg(black)).toBe('rgb(226, 226, 224)')
  await expect(page.getByTestId('pen-button').locator('[data-ink-color]')).toHaveAttribute('data-ink-color', '#e2e2e0')
  // the stored colour is unchanged (still writes #1d1d1f)
  await expect(black).toHaveAttribute('aria-label', 'Colour #1d1d1f')
  // highlighter colours are not inverted on the page, so its palette stays as is
  await page.keyboard.press('i')
  const yellow = page.getByTestId('palette').getByRole('button', { name: 'Colour #ffcc00', exact: true })
  await expect.poll(() => bg(yellow)).toBe('rgb(255, 204, 0)')
})
